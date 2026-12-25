package export

import (
	"cmp"
	"context"
	"iter"
	"net/http"
	"regexp"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
)

type handlers struct{ d *core.Deps }

// RegisterAccounts 登記帳戶匯出。
func RegisterAccounts(rt *httpapi.Router, d *core.Deps) {
	rt.API("accounts", "GET /api/accounts/export", d.Access.User(handlers{d}.accounts))

	apitoken.BindLedger(rt, d, "GET /api/accounts/export", handlers{d}.accounts, apitoken.ExportRead, apitoken.AccountsRead)
}

// RegisterCategories 登記分類匯出。
func RegisterCategories(rt *httpapi.Router, d *core.Deps) {
	rt.API("categories", "GET /api/categories/export", d.Access.User(handlers{d}.categories))

	apitoken.BindLedger(rt, d, "GET /api/categories/export", handlers{d}.categories, apitoken.ExportRead, apitoken.CategoriesRead)
}

// RegisterTransactions 登記交易匯出。
func RegisterTransactions(rt *httpapi.Router, d *core.Deps) {
	rt.API("transactions", "GET /api/transactions/export", d.Access.User(handlers{d}.transactions))

	apitoken.BindLedger(rt, d, "GET /api/transactions/export", handlers{d}.transactions, apitoken.ExportRead, apitoken.TransactionsRead, apitoken.ActivityRead)
}

// query 說明一份匯出怎麼查詢。CSV 一次查完，Excel 用唯一的排序分頁讀取，兩者的順序和 Node 相同。
type query[T any] struct {
	base    string // 以 WHERE 條件結尾
	args    []any
	csv     string   // CSV 的排序
	columns []string // Excel 的排序欄位
	desc    bool
	cursor  func(T) []any
	cells   func(T) []any
}

func (q query[T]) rows(ctx context.Context, db store.Querier, excel bool) Rows {
	source := all(ctx, db, q)
	if excel {
		source = store.KeysetPages(ctx, db, q.base, q.args, store.Keyset[T]{
			Columns: q.columns, OrderBy: q.columns, Desc: q.desc, Row: pgx.RowToStructByPos[T], Cursor: q.cursor,
		})
	}
	return func(yield func([]any, error) bool) {
		for row, err := range source {
			if err != nil {
				yield(nil, err)
				return
			}
			if !yield(q.cells(row), nil) {
				return
			}
		}
	}
}

func all[T any](ctx context.Context, db store.Querier, q query[T]) iter.Seq2[T, error] {
	return func(yield func(T, error) bool) {
		var none T
		rows, err := db.Query(ctx, q.base+" ORDER BY "+q.csv, q.args...)
		if err != nil {
			yield(none, err)
			return
		}
		defer rows.Close()
		for rows.Next() { // 逐列轉換，10 萬筆交易不必同時留在記憶體裡
			row, err := pgx.RowToStructByPos[T](rows)
			if err != nil {
				yield(none, err)
				return
			}
			if !yield(row, nil) {
				return
			}
		}
		if err := rows.Err(); err != nil {
			yield(none, err)
		}
	}
}

// or 對應 value || fallback，NULL、空字串與 0 都改用 fallback。
func or[T comparable](v *T, fallback any) any {
	var zero T
	if v == nil || *v == zero {
		return fallback
	}
	return *v
}

func deref(v *float64) float64 {
	if v == nil {
		return 0
	}
	return *v
}

func text(v *string) string {
	if v == nil {
		return ""
	}
	return *v
}

func yesNo(v *int64) string {
	if v != nil && *v != 0 {
		return "是"
	}
	return "否"
}

type accountRow struct {
	Name, Category, Kind *string
	Initial              *float64
	Currency, Icon       *string
	Excluded             *int64
	Bank                 *string
	FeeRate              *float64
	Note, CreatedAt      *string
	UpdatedAt            *int64
	Active, ClosingDay   *int64
	Sort                 int64
	CursorCreated, ID    string
}

