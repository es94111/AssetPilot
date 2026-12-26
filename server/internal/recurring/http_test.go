package recurring_test

import (
	"encoding/json/v2"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const api = "/api/recurring"

func created(t *testing.T, w *httptest.ResponseRecorder) string {
	t.Helper()
	var out struct{ ID string }
	if err := json.Unmarshal(w.Body.Bytes(), &out, json.MatchCaseInsensitiveNames(true)); err != nil || w.Code != 200 || len(out.ID) != 32 {
		t.Fatalf("%d %s", w.Code, w.Body)
	}
	return out.ID
}

func (st *station) saved(id string) string {
	st.t.Helper()
	return testdb.One[string](st.t, st.s, `SELECT concat_ws('|', user_id, type, amount, currency, fx_rate, fx_fee, COALESCE(category_id, 'null'), COALESCE(account_id, 'null'),
		frequency, start_date, note, is_active, COALESCE(last_generated, 'null'), needs_attention, exclude_from_stats) FROM recurring WHERE id = $1`, id)
}

func TestInputErrors(t *testing.T) {
	t.Parallel()
	st := start(t, testdb.New(t), "")
	st.person("u", "Asia/Taipei")
	st.person("other", "Asia/Taipei")
	st.rule("u", "r", "monthly", "2030-01-31", "")
	st.rule("other", "theirs", "monthly", "2030-01-31", "")
	bad := func(field, message string) string {
		return `{"error":"` + message + `","code":"ValidationError","field":"` + field + `"}`
	}
	frequency := bad("frequency", "週期無效（需為 daily / weekly / monthly / yearly）")
	category, account := bad("categoryId", "分類不存在或無權限"), bad("accountId", "帳戶不存在或無權限")
	date := bad("startDate", "起始日期格式無效")
	amount, rate := bad("amount", "金額必須為有限且大於 0 的數值"), bad("amount", "匯率必須為有限且大於 0 的數值")
	small := bad("amount", "金額必須為正整數（本幣）")
	// 兩支 API 共用的檢查，前面的錯誤優先。
	for _, c := range [][2]string{
		{`{"note":""}`, frequency},
		{`{"frequency":["daily"]}`, frequency},
		{`{"frequency":"Daily","categoryId":"x"}`, frequency},
		{`{"frequency":"daily","categoryId":"x","accountId":"x"}`, category},
		{`{"frequency":"daily","categoryId":"other-food"}`, category},
		{`{"frequency":"daily","categoryId":5}`, category},
		{`{"frequency":"daily","categoryId":"u-food","accountId":"other-cash"}`, account},
		{`{"frequency":"daily"}`, date},
		{`{"frequency":"daily","startDate":"2026-02-29","amount":0}`, date},
		{`{"frequency":"daily","startDate":"0050-01-01"}`, date},
		{`{"frequency":"daily","startDate":"2026-01-01"}`, amount},
		{`{"frequency":"daily","startDate":"2026-01-01","amount":"abc"}`, amount},
		{`{"frequency":"daily","startDate":"2026-01-01","amount":-1}`, amount},
		{`{"frequency":"daily","startDate":"2026-01-01","amount":"1e999"}`, amount},
		{`{"frequency":"daily","startDate":"2026-01-01","amount":0.4}`, small},
		{`{"frequency":"daily","startDate":"2026-01-01","amount":1,"currency":"JPY","fxRate":"0.2"}`, small},
		{`{"frequency":"daily","startDate":"2026-01-01","amount":1,"currency":"USD","fxRate":0}`, rate},
		{`{"frequency":"daily","startDate":"2026-01-01","amount":1,"currency":"USD","fxRate":"-1"}`, rate},
		{`{"frequency":"daily","startDate":"2026-01-01","amount":1,"currency":"USD","fxRate":"abc"}`, bad("amount", "[DecimalError] Invalid argument: abc")},
	} {
		st.want("u", "POST", api, `{"type":"expense",`+strings.TrimPrefix(c[0], "{"), 400, c[1])
		st.want("u", "PUT", api+"/r", c[0], 400, c[1])
	}
	kind := bad("type", "類型無效（需為 income 或 expense）")
	st.want("u", "POST", api, `{"frequency":"x"}`, 400, kind)
	st.want("u", "POST", api, `不是 JSON`, 400, kind)
	st.want("u", "POST", api, `{"type":"transfer_out"}`, 400, kind)
	immutable := bad("type", "類型欄位建立後不可變更，需變更請刪除後重建")
	missing := `{"error":"配方不存在或無權限","code":"NotFound"}`
	st.want("u", "PUT", api+"/r", `{"type":"income"}`, 400, immutable)
	st.want("u", "PUT", api+"/r", `{"type":""}`, 400, immutable)
	st.want("u", "PUT", api+"/r", `{"type":null}`, 400, frequency)
	st.want("u", "PUT", api+"/missing", `{"categoryId":"__deleted_category__","accountId":"__deleted_account__"}`, 400, bad("categoryId", "請先選擇有效分類"))
	st.want("u", "PUT", api+"/missing", `{"accountId":"__deleted_account__"}`, 400, bad("accountId", "請先選擇有效帳戶"))
	st.want("u", "PUT", api+"/missing", `{"type":"x"}`, 404, missing)
	st.want("u", "PUT", api+"/theirs", `{"frequency":"daily"}`, 404, missing)
	st.want("u", "PATCH", api+"/theirs/toggle", "", 404, `{"error":"不存在"}`)
	st.want("u", "DELETE", api+"/theirs", "", 200, `{"ok":true}`)
	st.want("u", "DELETE", api+"/missing", "", 200, `{"ok":true}`)
	for _, op := range [][2]string{{"GET", api}, {"POST", api}, {"PUT", api + "/r"}, {"DELETE", api + "/r"}, {"PATCH", api + "/r/toggle"}, {"POST", api + "/process"}} {
		st.want("", op[0], op[1], "", 401, `{"error":"請先登入"}`)
	}
	if got := st.column("SELECT id || amount || is_active || updated_at FROM recurring ORDER BY id"); !slices.Equal(got, []string{"r7010", "theirs7010"}) {
		t.Errorf("失敗的請求改到資料：%v", got)
	}
}

func TestCreateUpdateList(t *testing.T) {
	t.Parallel()
	st := start(t, testdb.New(t), "")
	st.person("u", "Asia/Taipei")
	for _, c := range [][2]string{
		{`{"type":"income","amount":"280.5","frequency":"weekly","startDate":"2030/1/2"}`, "u|income|281|TWD|1|0|null|null|weekly|2030-01-02||1|null|0|0"},
		{`{"type":"expense","amount":10,"currency":" usd","fxRate":32.123456789,"accountId":"u-card","categoryId":"u-food","frequency":"daily","startDate":20300102,"note":"訂閱","includeInStats":false}`,
			"u|expense|321.2345679|USD|32.12345679|5|u-food|u-card|daily|2030-01-02|訂閱|1|null|0|1"},
		{`{"type":"expense","amount":10,"currency":"USD","fxRate":"","fxFee":0,"accountId":"u-card","frequency":"yearly","startDate":"2030-01-02","excludeFromStats":false,"includeInStats":false}`,
			"u|expense|315|USD|31.5|0|null|u-card|yearly|2030-01-02||1|null|0|0"},
		{`{"type":"expense","amount":10,"currency":"??","fxRate":9,"fxFee":"2.5","frequency":"monthly","startDate":"2030-01-02","note":7}`,
			"u|expense|10|TWD|1|3|null|null|monthly|2030-01-02|7|1|null|0|0"},
	} {
		w := st.send("u", "POST", api, c[0])
		if got := st.saved(created(t, w)); got != c[1] {
			t.Errorf("%s\n得到 %s\n應為 %s", c[0], got, c[1])
		}
	}
	st.exec("DELETE FROM recurring")
	st.rule("u", "r", "monthly", "2026-01-31", "last_generated = '2026-01-31', exclude_from_stats = 1, needs_attention = 1, is_active = 0, updated_at = 5, fx_rate = NULL, currency = NULL, note = NULL")
	st.rule("u", "new", "daily", "2030-01-01", "category_id = 'gone', account_id = '', currency = 'USD', fx_rate = '32.5', fx_fee = 3, amount = 10.5, note = '備註', updated_at = NULL")
	st.want("u", "GET", api, "", 200, `[{"id":"new","type":"expense","amount":11,"originalAmount":0.32,"categoryId":"gone","accountId":null,"frequency":"daily","startDate":"2030-01-01","note":"備註","isActive":true,"lastGenerated":null,"currency":"USD","fxRate":"32.5","fxFee":3,"excludeFromStats":false,"includeInStats":true,"needsAttention":true,"nextDate":"2030-01-01","updatedAt":null},`+ // 分類已經刪除
		`{"id":"r","type":"expense","amount":70,"originalAmount":70,"categoryId":null,"accountId":null,"frequency":"monthly","startDate":"2026-01-31","note":"","isActive":false,"lastGenerated":"2026-01-31","currency":"TWD","fxRate":"1","fxFee":0,"excludeFromStats":true,"includeInStats":false,"needsAttention":true,"nextDate":"2026-02-28","updatedAt":5}]`)
	// 改了起始日或週期仍保留實際入帳到 1/31，下一期才依新的日子推算。沒送統計欄位時沿用原值，停用狀態不變。
	st.want("u", "PUT", api+"/r", `{"type":"expense","frequency":"weekly","startDate":"20260131","amount":80}`, 200, `{"ok":true}`)
	if got := st.saved("r"); got != "u|expense|80|TWD|1|0|null|null|weekly|2026-01-31||0|2026-01-31|0|1" {
		t.Error(got)
	}
	st.want("u", "PUT", api+"/r", `{"frequency":"weekly","startDate":"2026-02-01","amount":80,"includeInStats":true}`, 200, `{"ok":true}`)
	if got := st.saved("r"); got != "u|expense|80|TWD|1|0|null|null|weekly|2026-02-01||0|2026-01-31|0|0" {
		t.Error(got)
	}
	if got := testdb.One[int64](t, st.s, "SELECT updated_at FROM recurring WHERE id = 'r'"); got != st.now().UnixMilli()+1 { // 同一毫秒的第二次修改
		t.Errorf("updated_at 是 %d", got)
	}
	st.want("u", "DELETE", api+"/r", "", 200, `{"ok":true}`)
	st.want("u", "DELETE", api+"/new", "", 200, `{"ok":true}`)
	st.want("u", "GET", api, "", 200, `[]`)
}

// 共用帳本的資料屬於 data，時區用帳本的，檢視者不能寫入，寫入都有稽核。
func TestSharedLedger(t *testing.T) {
	t.Parallel()
	st := start(t, testdb.New(t), "")
	st.family("L", "data", pacific)
	const at = "?ledgerId=L"
	body := `{"type":"expense","amount":5,"frequency":"daily","startDate":"2026-12-22","accountId":"data-cash"}`
	st.want("editor", "POST", api+at, strings.Replace(body, "data-cash", "editor-cash", 1), 400, `{"error":"帳戶不存在或無權限","code":"ValidationError","field":"accountId"}`)
	id := created(t, st.send("editor", "POST", api+at, body))
	if !strings.HasPrefix(st.saved(id), "data|") {
		t.Error(st.saved(id))
	}
	for _, op := range [][2]string{{"POST", api}, {"PUT", api + "/" + id}, {"DELETE", api + "/" + id}, {"PATCH", api + "/" + id + "/toggle"}, {"POST", api + "/process"}} {
		st.want("viewer", op[0], op[1]+at, body, 403, `{"error":"此帳本為唯讀，無法修改資料"}`)
	}
	st.want("editor", "PATCH", api+"/"+id+"/toggle", "", 404, `{"error":"不存在"}`) // 個人帳本看不到
	// 台北已是 12 月 23 日，帳本所在的洛杉磯還是 22 日。
	st.want("editor", "POST", api+"/process"+at, "", 200, `{"generated":1}`)
	st.wantDates(id, "2026-12-22")
	st.want("owner", "PATCH", api+"/"+id+"/toggle"+at, "", 200, `{"isActive":false}`)
	st.want("owner", "DELETE", api+"/"+id+at, "", 200, `{"ok":true}`)
	want := []string{
		"editor POST /api/recurring failed", "editor POST /api/recurring success", "editor POST /api/recurring/process success",
		"owner DELETE /api/recurring/" + id + " success", "owner PATCH /api/recurring/" + id + "/toggle success",
	}
	got := st.column("SELECT concat_ws(' ', actor_user_id, action, result) FROM ledger_audit_log WHERE ledger_id = 'L' AND actor_user_id <> 'viewer' ORDER BY 1")
	slices.Sort(want)
	slices.Sort(got)
	if !slices.Equal(got, want) {
		t.Errorf("稽核是 %q", got)
	}
}

// 登入讀取資料時順便補記。是否由 Go 執行看 ASSETPILOT_GO_JOBS，立即處理不受影響。
func TestAutomaticCatchUp(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	node, st := start(t, s, "stock-recurring"), start(t, s, "recurring")
	st.family("L", "data", pacific)
	st.rule("editor", "mine", "daily", "2026-12-23", "")
	st.rule("data", "ours", "daily", "2026-12-22", "")
	total := func(want int) {
		t.Helper()
		if n := testdb.One[int](t, s, "SELECT count(*) FROM transactions"); n != want {
			t.Errorf("有 %d 筆交易，應為 %d 筆", n, want)
		}
	}
	list := func(from *station, user, query, contains string) {
		t.Helper()
		if w := from.send(user, "GET", api+query, ""); w.Code != 200 || !strings.Contains(w.Body.String(), contains) {
			t.Errorf("%s%s：%d %s，應包含 %s", user, query, w.Code, w.Body, contains)
		}
	}
	list(node, "editor", "", `"lastGenerated":null`)
	list(node, "editor", "?ledgerId=L", `"lastGenerated":null`)
	total(0) // 仍由 Node 負責
	list(st, "viewer", "?ledgerId=L", `"lastGenerated":null`)
	total(0) // 檢視者不觸發
	list(st, "editor", "", `"lastGenerated":"2026-12-23"`)
	total(1)
	list(st, "editor", "?ledgerId=L", `"lastGenerated":"2026-12-22"`) // 用帳本的時區
	total(2)
	list(st, "owner", "?ledgerId=L", `"lastGenerated":"2026-12-22"`)
	total(2)
	st.set("2026-12-23T08:00:00Z") // 洛杉磯換日，台北沒有
	list(st, "editor", "?ledgerId=L", `"lastGenerated":"2026-12-23"`)
	list(st, "editor", "", `"lastGenerated":"2026-12-23"`)
	total(3)
	want := []string{`editor recurring.generated transactions success {"generated":1}`, `editor recurring.generated transactions success {"generated":1}`}
	if got := st.column("SELECT concat_ws(' ', actor_user_id, action, resource_type, result, metadata) FROM ledger_audit_log ORDER BY 1"); !slices.Equal(got, want) {
		t.Errorf("稽核是 %q", got)
	}
	if st.log() != "" {
		t.Error(st.log())
	}
}

// 自動補記開著時，按「現在補記」要說實際補了幾筆，不能先自動補好再回 0。
func TestProcessCountsWhatItPosted(t *testing.T) {
	t.Parallel()
	st := start(t, testdb.New(t), "recurring,stock-recurring")
	st.family("L", "data", "Asia/Taipei")
	st.rule("editor", "mine", "daily", "2026-12-21", "")
	st.rule("data", "ours", "daily", "2026-12-22", "")
	for _, c := range []struct{ query, first string }{{"", "3"}, {"?ledgerId=L", "2"}} {
		st.want("editor", "POST", api+"/process"+c.query, "", 200, `{"generated":`+c.first+`}`)
		st.want("editor", "POST", api+"/process"+c.query, "", 200, `{"generated":0}`)
	}
	st.want("viewer", "POST", api+"/process?ledgerId=L", "", 403, `{"error":"此帳本為唯讀，無法修改資料"}`)
	// 之後的請求照樣會自動補記，而且不會重複。
	st.send("editor", "GET", api, "")
	st.send("editor", "GET", api+"?ledgerId=L", "")
	st.wantDates("mine", "2026-12-21", "2026-12-22", "2026-12-23")
	st.wantDates("ours", "2026-12-22", "2026-12-23")
	st.set("2026-12-24T04:00:00Z")
	st.send("editor", "GET", api, "")
	st.wantDates("mine", "2026-12-21", "2026-12-22", "2026-12-23", "2026-12-24")
}

func TestProcessFailure(t *testing.T) {
	t.Parallel()
	st := start(t, testdb.New(t), "")
	st.person("u", "Asia/Taipei")
	st.exec("ALTER TABLE recurring RENAME COLUMN needs_attention TO broken")
	st.want("u", "POST", api+"/process", "", 500, `{"error":"產生流程失敗"}`)
}
