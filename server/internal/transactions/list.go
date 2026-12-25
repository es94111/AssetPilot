package transactions

import (
	"cmp"
	"context"
	"encoding/json/jsontext"
	"errors"
	"fmt"
	"maps"
	"math"
	"net/http"
	"regexp"
	"slices"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/invoices"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tags"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	defaultPageSize = 20
	maxPageSize     = 500
	uncategorized   = "__uncategorized__"
	countedInStats  = " AND t.type IN ('income', 'expense')"
)

var sortPattern = regexp.MustCompile(`\A(date|amount|account|category|type)_(asc|desc)\z`)

// orderBy 的 %s 是方向。最後都再依 t.id 排序，換頁時才不會重複或遺漏。
var orderBy = map[string]string{
	"date":     "t.date %s, t.created_at DESC",
	"amount":   "t.amount %s, t.date DESC",
	"type":     "t.type %s, t.date DESC",
	"account":  "acc.name %s, t.date DESC",
	"category": "cat.name %s, t.date DESC",
}

// rowColumns 是清單每一列的欄位，還要經過 addFields。t 是交易，r 是產生它的固定收支。
const rowColumns = `t.*,
			COALESCE(NULLIF(r.note, ''), '（未命名配方）') AS source_recurring_name,
			(SELECT COUNT(*) FROM transaction_attachments ta WHERE ta.transaction_id = t.id AND ta.user_id = t.user_id) AS attachment_count,
			(SELECT ta.id FROM transaction_attachments ta WHERE ta.transaction_id = t.id AND ta.user_id = t.user_id ORDER BY ta.created_at ASC LIMIT 1) AS first_attachment_id`

type listResponse struct {
	Data       []map[string]any `json:"data"`
	Items      []map[string]any `json:"items"`
	Total      int64            `json:"total"`
	Page       jsontext.Value   `json:"page"`
	PageSize   int              `json:"pageSize"`
	TotalPages int64            `json:"totalPages"`
	Sort       string           `json:"sort"`
	Summary    *listSummary     `json:"summary,omitempty"` // summary=1 才有
}

func (h handlers) list(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	q := query(r.URL.RawQuery)
	size := defaultPageSize
	if n := parseInt(q.get("limit")); n > 0 && !math.IsInf(n, 0) {
		if n > maxPageSize {
			return nil, reject(http.StatusBadRequest, "PageSizeOutOfRange", "每頁最多 500 筆")
		}
		size = int(n)
	}
	field, direction := "date", "desc"
	if raw := q.get("sort"); raw != "" {
		m := sortPattern.FindStringSubmatch(strings.ToLower(raw))
		if m == nil {
			return nil, invalid("sort", "sort 參數格式無效")
		}
		field, direction = m[1], m[2]
	}
	page := parseInt(q.get("page"))
	if math.IsNaN(page) || page == 0 {
		page = 1
	}
	offset := (page - 1) * float64(size)
	if math.IsInf(offset, 0) {
		return nil, errors.New("交易清單的頁數超出範圍")
	}
	today, err := usertime.Today(h.d.Now(), id.Timezone)
	if err != nil {
		return nil, err
	}

	out := listResponse{Page: store.JSNumber(page), PageSize: size, Sort: field + "_" + direction}
	err = h.d.Store.ReadSnapshot(r.Context(), func(tx pgx.Tx) error {
		f, err := newFilter(r.Context(), tx, id.OwnerID, today, q)
		if err != nil {
			return err
		}
		from := "transactions t"
		switch field {
		case "account":
			from += " LEFT JOIN accounts acc ON acc.id = t.account_id AND acc.user_id = t.user_id"
		case "category":
			from += " LEFT JOIN categories cat ON cat.id = t.category_id AND cat.user_id = t.user_id"
		}
		from += " LEFT JOIN recurring r ON r.id = t.source_recurring_id AND r.user_id = t.user_id"
		// nosemgrep: go.lang.security.injection.tainted-sql-string.tainted-sql-string -- 條件由固定的片段組成，值都用參數傳入
		if err := tx.QueryRow(r.Context(), "SELECT COUNT(*) FROM "+from+" WHERE "+f.where, f.args...).Scan(&out.Total); err != nil {
			return err
		}
		columns, join := invoiceColumns(q, id)
		rows, err := tx.Query(r.Context(), fmt.Sprintf(`SELECT `+rowColumns+`%s
			FROM %s%s WHERE %s ORDER BY %s, t.id ASC LIMIT %d OFFSET %s`,
			columns, from, join, f.where, fmt.Sprintf(orderBy[field], direction), size, store.JSNumber(offset)), f.args...)
		if err != nil {
			return err
		}
		if out.Items, err = pgx.CollectRows(rows, store.RowMap); err != nil {
			return err
		}
		if q.get("summary") == "1" {
			if out.Summary, err = f.summarize(r.Context(), tx, out.Items); err != nil {
				return err
			}
		}
		return addFields(r.Context(), tx, id.OwnerID, out.Items, f.reportAmount)
	})
	if err != nil {
		return nil, err
	}
	out.Data = out.Items
	out.TotalPages = (out.Total + int64(size) - 1) / int64(size)
	return httpapi.JSON(http.StatusOK, out)
}