func (h handlers) accounts(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	q := query[accountRow]{
		base: `SELECT a.name, a.category, a.account_type, a.initial_balance, a.currency, a.icon, a.exclude_from_total,
			linked.name, a.overseas_fee_rate, a.note, a.created_at, a.updated_at, a.is_active, a.statement_closing_day,
			COALESCE(a.sort_order, 0), COALESCE(a.created_at, ''), a.id
			FROM accounts a LEFT JOIN accounts linked ON linked.id = a.linked_bank_id AND linked.user_id = a.user_id
			WHERE a.user_id = $1`,
		args: []any{id.OwnerID}, csv: "a.sort_order ASC, a.created_at ASC, a.name ASC",
		columns: []string{"COALESCE(a.sort_order, 0)", "COALESCE(a.created_at, '')", "a.name", "a.id"},
		cursor:  func(a accountRow) []any { return []any{a.Sort, a.CursorCreated, a.Name, a.ID} },
		cells: func(a accountRow) []any {
			var rate any = ""
			if a.FeeRate != nil {
				rate = *a.FeeRate
			}
			inactive, day := "否", any("")
			if a.Active != nil && *a.Active == 0 {
				inactive = "是"
			}
			if d := a.ClosingDay; d != nil && *d >= 1 && *d <= 31 { // 其他數字匯不回來，畫面也當成沒有填
				day = *d
			}
			return []any{
				text(a.Name), text(a.Category), text(a.Kind), or(a.Initial, 0), or(a.Currency, "TWD"), or(a.Icon, "fa-wallet"),
				yesNo(a.Excluded), text(a.Bank), rate, text(a.Note), text(a.CreatedAt), or(a.UpdatedAt, ""), inactive, day,
			}
		},
	}
	return Respond(r, h.d, id, File{
		Name: "accounts", Action: "export_accounts", Rows: q.rows(r.Context(), h.d.Store.Pool, IsExcel(r)),
		Columns: []Column{
			{Header: "帳戶名稱"}, {Header: "類別"}, {Header: "帳戶類型"}, {Header: "初始餘額", Kind: Number}, {Header: "幣別"}, {Header: "圖示"},
			{Header: "排除總資產"}, {Header: "連結銀行帳戶"}, {Header: "海外手續費率", Kind: Number, Format: "0.0000"}, {Header: "備註"},
			{Header: "建立時間", Kind: Date}, {Header: "更新時間", Kind: DateTime},
			// 新欄位只能加在最後面，舊版讀到會忽略。
			{Header: "停用"}, {Header: "結帳日", Kind: Number, Format: "0"},
		},
	})
}

type categoryRow struct {
	Type, Name, Parent, Color *string
	Sort                      int64
	ID                        string
}

var hexColor = regexp.MustCompile(`^#(?:[0-9A-Fa-f]{3}|[0-9A-Fa-f]{6})$`)

// color 對應 normalizeHexColor，#abc 展開成 #AABBCC，其他寫法保持原樣。
func color(s string) string {
	if !hexColor.MatchString(s) {
		return s
	}
	if len(s) == 4 {
		s = "#" + strings.Repeat(s[1:2], 2) + strings.Repeat(s[2:3], 2) + strings.Repeat(s[3:4], 2)
	}
	return strings.ToUpper(s)
}

func (h handlers) categories(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	const (
		selected = `SELECT c.type, c.name, p.name, c.color, COALESCE(c.sort_order, 0), c.id
			FROM categories c LEFT JOIN categories p ON p.id = c.parent_id AND p.user_id = c.user_id WHERE c.user_id = $1`
		top = "(c.parent_id IS NULL OR c.parent_id = '')"
	)
	excel, ctx := IsExcel(r), r.Context()
	part := func(condition string) Rows {
		q := query[categoryRow]{
			base: selected + condition, args: []any{id.OwnerID}, csv: top + " DESC, c.sort_order ASC, c.name ASC",
			columns: []string{"COALESCE(c.sort_order, 0)", "c.name", "c.id"},
			cursor:  func(c categoryRow) []any { return []any{c.Sort, c.Name, c.ID} },
			cells: func(c categoryRow) []any {
				kind := "支出"
				if text(c.Type) == "income" {
					kind = "收入"
				}
				return []any{kind, text(c.Name), text(c.Parent), color(text(c.Color))}
			},
		}
		return q.rows(ctx, h.d.Store.Pool, excel)
	}
	rows := part("")
	if excel { // 父分類全部排在子分類之前，分開查詢才能各自分頁
		parents, children := part(" AND "+top), part(" AND NOT "+top)
		rows = func(yield func([]any, error) bool) {
			for _, list := range []Rows{parents, children} {
				for row, err := range list {
					if !yield(row, err) || err != nil {
						return
					}
				}
			}
		}
	}
	return Respond(r, h.d, id, File{
		Name: "categories", Action: "export_categories", Rows: rows,
		Columns: []Column{{Header: "類型"}, {Header: "分類名稱"}, {Header: "上層分類"}, {Header: "顏色"}},
	})
}

