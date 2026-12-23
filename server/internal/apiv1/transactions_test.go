package apiv1

import (
	"encoding/base64"
	"fmt"
	"net/url"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type page struct {
	Transactions []transaction `json:"transactions"`
	Total        int           `json:"total"`
	NextCursor   *string       `json:"nextCursor"`
}

func (e *env) list(query string) page {
	e.t.Helper()
	return testapi.Read[page](e.t, e.do("u", "GET", "/transactions?"+query, ""), 200)
}

func (p page) ids() string {
	out := make([]string, len(p.Transactions))
	for i, x := range p.Transactions {
		out[i] = x.ID
	}
	return strings.Join(out, " ")
}

// 同一天、同一毫秒有很多筆時，每一種頁數都要剛好走完全部，不重複也不遺漏。
func TestPagesNeverRepeatOrSkip(t *testing.T) {
	e := setup(t)
	var want []string
	for i := range 12 { // 三天，每天的時間有相同的、也有 NULL
		id := fmt.Sprintf("t%02d", i)
		e.spend(id, "u", "expense", 1, fmt.Sprintf("2026-11-%02d", 20-i/8), int64(5-i/4%2), nil, nil, "")
		want = append(want, id)
	}
	e.exec("UPDATE transactions SET created_at = NULL WHERE id IN ('t10', 't11')")
	slices.SortFunc(want, func(a, b string) int { // 依 (日期, 建立時間, id) 由大到小
		key := func(id string) string {
			return testdb.One[string](t, e.s, "SELECT date || COALESCE(created_at, 0) || id FROM transactions WHERE id = $1", id)
		}
		return strings.Compare(key(b), key(a))
	})
	e.spend("fee", "u", "expense", 1, "2026-11-20", 5, nil, nil, "")
	e.exec("UPDATE transactions SET is_fx_fee = 1 WHERE id = 'fee'")
	e.spend("move", "u", "transfer_out", 1, "2026-11-20", 5, nil, nil, "")
	e.spend("theirs", "other", "expense", 1, "2026-11-20", 5, nil, nil, "")
	for size := 1; size <= 13; size++ {
		var got []string
		query := fmt.Sprint("limit=", size)
		for next := query; ; {
			p := e.list(next)
			if p.Total != 12 || len(p.Transactions) > size {
				t.Fatalf("每頁 %d 筆時總數是 %d，這一頁有 %d 筆", size, p.Total, len(p.Transactions))
			}
			if p.ids() != "" {
				got = append(got, strings.Fields(p.ids())...)
			}
			if p.NextCursor == nil {
				break
			}
			if len(got) > 12 {
				t.Fatal("游標沒有前進")
			}
			next = query + "&cursor=" + *p.NextCursor
		}
		if !slices.Equal(got, want) {
			t.Errorf("每頁 %d 筆時得到 %v，應為 %v", size, got, want)
		}
	}
	// 換頁途中刪掉游標指向的那一筆，或新增更新的交易，後面的頁都不受影響。
	first := e.list("limit=5")
	e.exec("DELETE FROM transactions WHERE id = $1", want[4])
	e.spend("zz", "u", "expense", 1, "2026-12-01", 9, nil, nil, "")
	if got := e.list("limit=200&cursor=" + *first.NextCursor); got.ids() != strings.Join(want[5:], " ") || got.Total != 12 {
		t.Errorf("得到 %s（共 %d 筆）", got.ids(), got.Total)
	}
}

func TestListFilters(t *testing.T) {
	e := setup(t)
	e.basics("u", "")
	for i, x := range []struct {
		kind, date    string
		cat, acc, not any
	}{
		{"expense", "2026-11-20", "lunch", "bank", "Coffee 100% 好喝"}, {"expense", "2026-11-19", "dinner", nil, "coffee shop"},
		{"income", "2026-11-18", nil, nil, "1000 元 a_b"}, {"expense", "2026-11-17", "", "bank", `路徑 C:\temp axb`}, {"expense", "2026-11-16", "food", nil, nil},
	} {
		e.spend(fmt.Sprint(i), "u", x.kind, 100, x.date, 1, x.cat, x.acc, x.not)
	}
	for query, want := range map[string]string{
		"": "0 1 2 3 4", "limit=500": "0 1 2 3 4", "limit=%20%20": "0 1 2 3 4", "limit=0002": "0 1", "type=income": "2", "type=%20expense%20": "0 1 3 4",
		"dateFrom=2026-11-18&dateTo=2026-11-19": "1 2", "categoryId=food": "0 1 4", "categoryId=lunch": "0", "categoryId=absent": "", "accountId=bank": "0 3",
		"uncategorized=true": "2 3", "uncategorized=false&categoryId=lunch": "0", "q=COFFEE": "0 1", "q=" + url.QueryEscape("100%"): "0",
		"q=" + url.QueryEscape("%"): "0", "q=_": "2", "q=a_b": "2", "q=" + url.QueryEscape(`\`): "3", "q=" + url.QueryEscape(`C:\t`): "3", "q=" + url.QueryEscape(`\%`): "",
		"q=" + url.QueryEscape("' OR 1=1 --"): "",
	} {
		if got := e.list(query).ids(); got != want {
			t.Errorf("%q 得到 %q，應為 %q", query, got, want)
		}
	}
	if p := e.list("type=expense&limit=2"); p.Total != 4 || p.NextCursor == nil || *p.NextCursor != base64.RawURLEncoding.EncodeToString([]byte(`{"date":"2026-11-19","createdAt":1,"id":"1"}`)) {
		t.Errorf("得到 %+v", p)
	}
	if got := e.read(200, "viewer", "GET", "/transactions?ledgerId=shared", ""); got["total"] != 0.0 || got["nextCursor"] != nil {
		t.Errorf("共用帳本得到 %v", got)
	}
}

// 多個參數都錯時回報 Node 最先檢查的那一個。
func TestListValidation(t *testing.T) {
	e := setup(t)
	encode := func(s string) string { return base64.RawURLEncoding.EncodeToString([]byte(s)) }
	long := strings.Repeat("x", 129)
	limit := badField("limit", "limit 必須為正整數")
	cursor := badField("cursor", "cursor 格式無效")
	for _, c := range [][2]string{
		{"type=income&type=expense&dateFrom=a&dateFrom=b", badField("dateFrom", "dateFrom 不可重複傳遞")},
		{"limit=0&q=a&q=b", badField("q", "q 不可重複傳遞")},
		{"limit=0&dateFrom=bad", limit}, {"limit=-1", limit}, {"limit=1.5", limit}, {"limit=1e2", limit}, {"limit=9007199254740992", limit}, {"limit=%EF%BC%91", limit},
		{"dateFrom=2026/11/20&dateTo=bad", badField("dateFrom", "dateFrom 格式無效")}, {"dateTo=2026-02-30&type=x", badField("dateTo", "dateTo 格式無效")},
		{"dateFrom=2026-11-20&dateTo=2026-11-19", badField("dateTo", "dateFrom 不可晚於 dateTo")},
		{"type=transfer_out", badField("type", "type 必須為 income 或 expense")},
		{"accountId=" + long + "&categoryId=" + long, badField("categoryId", "categoryId 格式無效")}, {"accountId=" + long, badField("accountId", "accountId 格式無效")},
		{"uncategorized=yes&categoryId=a", badField("uncategorized", "uncategorized 必須為 true 或 false")},
		{"uncategorized=true&categoryId=a", badField("uncategorized", "categoryId 與 uncategorized=true 不可同時使用")},
		{"q=" + strings.Repeat("x", 201) + "&cursor=!", badField("q", "q 長度不可超過 200 字")},
		{"cursor=!!!", cursor}, {"cursor=" + encode("not json"), cursor}, {"cursor=" + encode(`{"date":"2026-13-01","createdAt":1,"id":"x"}`), cursor},
		{"cursor=" + encode(`{"date":"2026-11-20","createdAt":-1,"id":"x"}`), cursor},
	} {
		// 參數在選帳本之前檢查，帳本不存在也先回報參數錯誤。
		e.want("u", "GET", "/transactions?ledgerId=absent&"+c[0], "", 400, c[1])
	}
	if got := e.list("q=" + strings.Repeat("%F0%9F%8C%95", 100)); got.Total != 0 { // 100 個 emoji 剛好 200 個字
		t.Errorf("得到 %+v", got)
	}
}

// 對應「單筆 GET/PATCH/DELETE」。
func TestSingleTransaction(t *testing.T) {
	e := setup(t)
	e.basics("u", "")
	e.subscribe("u")
	created := e.read(201, "u", "POST", "/transactions", `{"type":"expense","amount":10,"currency":"USD","fxRate":32,"fxFee":5,"date":"2026-11-20","note":"國外餐廳"}`)["transaction"].(obj)
	id := created["id"].(string)
	fee := testdb.One[string](t, e.s, "SELECT id FROM transactions WHERE is_fx_fee = 1 AND linked_id = $1", id)
	e.spend("move", "u", "transfer_in", 1, "2026-11-20", 1, nil, nil, "")
	path, missing := "/transactions/"+id, failure("NotFound", "找不到交易")
	version := int64(e.read(200, "u", "GET", path, "")["transaction"].(obj)["updatedAt"].(float64))
	e.want("u", "GET", path, "", 200, fmt.Sprintf(`{"transaction":{"id":%q,"type":"expense","amount":320,"originalAmount":10,"currency":"USD","date":"2026-11-20",
		"categoryId":null,"accountId":null,"note":"國外餐廳","excludeFromStats":false,"updatedAt":%d}}`, id, version))
	full := `{"type":"expense","amount":12,"currency":"USD","fxRate":32,"fxFee":6,"date":"2026-11-21","categoryId":"lunch","tagIds":["trip"],"note":"更正"`
	for _, c := range [][2]string{{"other", id}, {"u", fee}, {"u", "move"}, {"u", "absent"}} {
		e.want(c[0], "GET", "/transactions/"+c[1], "", 404, missing)
		e.want(c[0], "PATCH", "/transactions/"+c[1], full+"}", 404, missing)
		e.want(c[0], "DELETE", "/transactions/"+c[1], "", 404, missing)
	}
	for _, c := range [][2]string{
		{`{"type":5,"amount":true}`, badField("type", "type 格式無效")}, {`{"note":1}`, badField("note", "note 格式無效")}, {`{"amount":true,"excludeFromStats":1}`, badField("amount", "amount 格式無效")},
		{`{"expectedUpdatedAt":[]}`, badField("expectedUpdatedAt", "expectedUpdatedAt 格式無效")}, {`{"excludeFromStats":1}`, badField("excludeFromStats", "excludeFromStats 必須為布林值")},
		{`{"tagIds":"trip"}`, badField("tagIds", "tagIds 必須為字串陣列")}, {`{"tagIds":["trip",1]}`, badField("tagIds", "tagIds 必須為字串陣列")},
	} {
		e.want("u", "PATCH", path+"?ledgerId=absent", c[0], 400, c[1]) // 型別在選帳本之前檢查
	}
	e.want("u", "PATCH", path, `{"date":"2026-11-21","amount":1}`, 400, badField("type", "type 必須為 income 或 expense"))
	e.want("u", "PATCH", path, `{"type":"expense","date":"2026-11-21","amount":1,"categoryId":"salary"}`, 400, badField("categoryId", "分類類型必須與交易類型相同"))
	e.want("u", "PATCH", path, `{"type":"expense","date":"2026-11-21","amount":1,"tagIds":["absent"]}`, 400, failure("TagNotFound", "標籤不存在或無權限"))
	stale := fmt.Sprintf(`{"error":"此筆已被其他裝置修改，請重新整理後再操作","code":"OptimisticLockConflict","serverUpdatedAt":%d}`, version)
	e.want("u", "PATCH", path, full+`,"expectedUpdatedAt":1}`, 409, stale)
	if n := len(e.events()); n != 1 {
		t.Fatalf("失敗的修改也送出 Webhook，共 %d 則", n)
	}

	patched := e.read(200, "u", "PATCH", path, full+fmt.Sprintf(`,"expectedUpdatedAt":"%d"}`, version))
	next := int64(patched["transaction"].(obj)["updatedAt"].(float64))
	if canonical(t, e.do("u", "GET", path, "").Body.String()) != canonical(t, fmt.Sprintf(`{"transaction":{"id":%q,"type":"expense","amount":384,"originalAmount":12,"currency":"USD","date":"2026-11-21",
		"categoryId":"lunch","accountId":null,"note":"更正","excludeFromStats":false,"updatedAt":%d}}`, id, next)) || patched["fxFee"] != 6.0 || len(patched["transaction"].(obj)) != 11 || next <= version {
		t.Errorf("得到 %v", patched)
	}
	if e.count("transactions WHERE id = $1 AND amount = 6 AND category_id = 'lunch'", fee) != 1 || e.count("transaction_tag_links WHERE transaction_id = $1", id) != 1 {
		t.Error("手續費或標籤沒有跟著修改")
	}

	stale = strings.Replace(stale, fmt.Sprint(version), fmt.Sprint(next), 1)
	e.want("u", "DELETE", path, `{"expectedUpdatedAt":{}}`, 400, badField("expectedUpdatedAt", "expectedUpdatedAt 格式無效"))
	e.want("u", "DELETE", path+"?expectedUpdatedAt=1", "", 409, stale)
	e.want("u", "DELETE", fmt.Sprintf("%s?expectedUpdatedAt=%d", path, next), `{"expectedUpdatedAt":1}`, 409, stale) // 本文優先
	e.want("u", "DELETE", path+"?expectedUpdatedAt=", "", 400, failure("MissingExpectedUpdatedAt", "請帶 expected_updated_at"))
	e.want("u", "DELETE", fmt.Sprintf("%s?expectedUpdatedAt=%d", path, next), "", 200, fmt.Sprintf(`{"ok":true,"id":%q}`, id))
	e.want("u", "DELETE", path, "", 404, missing)
	if n := e.count("transactions"); n != 1 {
		t.Errorf("手續費沒有一起刪除，剩下 %d 筆", n)
	}
	events := e.events()
	if len(events) != 3 || !strings.HasPrefix(events[1], "transaction.updated ") || !strings.HasPrefix(events[2], "transaction.deleted ") {
		t.Errorf("Webhook 是 %q", events)
	}
}