// invoiceColumns 只有自己的個人帳本才查得到連結的發票，其他情況固定是 null。
func invoiceColumns(q query, id auth.Identity) (columns, join string) {
	if q.get("includeLinkedInvoice") != "1" {
		return "", ""
	}
	if !invoices.CanUsePersonalInvoices(id.OwnerID, id.ActorID, id.Ledger != nil && id.Ledger.Shared) {
		return `, NULL AS "linkedInvoice"`, ""
	}
	return `, CASE WHEN inv.id IS NOT NULL THEN json_build_object(
			'id', inv.id, 'invoiceNumber', inv.invoice_number, 'sellerName', inv.seller_name) END AS "linkedInvoice"`,
		" LEFT JOIN expense_invoices inv ON inv.transaction_id = t.id AND inv.user_id = t.user_id AND t.type = 'expense'"
}

// filter 是清單的條件，交易資料表的別名是 t。
type filter struct {
	where string
	args  []any
	// reportAmount 只有依報表分類篩選時才有：發票拆到這些分類的金額。splitIDs 是有拆分的交易。
	reportAmount func(row map[string]any) float64
	splitIDs     []string
}

// add 接上一個條件，clause 的 ? 會換成參數編號。
func (f *filter) add(clause string, args ...any) {
	for _, arg := range args {
		f.args = append(f.args, arg)
		clause = strings.Replace(clause, "?", "$"+strconv.Itoa(len(f.args)), 1)
	}
	f.where += clause
}

func newFilter(ctx context.Context, tx pgx.Tx, ownerID, today string, q query) (*filter, error) {
	f := &filter{}
	f.add("t.user_id = ?", ownerID)
	from, to := q.get("dateFrom"), q.get("dateTo")
	if from != "" {
		f.add(" AND t.date >= ?", from)
	}
	if to != "" {
		f.add(" AND t.date <= ?", to)
	}
	switch kind := q.get("type"); kind {
	case "", "all":
	case "transfer":
		f.add(" AND t.type IN ('transfer_in', 'transfer_out')")
	case "future":
		f.add(" AND t.date > ?", today)
	default:
		f.add(" AND t.type = ?", kind)
	}
	if raw := strings.ToLower(q.get("excludeTransfer")); raw == "1" || raw == "true" {
		f.add(" AND t.type NOT IN ('transfer_in', 'transfer_out')")
	}
	if err := f.addCategory(ctx, tx, ownerID, from, to, q); err != nil {
		return nil, err
	}
	if q.get("includedInStats") == "1" {
		f.add(countedInStats + " AND t.exclude_from_stats = 0")
	}
	if account := q.get("accountId"); account != "" && account != "all" {
		f.add(" AND t.account_id = ?", account)
	}
	if keyword := jsin.Trim(q.get("keyword")); keyword != "" {
		f.addKeyword(ownerID, keyword)
	}
	if ids := tags.DedupeIDs(strings.Split(q.get("tagIds"), ",")); len(ids) > 0 {
		if err := tags.AssertUsable(ctx, tx, ownerID, ids, false); err != nil {
			return nil, err
		}
		sql, args := tags.Filter(ids, tags.ParseMode(q.get("tagMode")), len(f.args)+1)
		f.where += sql
		f.args = append(f.args, args...)
	}
	if q.get("mergeTransfers") == "1" {
		f.mergeTransfers()
	}
	return f, nil
}

