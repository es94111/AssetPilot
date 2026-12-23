package recurring

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"math"
	"slices"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/transactions"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// syncLimit 是個人帳本一次請求最多補記的筆數，對應 maxSync 的預設值。
// 只在換下一筆固定收支之前檢查，同一筆累積的期數會一次補完。
const syncLimit = 30

// forUser 對應 processRecurringForUser(userId)，接到 ledger.PersonalRecurringFunc。
func (h handlers) forUser(ctx context.Context, userID, timezone string) error {
	_, err := h.catchUp(ctx, userID, timezone, syncLimit)
	return err
}

// catchUp 補記 ownerID 到期的固定收支，回傳新增筆數。每一筆固定收支各用一個交易，
// 失敗的寫進紀錄後略過，其餘照常入帳。超過 limit 的部分交給背景，0 代表全部做完才回傳。
func (h handlers) catchUp(ctx context.Context, ownerID, timezone string, limit int) (int, error) {
	active, err := dbq.New(h.d.Store.Pool).RecurringActive(ctx, ownerID)
	if err != nil {
		return 0, err
	}
	total, latest := 0, int64(0)
	for _, id := range active {
		if limit > 0 && total >= limit {
			h.d.Tasks.Go("recurring", func(ctx context.Context) error {
				_, err := h.catchUp(ctx, ownerID, timezone, 0)
				return err
			})
			break
		}
		var n int
		err := h.d.Store.InTx(ctx, func(tx pgx.Tx) (err error) {
			if err := lock(ctx, tx, ownerID); err != nil {
				return err
			}
			n, err = h.post(ctx, tx, ownerID, id, timezone, &latest)
			return err
		})
		switch {
		case err == nil:
			total += n
		case ctx.Err() != nil || store.IsUnavailable(err):
			return total, err
		default:
			h.failed(id, err)
		}
	}
	return total, nil
}

// inTx 是共用帳本的補記，接到 ledger.LedgerRecurringFunc。
// 全部在外層的交易裡完成，失敗的那一筆用 savepoint 還原。
func (h handlers) inTx(ctx context.Context, tx pgx.Tx, ownerID, timezone string) (int, error) {
	if err := lock(ctx, tx, ownerID); err != nil {
		return 0, err
	}
	active, err := dbq.New(tx).RecurringActive(ctx, ownerID)
	if err != nil {
		return 0, err
	}
	total, latest := 0, int64(0)
	for _, id := range active {
		var n int
		err := pgx.BeginFunc(ctx, tx, func(tx pgx.Tx) (err error) {
			n, err = h.post(ctx, tx, ownerID, id, timezone, &latest)
			return err
		})
		switch {
		case err == nil:
			total += n
		case ctx.Err() != nil || store.IsUnavailable(err) || conflicted(err):
			return 0, err // 死結要讓外層整段重跑
		default:
			h.failed(id, err)
		}
	}
	return total, nil
}

func (h handlers) failed(id string, err error) {
	h.d.Log.Error("固定收支入帳失敗，略過這一筆", "recurringId", id, "err", err)
}

func conflicted(err error) bool {
	pg, ok := errors.AsType[*pgconn.PgError](err)
	return ok && (pg.Code == "40P01" || pg.Code == "40001")
}

// lock 拿到交易鎖之後才能確認分類與帳戶，否則檢查完可能剛好被刪除。
func lock(ctx context.Context, tx pgx.Tx, ownerID string) error {
	if err := store.LockOwner(ctx, tx, "recurring", ownerID); err != nil {
		return err
	}
	return store.LockOwner(ctx, tx, "transactions", ownerID)
}

