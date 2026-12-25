package recurring

import (
	"cmp"
	"context"
	"errors"
	"math"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/transactions"
)

// 新增固定收支沒收到回應時，使用者可能改了內容再送一次，也就是以為上次沒有存到。上次其實存好了的話，
// 今天那一期可能已經用舊的金額入帳。這時要當成重新新增：收回入過的帳，換成新的內容再入帳。
// 只有用 clientRef 建立、之後沒有被編輯過的才可以，否則會改到使用者已經看過、確認過的帳。

// resendWindow 是建立之後多久以內還當成同一次新增。
const resendWindow = 24 * 60 * 60 * 1000

// attempt 是一次新增或重送。ref 是空字串代表沒有送 clientRef。
type attempt struct {
	ref string
	at  int64 // 用戶端送出的時間，用來分辨先後，不和伺服器的時間比較
}

// attemptOf 讀取 clientRef 與 clientRefAt。沒有送時間的就當成剛剛送出。
func attemptOf(body jsin.Body, nowMS int64) (attempt, error) {
	ref, ok := body.ClientRef()
	if !ok {
		return attempt{}, invalid("clientRef", jsin.BadClientRef)
	}
	a := attempt{ref, nowMS}
	if v := body["clientRefAt"]; v != nil && ref != "" {
		at := jsin.Number(v)
		if !(at >= 1 && at <= 1<<53) || at != math.Trunc(at) {
			return attempt{}, invalid("clientRefAt", "clientRefAt 須為毫秒的時間")
		}
		a.at = int64(at)
	}
	return a, nil
}

func refID(ownerID, ref string) string { return ids.FromRef("recurring", ownerID, ref) }

func remember(ctx context.Context, q *dbq.Queries, ownerID, id string, at, nowMS int64) error {
	return q.RecurringRemember(ctx, dbq.RecurringRememberParams{ID: id, UserID: ownerID, SentAt: at, ExpiresAt: nowMS + resendWindow})
}

func forget(ctx context.Context, q *dbq.Queries, ownerID, id string, nowMS int64) error {
	return q.RecurringForget(ctx, dbq.RecurringForgetParams{ID: id, UserID: ownerID, NowMs: nowMS})
}

type outcome int

const (
	edited  outcome = iota // 之後被編輯過，什麼都沒有動
	late                   // 後來又送過別的內容，這一次晚到了，什麼都沒有動
	current                // 帳上已經是這次的內容
)

// resend 把 old 換成這次的內容，並重新入帳。要先拿 recurring 鎖。after 是提交後要做的工作。
func (h handlers) resend(ctx context.Context, tx pgx.Tx, id auth.Identity, old dbq.Recurring, body jsin.Body, at int64) (result outcome, after []func(), err error) {
	q := dbq.New(tx)
	sent, err := q.RecurringFirstSent(ctx, dbq.RecurringFirstSentParams{ID: old.ID, NowMs: h.d.NowMS()})
	if errors.Is(err, pgx.ErrNoRows) {
		return edited, nil, nil
	}
	if err != nil {
		return edited, nil, err
	}
	if at < sent {
		return late, nil, nil
	}
	kind, err := kindOf(body)
	if err != nil {
		return edited, nil, err
	}
	p, err := schedule(ctx, tx, id.OwnerID, body)
	if err != nil {
		return edited, nil, err
	}
	if err := p.price(ctx, tx, id.OwnerID, body); err != nil {
		return edited, nil, err
	}
	hidden := flag(excluded(body, false))
	if same(old, kind, p, hidden) {
		return current, nil, remember(ctx, q, id.OwnerID, old.ID, at, h.d.NowMS())
	}
	if err := store.LockOwner(ctx, tx, "transactions", id.OwnerID); err != nil {
		return edited, nil, err
	}
	taken, err := takeBack(ctx, tx, h, id.OwnerID, old, kind, p)
	if err != nil {
		return edited, nil, err
	}
	if err := q.RecurringUpdate(ctx, dbq.RecurringUpdateParams{
		ID: old.ID, UserID: id.OwnerID, Type: kind, Amount: p.amount, Currency: p.converted.Currency, FxRate: p.converted.FxRate,
		CategoryID: presence(&p.categoryID), AccountID: presence(&p.accountID), Frequency: p.frequency, StartDate: p.start,
		Note: p.note, FxFee: p.fee, ExcludeFromStats: hidden, LastGenerated: presence(&taken.last),
		NowMs: httpapi.NextVersion(h.d.NowMS(), deref(old.UpdatedAt)),
	}); err != nil {
		return edited, nil, err
	}
	if err := remember(ctx, q, id.OwnerID, old.ID, at, h.d.NowMS()); err != nil {
		return edited, nil, err
	}
	_, err = h.postFrom(ctx, tx, id.OwnerID, old.ID, id.Timezone, &taken.redo)
	return current, taken.after, err
}