// mergeTransfers 讓一筆轉帳只列一次。轉出那一列也符合條件時，略過轉入那一列；
// 只看某個帳戶之類只有一邊符合的情況照樣列出。子查詢裡的 t 是另一邊，條件與參數完全相同。
func (f *filter) mergeTransfers() {
	f.where += ` AND NOT (t.type = 'transfer_in' AND COALESCE(t.linked_id, '') IN (
		SELECT t.id FROM transactions t WHERE ` + f.where + ` AND t.type = 'transfer_out'))`
}

var amountPattern = regexp.MustCompile(`\A[0-9][0-9,]*(\.[0-9]+)?\z`)

// addKeyword 找備註、分類、父分類、帳戶與標籤的名稱，輸入數字時也找相同的金額。
// % 與 _ 沒有跳脫，可以當萬用字元（和 v6 相同）。
func (f *filter) addKeyword(ownerID, keyword string) {
	like := "%" + keyword + "%"
	clause, args := `LOWER(t.note) LIKE LOWER(?)
		OR t.category_id IN (SELECT k.id FROM categories k LEFT JOIN categories up ON up.id = k.parent_id AND up.user_id = k.user_id
			WHERE k.user_id = ? AND (LOWER(k.name) LIKE LOWER(?) OR LOWER(up.name) LIKE LOWER(?)))
		OR t.account_id IN (SELECT k.id FROM accounts k WHERE k.user_id = ? AND LOWER(k.name) LIKE LOWER(?))
		OR t.id IN (SELECT l.transaction_id FROM transaction_tag_links l JOIN transaction_tags k ON k.id = l.tag_id AND k.user_id = l.user_id
			WHERE k.user_id = ? AND LOWER(k.name) LIKE LOWER(?))`, []any{like, ownerID, like, like, ownerID, like, ownerID, like}
	if amountPattern.MatchString(keyword) {
		amount := strings.ReplaceAll(keyword, ",", "")
		clause += " OR t.amount = ?::text::numeric OR t.original_amount = ?::text::numeric"
		args = append(args, amount, amount)
	}
	f.add(" AND ("+clause+")", args...)
}

func (f *filter) addCategory(ctx context.Context, tx pgx.Tx, ownerID, from, to string, q query) error {
	raw := q.get("categoryId")
	ids := tags.DedupeIDs(strings.Split(raw, ","))
	if raw == "all" || len(ids) == 0 {
		return nil
	}
	missing := raw == uncategorized
	if !missing && q.get("categoryMatch") != "exact" {
		children, err := dbq.New(tx).TransactionsChildCategories(ctx, dbq.TransactionsChildCategoriesParams{UserID: ownerID, ParentIds: ids})
		if err != nil {
			return err
		}
		ids = append(ids, children...)
	}
	original, args := "t.category_id = ANY(?::text[])", []any{ids}
	if missing {
		original, args = "NULLIF(t.category_id, '') IS NULL", nil
	}
	if q.get("categorySource") == "report" && q.get("type") == "expense" && q.get("includedInStats") == "1" {
		shares, err := invoices.CategoryShares(ctx, tx, ownerID, from, to)
		if err != nil {
			return err
		}
		report := splitShares(shares, ids)
		args = append(append([]any{report.matches}, args...), report.classified)
		f.add(" AND (t.id = ANY(?::text[]) OR ("+original+" AND NOT (t.id = ANY(?::text[]))))", args...)
		f.splitIDs = slices.AppendSeq([]string{}, maps.Keys(report.amounts)) // 不能是 nil，SQL 會當成 NULL
		f.reportAmount = func(row map[string]any) float64 {
			split, ok := report.amounts[text(row["id"])]
			if !ok {
				return number(row["amount"])
			}
			category := text(row["category_id"])
			if missing && category == "" || !missing && slices.Contains(ids, category) {
				return split.matched + split.original
			}
			return split.matched
		}
	} else {
		f.add(" AND "+original, args...)
	}
	if missing {
		f.add(countedInStats + " AND COALESCE(t.exclude_from_stats, 0) = 0")
	}
	return nil
}