type transactionRow struct {
	Date, Type           *string
	Amount               *float64
	Currency             *string
	Original             *float64
	Rate                 *string
	TWD, Fee             *float64
	Excluded             *int64
	Tags, Note, TagNames *string
	Category, Parent     *string
	Account, Destination *string
	IsFee                int64
	FeeCurrency          *string // 手續費的原交易
	FeeOriginal, FeeTWD  *float64
	CreatedAt            int64
	ID                   string
}

var typeNames = map[string]string{"income": "收入", "expense": "支出", "transfer_out": "轉出", "transfer_in": "轉入"}

func (t transactionRow) cells() []any {
	kind := text(t.Type)
	category := text(t.Category)
	if category != "" && text(t.Parent) != "" {
		category = *t.Parent + " > " + category
	}
	fee := ""
	if t.IsFee == 1 {
		fee = "是" // 原交易已經不在
		if amount := cmp.Or(deref(t.FeeOriginal), deref(t.FeeTWD)); amount > 0 {
			fee = cmp.Or(text(t.FeeCurrency), "TWD") + " " + string(store.JSNumber(amount))
		}
	}
	return []any{
		text(t.Date), cmp.Or(typeNames[kind], kind), category, t.Amount, or(t.Currency, "TWD"), or(t.Original, or(t.Amount, "")), or(t.Rate, "1"),
		or(t.TWD, t.Amount), or(t.Fee, 0), // 舊版匯入的 twd_amount 可能是 0，和畫面一樣改用金額
		text(t.Account), text(t.Destination), yesNo(t.Excluded), or(t.TagNames, or(t.Tags, "[]")), text(t.Note), fee,
	}
}

func (h handlers) transactions(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	q := query[transactionRow]{
		base: `SELECT t.date, t.type, t.amount, t.currency, t.original_amount, t.fx_rate, t.twd_amount, t.fx_fee, t.exclude_from_stats, t.tags, t.note,
			(SELECT string_agg(tg.name, '|' ORDER BY tg.name) FROM transaction_tag_links l JOIN transaction_tags tg ON tg.id = l.tag_id AND tg.user_id = l.user_id
				WHERE l.transaction_id = t.id AND l.user_id = t.user_id),
			c.name, pc.name, a.name, ta.name, COALESCE(t.is_fx_fee, 0), main.currency, main.original_amount, main.amount,
			COALESCE(t.created_at, 0), t.id
			FROM transactions t
			LEFT JOIN categories c ON t.category_id = c.id AND c.user_id = t.user_id
			LEFT JOIN categories pc ON c.parent_id = pc.id AND pc.user_id = t.user_id
			LEFT JOIN accounts a ON t.account_id = a.id AND a.user_id = t.user_id
			LEFT JOIN accounts ta ON t.transfer_to_account_id = ta.id AND ta.user_id = t.user_id
			LEFT JOIN transactions main ON t.is_fx_fee = 1 AND main.id = t.linked_id AND main.user_id = t.user_id
			WHERE t.user_id = $1`,
		args: []any{id.OwnerID}, csv: "t.date DESC, t.created_at DESC",
		columns: []string{"t.date", "COALESCE(t.created_at, 0)", "t.id"}, desc: true,
		cursor: func(t transactionRow) []any { return []any{t.Date, t.CreatedAt, t.ID} },
		cells:  transactionRow.cells,
	}
	var dates [2]string
	for i, bound := range [][2]string{{"dateFrom", ">="}, {"dateTo", "<="}} {
		if v := apitoken.QueryValues(r, bound[0]); len(v) > 0 {
			dates[i] = v[0]
		}
		if audit.IsValidISO8601Date(dates[i]) { // 格式不對的日期直接忽略，但稽核仍照原樣記錄
			q.args = append(q.args, dates[i])
			q.base += " AND t.date " + bound[1] + " $" + strconv.Itoa(len(q.args))
		}
	}
	return Respond(r, h.d, id, File{
		Name: "transactions", Action: "export_transactions", Rows: q.rows(r.Context(), h.d.Store.Pool, IsExcel(r)), Range: &dates,
		Columns: []Column{
			{Header: "日期", Kind: Date}, {Header: "類型"}, {Header: "分類"}, {Header: "金額", Kind: Number}, {Header: "幣別"}, {Header: "原始金額", Kind: Number},
			{Header: "匯率", Kind: Number, Format: "0.000000"}, {Header: "台幣金額", Kind: Number}, {Header: "匯兌手續費", Kind: Number}, {Header: "帳戶"},
			{Header: "轉入帳戶"}, {Header: "排除統計"}, {Header: "標籤"}, {Header: "備註"},
			{Header: "手續費原交易"}, // 新欄位只能加在最後面，舊版讀到會忽略。內容見 imports 的 feeOf
		},
	})
}
