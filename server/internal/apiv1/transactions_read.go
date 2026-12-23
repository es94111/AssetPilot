package apiv1

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"math"
	"net/http"
	"regexp"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/tags"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	defaultPage   = 50
	maxPage       = 200
	maxFilterID   = 128
	maxKeyword    = 200
	maxSafe       = 1<<53 - 1                                                          // Number.MAX_SAFE_INTEGER
	onlyPublic    = "t.type IN ('income', 'expense') AND COALESCE(t.is_fx_fee, 0) = 0" // 轉帳和自動產生的手續費不對外
	recordColumns = `t.id, t.type, t.amount, t.currency, t.original_amount, t.twd_amount, t.date,
		t.category_id, t.account_id, t.note, t.exclude_from_stats, t.created_at, t.updated_at`
)

// record 對應 V1TransactionRow，欄位順序和 recordColumns 相同。
type record struct {
	ID               string
	Type             string
	Amount           *float64
	Currency         *string
	OriginalAmount   *float64
	TWDAmount        *float64
	Date             *string
	CategoryID       *string
	AccountID        *string
	Note             *string
	ExcludeFromStats *int64
	CreatedAt        *int64
	UpdatedAt        *int64
}

// transaction 是清單與單筆查詢的格式。
type transaction struct {
	ID               string   `json:"id"`
	Type             string   `json:"type"`
	Amount           *float64 `json:"amount"` // 台幣
	OriginalAmount   *float64 `json:"originalAmount"`
	Currency         string   `json:"currency"`
	Date             string   `json:"date"`
	CategoryID       *string  `json:"categoryId"`
	AccountID        *string  `json:"accountId"`
	Note             string   `json:"note"`
	ExcludeFromStats bool     `json:"excludeFromStats"`
	UpdatedAt        int64    `json:"updatedAt"`
}

// serialize 對應 serializeV1Transaction。
func (r record) serialize() transaction {
	amount := new(float64)
	for _, p := range []*float64{r.TWDAmount, r.Amount} { // 舊版匯入的 twd_amount 可能是 0
		if p != nil && *p != 0 && !math.IsNaN(*p) {
			amount = p
			break
		}
	}
	return transaction{
		ID: r.ID, Type: r.Type, Amount: finite(amount), OriginalAmount: finite(r.OriginalAmount),
		Currency: cmp.Or(deref(r.Currency), "TWD"), Date: deref(r.Date), CategoryID: presence(r.CategoryID),
		AccountID: presence(r.AccountID), Note: deref(r.Note), ExcludeFromStats: deref(r.ExcludeFromStats) == 1,
		UpdatedAt: deref(r.UpdatedAt),
	}
}

func (r record) cursor() cursor { return cursor{deref(r.Date), deref(r.CreatedAt), r.ID} }

// listQuery 是檢查過的清單條件。
type listQuery struct {
	limit                                              int
	dateFrom, dateTo, kind, category, account, keyword string
	uncategorized                                      bool
	after                                              *cursor
}

var digits = regexp.MustCompile(`^\d+$`)

// parseList 的檢查順序和 Node 相同，多個參數都錯時回報第一個。
func parseList(r *http.Request) (listQuery, error) {
	for _, name := range []string{"dateFrom", "dateTo", "type", "limit", "cursor", "categoryId", "accountId", "uncategorized", "q"} {
		if len(apitoken.QueryValues(r, name)) > 1 {
			return listQuery{}, invalid(name, name+" 不可重複傳遞")
		}
	}
	get := func(name string) string { return jsin.Trim(query(r, name)) }
	q := listQuery{
		limit: defaultPage, dateFrom: get("dateFrom"), dateTo: get("dateTo"), kind: get("type"),
		category: get("categoryId"), account: get("accountId"), keyword: get("q"),
	}
	if raw := get("limit"); raw != "" {
		n := jsin.Number(raw)
		if !digits.MatchString(raw) || !(n > 0) || n > maxSafe {
			return q, invalid("limit", "limit 必須為正整數")
		}
		q.limit = int(min(n, maxPage))
	}
	uncategorized, after := get("uncategorized"), get("cursor")
	q.uncategorized = uncategorized == "true"
	switch {
	case q.dateFrom != "" && !usertime.ValidDate(q.dateFrom):
		return q, invalid("dateFrom", "dateFrom 格式無效")
	case q.dateTo != "" && !usertime.ValidDate(q.dateTo):
		return q, invalid("dateTo", "dateTo 格式無效")
	case q.dateFrom != "" && q.dateTo != "" && q.dateFrom > q.dateTo:
		return q, invalid("dateTo", "dateFrom 不可晚於 dateTo")
	case q.kind != "" && !tags.Taggable(q.kind):
		return q, invalid("type", "type 必須為 income 或 expense")
	case textx.Len(q.category) > maxFilterID:
		return q, invalid("categoryId", "categoryId 格式無效")
	case textx.Len(q.account) > maxFilterID:
		return q, invalid("accountId", "accountId 格式無效")
	case uncategorized != "" && uncategorized != "true" && uncategorized != "false":
		return q, invalid("uncategorized", "uncategorized 必須為 true 或 false")
	case q.uncategorized && q.category != "":
		return q, invalid("uncategorized", "categoryId 與 uncategorized=true 不可同時使用")
	case textx.Len(q.keyword) > maxKeyword:
		return q, invalid("q", fmt.Sprintf("q 長度不可超過 %d 字", maxKeyword))
	}
	if after != "" {
		c, valid := decodeCursor(after)
		if !valid {
			return q, invalid("cursor", "cursor 格式無效")
		}
		q.after = &c
	}
	return q, nil
}