// reportShares 對應 reportCategoryMatches 的結果。
type reportShares struct {
	matches    []string // 有品項屬於這些分類的交易
	classified []string // 每個品項都另外指定分類，交易本身的分類已經不算數
	amounts    map[string]struct{ matched, original float64 }
}

func splitShares(shares map[string][]invoices.CategoryShare, ids []string) reportShares {
	out := reportShares{matches: []string{}, classified: []string{}, amounts: map[string]struct{ matched, original float64 }{}}
	for id, items := range shares {
		split := out.amounts[id]
		for _, item := range items {
			if item.CategoryID == nil {
				split.original += float64(item.Amount)
			} else if slices.Contains(ids, *item.CategoryID) {
				split.matched += float64(item.Amount)
			}
		}
		if split.matched > 0 {
			out.matches = append(out.matches, id)
		}
		if split.original == 0 {
			out.classified = append(out.classified, id)
		}
		out.amounts[id] = split
	}
	return out
}

// addFields 在資料庫欄位之外，補上網頁使用的 camelCase 欄位。
func addFields(ctx context.Context, tx pgx.Tx, ownerID string, rows []map[string]any, reportAmount func(map[string]any) float64) error {
	ids := make([]string, len(rows))
	for i, row := range rows {
		ids[i] = text(row["id"])
	}
	tagged, err := tags.ForTransactions(ctx, tx, ownerID, ids)
	if err != nil {
		return err
	}
	for i, row := range rows {
		amount := number(row["amount"])
		original := number(row["original_amount"])
		if !(original > 0) {
			original = amount
		}
		recurring := optional(text(row["source_recurring_id"]))
		row["sourceRecurringName"] = nil
		if recurring != nil {
			row["sourceRecurringName"] = row["source_recurring_name"]
		}
		if reportAmount != nil {
			row["reportCategoryAmount"] = store.JSNumber(reportAmount(row))
		}
		row["categoryId"], row["accountId"] = row["category_id"], row["account_id"]
		row["toAccountId"] = optional(text(row["transfer_to_account_id"]))
		row["currency"] = money.NormalizeCurrency(text(row["currency"]))
		row["originalAmount"] = store.JSNumber(original)
		row["fxRate"] = cmp.Or(text(row["fx_rate"]), "1")
		row["fxFee"] = store.JSNumber(number(row["fx_fee"]))
		row["twdAmount"] = store.JSNumber(cmp.Or(number(row["twd_amount"]), amount))
		row["excludeFromStats"] = number(row["exclude_from_stats"]) == 1
		row["isFxFee"] = number(row["is_fx_fee"]) == 1
		row["aiCreated"] = number(row["ai_created"]) == 1
		row["noteAiModified"] = number(row["note_ai_modified"]) == 1
		row["repaymentSummaryId"] = text(row["repayment_summary_id"])
		row["linkedId"] = text(row["linked_id"])
		row["sourceRecurringId"] = recurring
		row["scheduledDate"] = optional(text(row["scheduled_date"]))
		row["createdAt"], row["updatedAt"] = row["created_at"], row["updated_at"]
		row["attachmentCount"] = row["attachment_count"]
		row["firstAttachmentId"] = row["first_attachment_id"]
		row["tags"] = tagged[ids[i]]
	}
	return nil
}

func text(v any) string {
	s, _ := v.(string)
	return s
}

// number 讀取 RowMap 的數字，NULL 當成 0。
func number(v any) float64 {
	switch n := v.(type) {
	case int64:
		return float64(n)
	case float64: // 從 SQLite 搬來的資料庫，整數欄位是 double precision
		return n
	case jsontext.Value:
		f, _ := strconv.ParseFloat(string(n), 64)
		return f
	}
	return 0
}