// post 對應 processOneRecurring，補齊一筆固定收支到今天為止的交易，回傳新增的期數。呼叫前先 lock。
//
// transactions 沒有唯一索引可以擋重複。Go 之間靠擁有者鎖，和 Node 之間靠鎖住 recurring 那一列，
// 再加上 RecurringHalfPosted 略過 Node 寫到一半的那一期。Node 讀完之後才輪到 Go 入帳時仍會重複，
// 所以 ASSETPILOT_GO_JOBS 和路由必須在同一次重啟切換。
//
// latest 是上一筆固定收支用到的最晚時間，由呼叫端保存。清單依建立時間排序，同一毫秒的兩筆順序不固定。
// Node 每寫一筆要好幾毫秒，時間自然會遞增。Go 常在一毫秒內寫完，所以同一天的交易要自己錯開。
// 只錯開必要的一毫秒：時間超前太多時，使用者接著修改規則，RecurringHalfPosted 會把它們當成 Node 寫到一半。
func (h handlers) post(ctx context.Context, tx pgx.Tx, ownerID, id, timezone string, latest *int64) (int, error) {
	q := dbq.New(tx)
	r, err := q.RecurringForPosting(ctx, dbq.RecurringForPostingParams{ID: id, UserID: ownerID})
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil
	}
	if err != nil {
		return 0, err
	}
	categoryID, accountID := deref(r.CategoryID), deref(r.AccountID)
	usable, err := q.RecurringPlaces(ctx, dbq.RecurringPlacesParams{CategoryID: categoryID, AccountID: accountID, UserID: ownerID})
	if err != nil {
		return 0, err
	}
	disabled := false
	if r.Type == "expense" {
		if disabled, err = transactions.DisabledCreditCard(ctx, tx, ownerID, accountID); err != nil {
			return 0, err
		}
	}
	now := h.d.Now()
	if !usable.Category || !usable.Account || disabled {
		return 0, q.RecurringFlag(ctx, dbq.RecurringFlagParams{ID: id, NowMs: now.UnixMilli()})
	}
	today, err := usertime.Today(now, cmp.Or(timezone, usertime.Taipei))
	if err != nil {
		return 0, err
	}
	next := deref(r.StartDate)
	if last := deref(r.LastGenerated); last != "" {
		next = NextDate(last, r.Frequency)
	}
	if next == "" || next > today {
		return 0, nil
	}
	currency, rate := money.NormalizeCurrency(deref(r.Currency)), cmp.Or(deref(r.FxRate), "1")
	original, err := originalAmount(r.Amount, currency, rate)
	if err != nil {
		return 0, err
	}
	posted, err := q.RecurringHalfPosted(ctx, dbq.RecurringHalfPostedParams{
		UserID: ownerID, ID: id, FromDate: next, UpdatedAt: deref(r.UpdatedAt),
	})
	if err != nil {
		return 0, err
	}
	fee := max(0, money.JSRound(finite(deref(r.FxFee))))
	excluded := int64(0)
	if deref(r.ExcludeFromStats) != 0 {
		excluded = 1
	}
	count, last := 0, ""
	earliest := *latest + 1
	for ; next != "" && next <= today; next = NextDate(next, r.Frequency) {
		last = next
		if slices.Contains(posted, next) {
			continue
		}
		mainID, at := ids.New(), max(h.d.NowMS(), earliest)
		*latest = max(*latest, at)
		if err := q.TransactionsInsert(ctx, dbq.TransactionsInsertParams{
			ID: mainID, UserID: ownerID, Type: r.Type, TwdAmount: r.Amount, OriginalAmount: original, Currency: currency, FxRate: rate,
			Date: next, CategoryID: presence(r.CategoryID), AccountID: presence(r.AccountID), Note: deref(r.Note) + " (自動)",
			ExcludeFromStats: excluded, SourceRecurringID: id, ScheduledDate: &next, NowMs: at,
		}); err != nil {
			return 0, err
		}
		if r.Type == "expense" && fee > 0 {
			*latest = max(*latest, at+1)
			feeID, err := transactions.InsertFee(ctx, tx, at+1, transactions.FeeInput{
				OwnerID: ownerID, MainID: mainID, Amount: fee, Date: next, CategoryID: categoryID, AccountID: accountID,
				ExcludeFromStats: excluded != 0, RecurringID: id, ScheduledDate: next,
				Note: deref(r.Note) + " 國外刷卡手續費 (自動)",
			})
			if err != nil {
				return 0, err
			}
			if err := q.TransactionsLink(ctx, dbq.TransactionsLinkParams{ID: mainID, UserID: ownerID, LinkedID: feeID}); err != nil {
				return 0, err
			}
		}
		count++
	}
	// 規則的更新時間不能早於交易，否則會被當成 Node 寫到一半。
	return count, q.RecurringPosted(ctx, dbq.RecurringPostedParams{ID: id, LastGenerated: last, NowMs: max(h.d.NowMS(), *latest)})
}

// originalAmount 把固定收支的台幣金額換回原幣，四捨五入到小數第 2 位。
//
// 從舊版升級的資料庫沒有限制金額，這裡要自己擋下交易不能存的值。
func originalAmount(twd float64, currency, rate string) (float64, error) {
	original := twd
	if currency != "TWD" {
		divisor, err := money.ParseDecimal(rate)
		if err != nil {
			return 0, err
		}
		amount, err := new(apd.Decimal).SetFloat64(twd)
		if err != nil {
			return 0, err
		}
		if _, err := money.Default.Quo(amount, amount, divisor); err != nil {
			return 0, fmt.Errorf("匯率 %s 無法換算: %w", rate, err)
		}
		if amount, err = money.RoundPlaces(amount, 2); err != nil {
			return 0, err
		}
		if original, err = amount.Float64(); err != nil {
			return 0, err
		}
	}
	for _, v := range []float64{twd, original} {
		if !(v >= 0) || math.IsInf(v, 0) {
			return 0, fmt.Errorf("金額 %v（%s，匯率 %s）不能入帳", twd, currency, rate)
		}
	}
	return original, nil
}