// filter 是資料庫的查詢條件，交易資料表的別名是 t。
type filter struct {
	where string
	args  []any
}

// add 接上一個條件，clause 的 ? 會換成參數編號。
func (f *filter) add(clause string, args ...any) {
	for _, arg := range args {
		f.args = append(f.args, arg)
		clause = strings.Replace(clause, "?", "$"+strconv.Itoa(len(f.args)), 1)
	}
	f.where += clause
}

// escapeLike 讓 %、_ 與反斜線當成一般文字。站內的搜尋沒有這樣做。
var escapeLike = strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`)

func (q listQuery) filter(ctx context.Context, tx pgx.Tx, ownerID string) (*filter, error) {
	f := &filter{}
	f.add("t.user_id = ? AND "+onlyPublic, ownerID)
	if q.dateFrom != "" {
		f.add(" AND t.date >= ?", q.dateFrom)
	}
	if q.dateTo != "" {
		f.add(" AND t.date <= ?", q.dateTo)
	}
	if q.kind != "" {
		f.add(" AND t.type = ?", q.kind)
	}
	if q.uncategorized {
		f.add(" AND (t.category_id IS NULL OR t.category_id = '')")
	} else if q.category != "" { // 選父分類時包含它的子分類
		ids, err := dbq.New(tx).TransactionsChildCategories(ctx, dbq.TransactionsChildCategoriesParams{UserID: ownerID, ParentIds: []string{q.category}})
		if err != nil {
			return nil, err
		}
		f.add(" AND t.category_id = ANY(?::text[])", append(ids, q.category))
	}
	if q.account != "" {
		f.add(" AND t.account_id = ?", q.account)
	}
	if q.keyword != "" {
		f.add(` AND LOWER(t.note) LIKE LOWER(?) ESCAPE '\'`, "%"+escapeLike.Replace(q.keyword)+"%")
	}
	return f, nil
}

type transactionList struct {
	Transactions []transaction `json:"transactions"`
	Total        int64         `json:"total"` // 符合條件的總筆數，不受游標影響
	NextCursor   *string       `json:"nextCursor"`
}

func (h handlers) transactions(r *http.Request, token apitoken.Token) (*httpapi.Response, error) {
	q, err := parseList(r)
	if err != nil {
		return nil, err
	}
	scope, err := h.tokens.Ledger(r, token, nil, false)
	if err != nil {
		return nil, err
	}
	ctx, out, rows := r.Context(), transactionList{}, []record(nil)
	err = h.d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		f, err := q.filter(ctx, tx, scope.OwnerID)
		if err != nil {
			return err
		}
		if err := tx.QueryRow(ctx, "SELECT COUNT(*) FROM transactions t WHERE "+f.where, f.args...).Scan(&out.Total); err != nil {
			return err
		}
		if q.after != nil {
			f.add(" AND (t.date, COALESCE(t.created_at, 0), t.id) < (?, ?, ?)", q.after.Date, q.after.CreatedAt, q.after.ID)
		}
		// 多讀一筆才知道還有沒有下一頁。同一天、同一毫秒的交易最後依 id 排序，換頁才不會重複或遺漏。
		f.add(" ORDER BY t.date DESC, COALESCE(t.created_at, 0) DESC, t.id DESC LIMIT ?", q.limit+1)
		found, err := tx.Query(ctx, "SELECT "+recordColumns+" FROM transactions t WHERE "+f.where, f.args...)
		if err != nil {
			return err
		}
		rows, err = pgx.CollectRows(found, pgx.RowToStructByPos[record])
		return err
	})
	if err != nil {
		return nil, err
	}
	if len(rows) > q.limit {
		rows = rows[:q.limit]
		next, err := rows[q.limit-1].cursor().encode()
		if err != nil {
			return nil, err
		}
		out.NextCursor = &next
	}
	out.Transactions = make([]transaction, len(rows))
	for i, row := range rows {
		out.Transactions[i] = row.serialize()
	}
	return ok(out)
}

func (h handlers) transaction(r *http.Request, _ apitoken.Token, scope ledger.Scope) (*httpapi.Response, error) {
	rows, err := h.d.Store.Pool.Query(r.Context(), "SELECT "+recordColumns+" FROM transactions t WHERE t.id = $1 AND t.user_id = $2 AND "+onlyPublic,
		r.PathValue("id"), scope.OwnerID)
	if err != nil {
		return nil, err
	}
	row, err := pgx.CollectExactlyOneRow(rows, pgx.RowToStructByPos[record])
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, apitoken.Reject(http.StatusNotFound, "NotFound", "找不到交易")
	}
	if err != nil {
		return nil, err
	}
	return ok(map[string]transaction{"transaction": row.serialize()})
}