func same(old dbq.Recurring, kind string, p plan, hidden int64) bool {
	return old.Type == kind && old.Amount == p.amount && deref(old.Currency) == p.converted.Currency && deref(old.FxRate) == p.converted.FxRate &&
		deref(old.CategoryID) == p.categoryID && deref(old.AccountID) == p.accountID && old.Frequency == p.frequency &&
		deref(old.StartDate) == p.start && deref(old.Note) == p.note && deref(old.FxFee) == p.fee && deref(old.ExcludeFromStats) == hidden
}

// redo 是收回之後要從哪一期開始重新入帳，skip 是其中不用再入帳的。
type redo struct {
	from string
	skip []string
}

type takenBack struct {
	redo
	last  string // 留在帳上的最後一期
	after []func()
}

// price 是一筆固定收支入帳的金額。
type price struct {
	twd, original, fee float64
	currency           string
}

func priceOf(amount float64, currency, rate string, fee float64) (price, error) {
	original, err := originalAmount(amount, currency, rate)
	return price{InTWD(amount, &currency), original, max(0, money.JSRound(fee)), currency}, err
}

func (a price) equal(b price) bool {
	near := func(x, y float64) bool { return math.Abs(x-y) < 0.005 }
	return a.currency == b.currency && near(a.twd, b.twd) && near(a.original, b.original) && near(a.fee, b.fee)
}

// takeBack 收回上次自動入的帳。使用者改過、綁了發票、附了照片或加了標籤的不能收回，只換成新的金額。
// 他把金額改成實際扣的數字時，連金額都不動。收入和支出對調時，留著的帳不能只換金額，也照原樣留著。
func takeBack(ctx context.Context, tx pgx.Tx, h handlers, ownerID string, old dbq.Recurring, kind string, p plan) (*takenBack, error) {
	q := dbq.New(tx)
	arg := dbq.RecurringPostingsParams{UserID: ownerID, ID: old.ID}
	rows, err := q.RecurringPostings(ctx, arg)
	if err != nil {
		return nil, err
	}
	if len(rows) > 0 { // 發票與標籤不拿交易鎖，要先鎖住資料列，看到的才不會再變
		all := make([]string, len(rows))
		for i, row := range rows {
			all[i] = row.ID
		}
		if err := q.TransactionsLock(ctx, dbq.TransactionsLockParams{UserID: ownerID, Ids: all}); err != nil {
			return nil, err
		}
		if rows, err = q.RecurringPostings(ctx, arg); err != nil {
			return nil, err
		}
	}
	was, err := priceOf(finite(old.Amount), money.NormalizeCurrency(deref(old.Currency)), cmp.Or(deref(old.FxRate), "1"), finite(deref(old.FxFee)))
	if err != nil {
		return nil, err
	}
	now, err := priceOf(p.amount, p.converted.Currency, p.converted.FxRate, p.fee)
	if err != nil {
		return nil, err
	}
	out := &takenBack{redo: redo{from: p.start}}
	var removed, kept []string
	gone := map[string]bool{}
	for _, row := range rows {
		if row.Touched {
			out.last = max(out.last, row.ScheduledDate)
			posted := price{row.TwdAmount, row.OriginalAmount, row.Fee, money.NormalizeCurrency(row.Currency)}
			if row.Type == kind && !now.equal(was) && posted.equal(was) {
				kept = append(kept, row.ID)
			}
			continue
		}
		removed, gone[row.ScheduledDate] = append(removed, row.ID, row.LinkedID), true
	}
	if p.start == deref(old.StartDate) && p.frequency == old.Frequency {
		// 日子沒有變，只補收回的那幾期。留在帳上的，和使用者自己刪掉的，都不再入帳。
		done := deref(old.LastGenerated)
		for date := p.start; date != "" && date <= done; date = NextDate(date, p.frequency, p.start) {
			if !gone[date] {
				out.skip = append(out.skip, date)
			}
		}
	} else if out.last != "" {
		out.from = NextDate(out.last, p.frequency, p.start)
	}
	deleted, err := transactions.DeleteCascade(ctx, tx, h.d, ownerID, removed)
	if err != nil {
		return nil, err
	}
	out.after = append(out.after, deleted.AfterCommit)
	to := rates.Conversion{Currency: p.converted.Currency, OriginalAmount: now.original, FxRate: p.converted.FxRate}
	for _, id := range kept {
		after, err := transactions.Reprice(ctx, tx, h.d, ownerID, id, now.twd, now.fee, to)
		if err != nil {
			return nil, err
		}
		out.after = append(out.after, after...)
	}
	return out, nil
}
