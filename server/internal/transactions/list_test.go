package transactions_test

import (
	"fmt"
	"net/url"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type page struct {
	Data, Items []map[string]any
	Total       int
	Page        float64
	PageSize    int
	TotalPages  int
	Sort        string
}

func (e env) list(query string) (page, string) {
	e.t.Helper()
	p := testapi.Read[page](e.t, e.Do("u", "GET", path+"?"+query, ""), 200)
	ids := make([]string, len(p.Data))
	for i, row := range p.Data {
		ids[i], _ = row["id"].(string)
	}
	return p, strings.Join(ids, ",")
}

func seedList(t *testing.T) env {
	t.Helper()
	e := setup(t)
	for i, r := range [][7]string{
		// id、類型、金額、日期、分類、帳戶、備註
		{"a", "expense", "300", "2026-01-01", "lunch", "bank", "Coffee 100%"},
		{"b", "expense", "100", "2026-01-02", "dinner", "cash", "晚餐"},
		{"c", "income", "200", "2026-01-02", "salary", "bank", "薪水"},
		{"d", "expense", "100", "2026-01-03", "", "card", "coffee"},
		{"e", "transfer_out", "50", "2026-01-04", "", "bank", ""},
		{"f", "transfer_in", "50", "2026-01-04", "", "cash", ""},
		{"g", "expense", "70", "2026-12-24", "food", "bank", "明天"},
		{"h", "expense", "10", "2026-01-05", "lunch", "bank", "不計入"},
	} {
		testdb.Exec(t, e.s, `INSERT INTO transactions (id, user_id, type, amount, original_amount, currency, twd_amount, date, category_id, account_id, note, exclude_from_stats, created_at, updated_at)
			VALUES ($1, 'u', $2, $3::text::numeric, $3::text::numeric, 'TWD', $3::text::numeric, $4, NULLIF($5, ''), $6, $7, $8, $9, $9)`,
			r[0], r[1], r[2], r[3], r[4], r[5], r[6], map[bool]int{true: 1}[r[0] == "h"], 100+i)
	}
	testdb.Exec(t, e.s, "INSERT INTO transactions (id, user_id, type, amount, date) VALUES ('z', 'other', 'expense', 1, '2026-01-01')")
	for _, l := range [][2]string{{"a", "trip"}, {"a", "gift"}, {"b", "trip"}, {"c", "stopped"}} {
		testdb.Exec(t, e.s, "INSERT INTO transaction_tag_links (transaction_id, tag_id, user_id, created_at) VALUES ($1, $2, 'u', 1)", l[0], l[1])
	}
	return e
}

func TestListFilterAndSort(t *testing.T) {
	e := seedList(t)
	for query, want := range map[string]string{
		"":                                  "g,h,f,e,d,c,b,a",
		"sort=&type=&categoryId=&dateFrom=": "g,h,f,e,d,c,b,a", // 空字串等於沒有送
		"sort=DATE_ASC":                     "a,c,b,d,f,e,h,g",
		"sort=amount_desc":                  "a,c,d,b,g,e,f,h",
		"sort=amount_asc":                   "h,e,f,g,d,b,c,a",
		"sort=type_asc":                     "g,h,d,b,a,c,f,e",
		"sort=account_asc":                  "g,h,e,c,a,d,f,b",
		"sort=category_asc&type=expense&dateTo=2026-01-02":  "b,a",
		"dateFrom=2026-01-02&dateTo=2026-01-03":             "d,c,b",
		"type=all":                                          "g,h,f,e,d,c,b,a",
		"type=transfer":                                     "f,e",
		"type=transfer&excludeTransfer=1":                   "",
		"type=future":                                       "g",
		"type=income":                                       "c",
		"type=unknown":                                      "",
		"excludeTransfer=TRUE":                              "g,h,d,c,b,a",
		"excludeTransfer=yes":                               "g,h,f,e,d,c,b,a",
		"categoryId=food":                                   "g,h,b,a",
		"categoryId=food&categoryMatch=exact":               "g",
		"categoryId=" + url.QueryEscape(" lunch , salary,"): "h,c,a",
		"categoryId=all":                                    "g,h,f,e,d,c,b,a",
		"categoryId=,":                                      "g,h,f,e,d,c,b,a",
		"categoryId=none":                                   "",
		"categoryId=__uncategorized__":                      "d",
		"includedInStats=1":                                 "g,d,c,b,a",
		"includedInStats=true":                              "g,h,f,e,d,c,b,a",
		"accountId=cash":                                    "f,b",
		"accountId=all":                                     "g,h,f,e,d,c,b,a",
		"keyword=COFFEE":                                    "d,a",
		"keyword=+%E6%99%9A%E9%A4%90+":                      "b",
		"keyword=100%":                                      "a", // 錯誤的 % 編碼照原樣使用
		"keyword=c_ffee":                                    "d,a",
		"keyword=a;b":                                       "",
		"tagIds=trip":                                       "b,a",
		"tagIds=trip,gift":                                  "b,a",
		"tagIds=trip,gift&tagMode=ALL":                      "a",
		"tagIds=stopped":                                    "c",
		"tagIds=,&tagMode=all":                              "g,h,f,e,d,c,b,a",
		"type=income&type=expense":                          "c",
	} {
		if p, got := e.list(query); got != want || p.Total != len(p.Data) || len(p.Items) != len(p.Data) {
			t.Errorf("%q 得到 %s（共 %d 筆），應為 %s", query, got, p.Total, want)
		}
	}
	e.Want("u", "GET", path+"?sort=date", "", 400, validation("sort 參數格式無效", "sort"))
	e.Want("u", "GET", path+"?limit=501&sort=date", "", 400, `{"error":"每頁最多 500 筆","code":"PageSizeOutOfRange"}`)
	e.Want("u", "GET", path+"?tagIds=none", "", 400, `{"error":"標籤不存在或無權限","code":"TagNotFound"}`)
	e.Want("", "GET", path, "", 401, `{"error":"未登入"}`)
}

func TestListPages(t *testing.T) {
	e := seedList(t)
	for query, want := range map[string]string{
		"limit=3":                  "g,h,f 1 3 3",
		"limit=3&page=2":           "e,d,c 2 3 3",
		"limit=3&page=3":           "b,a 3 3 3",
		"limit=3&page=9":           " 9 3 3",
		"limit=%203abc&page=2.9":   "e,d,c 2 3 3",
		"limit=0&page=0":           "g,h,f,e,d,c,b,a 1 20 1",
		"limit=-5&page=x":          "g,h,f,e,d,c,b,a 1 20 1",
		"limit=500&page=":          "g,h,f,e,d,c,b,a 1 500 1",
		"limit=5&type=x&page=%2B1": " 1 5 0",
	} {
		p, ids := e.list(query)
		if got := fmt.Sprintf("%s %v %d %d", ids, p.Page, p.PageSize, p.TotalPages); got != want {
			t.Errorf("%q 得到 %q，應為 %q", query, got, want)
		}
	}
	for _, query := range []string{"page=-1", "page=" + strings.Repeat("9", 30), "page=" + strings.Repeat("9", 400)} {
		if w := e.Do("u", "GET", path+"?"+query, ""); w.Code != 500 {
			t.Errorf("%.20s 得到 %d，Node 是 500", query, w.Code)
		}
	}
	if p, _ := e.list("sort=Amount_ASC"); p.Sort != "amount_asc" {
		t.Error(p.Sort)
	}
}

func TestListFields(t *testing.T) {
	e := seedList(t)
	testdb.Exec(t, e.s, "INSERT INTO recurring (id, user_id, type, amount, frequency, start_date, note) VALUES ('r', 'u', 'expense', 1, 'monthly', '2026-01-01', '房租')")
	testdb.Exec(t, e.s, "UPDATE transactions SET source_recurring_id = 'r', currency = 'bad!', fx_rate = NULL, original_amount = 0, twd_amount = 0, scheduled_date = '2026-01-01' WHERE id = 'a'")
	for i, id := range []string{"late", "early"} {
		testdb.Exec(t, e.s, `INSERT INTO transaction_attachments (id, user_id, transaction_id, storage, filename, mime_type, byte_size, created_at) VALUES ($1, 'u', 'a', 'local', 'x', 'image/png', 1, $2)`, id, 9-i)
	}
	testdb.Exec(t, e.s, `INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, transaction_id, allocation_method)
		VALUES ('i', 'u', 'AB12345678', '2026-01-01', '2026-01-01T00:00:00Z', '11502', '商店', '1', 300, 'a', 'proportional')`)
	p, _ := e.list("keyword=Coffee+100&includeLinkedInvoice=1")
	row := p.Data[0]
	for k, want := range map[string]any{
		"user_id": "u", "amount": 300.0, "category_id": "lunch", "categoryId": "lunch", "accountId": "bank", "toAccountId": nil,
		"currency": "TWD", "original_amount": 0.0, "originalAmount": 300.0, "fx_rate": nil, "fxRate": "1", "fxFee": 0.0, "twdAmount": 300.0,
		"excludeFromStats": false, "isFxFee": false, "aiCreated": false, "noteAiModified": false, "repaymentSummaryId": "", "linkedId": "",
		"sourceRecurringId": "r", "sourceRecurringName": "房租", "source_recurring_name": "房租", "scheduledDate": "2026-01-01",
		"createdAt": 100.0, "updatedAt": 100.0, "attachmentCount": 2.0, "attachment_count": 2.0, "firstAttachmentId": "early",
	} {
		if got, ok := row[k]; !ok || got != want {
			t.Errorf("%s 是 %#v，應為 %#v", k, got, want)
		}
	}
	if got := fmt.Sprint(row["linkedInvoice"], row["tags"]); got != "map[id:i invoiceNumber:AB12345678 sellerName:商店] [map[color:#112233 id:gift isActive:true name:gift] map[color:#112233 id:trip isActive:true name:trip]]" {
		t.Error(got)
	}
	if p, _ = e.list("keyword=coffee&sort=date_desc"); len(p.Data[0]["tags"].([]any)) != 0 {
		t.Error("沒有標籤時應是空陣列")
	}
	row = p.Data[0]
	if _, ok := row["linkedInvoice"]; ok || row["sourceRecurringName"] != nil || row["source_recurring_name"] != "（未命名配方）" || row["firstAttachmentId"] != nil {
		t.Errorf("%v", row)
	}
	if p, _ = e.list("keyword=coffee&includeLinkedInvoice=1"); p.Data[0]["linkedInvoice"] != nil {
		t.Error("沒有發票時應是 null")
	}
}
