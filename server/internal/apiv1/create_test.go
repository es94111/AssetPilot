package apiv1

import (
	"fmt"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 對應 apiTokenWebhook.test.ts「/api/v1 POST 拒絕其他使用者的分類／帳戶 id」與
// apiV1Resources.test.ts「以共用 body 解析建立交易仍為 201」。
func TestCreateTransaction(t *testing.T) {
	e := setup(t)
	e.basics("u", "")
	e.basics("other", "their-")
	e.basics("home", "home-")
	e.subscribe("u")
	e.exec("INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at) VALUES ('u', 'JPY', 0.2, 1)")

	create := func(body, want string) string {
		t.Helper()
		w := e.do("u", "POST", "/transactions", body)
		id := testapi.Read[obj](t, w, 201)["transaction"].(obj)["id"].(string)
		if want = fmt.Sprintf(`{"transaction":{"id":%q,%s}}`, id, want); canonical(t, w.Body.String()) != canonical(t, want) {
			t.Errorf("%s\n得到 %s\n應為 %s", body, w.Body, want)
		}
		return id
	}
	id := create(`{"type":"expense","amount":1,"originalAmount":"12.34","currency":"usd","fxRate":"32.125","categoryId":"lunch","accountId":"card","date":" 2026-11-20 ","note":"海外","excludeFromStats":"yes"}`,
		`"type":"expense","amount":396,"currency":"USD","date":"2026-11-20","categoryId":"lunch","accountId":"card","note":"海外","excludeFromStats":true`)
	if e.count("transactions WHERE is_fx_fee = 1 AND linked_id = $1 AND amount = 6 AND category_id = 'lunch' AND exclude_from_stats = 1", id) != 1 {
		t.Error("沒有自動計算國外刷卡手續費")
	}
	events := e.events()
	if want := fmt.Sprintf(`{"id":%q,"type":"expense","amount":396,"currency":"USD","date":"2026-11-20","accountId":"card","categoryId":"lunch","note":"海外"}`, id); len(events) != 1 ||
		canonical(t, strings.TrimPrefix(events[0], "transaction.created ")) != canonical(t, want) {
		t.Errorf("Webhook 是 %q", events)
	}
	// 個人帳本省略日期時用帳本的時區，不是使用者的時區。共用帳本用共用帳本的時區。
	e.exec("UPDATE users SET timezone = 'Pacific/Kiritimati' WHERE id = 'u'")
	create(`{"type":["income"],"amount":7,"date":"  ","categoryId":"","note":0}`, `"type":"income","amount":7,"currency":"TWD","date":"2026-12-23","categoryId":null,"accountId":null,"note":"","excludeFromStats":false`)
	create(`{"type":"income","amount":100,"currency":"JPY","date":null}`, `"type":"income","amount":20,"currency":"JPY","date":"2026-12-23","categoryId":null,"accountId":null,"note":"","excludeFromStats":false`)
	shared := e.read(201, "u", "POST", "/transactions", `{"type":"expense","amount":5,"ledgerId":"shared","categoryId":"home-lunch"}`)["transaction"].(obj)
	if e.count("transactions WHERE id = $1 AND user_id = 'home'", shared["id"]) != 1 {
		t.Error("交易沒有記在共用帳本")
	}
	// 新增時不檢查分類是收入還是支出，和 Node 相同。
	e.read(201, "u", "POST", "/transactions", `{"type":"expense","amount":5,"categoryId":"salary"}`)
	// is_active 是 NULL 的信用卡在公開 API 視為停用，但仍可記收入。
	e.read(201, "u", "POST", "/transactions", `{"type":"income","amount":5,"accountId":"unset"}`)

	before, queued := e.count("transactions"), len(e.events())
	places := `"type":"expense","amount":5,`
	noCategory, noAccount := badField("categoryId", "分類不存在或無權限"), badField("accountId", "帳戶不存在或無權限")
	rate := failure("ValidationError", "匯率必須為有限且大於 0 的數值")
	kind := failure("ValidationError", "type 必須為 income 或 expense")
	amount := badField("amount", "金額必須大於 0")
	for _, c := range []struct {
		body   string
		status int
		want   string
	}{
		{"", 400, kind}, {`{"type":"transfer_out","ledgerId":"absent"}`, 400, kind},
		{`{"type":"expense","ledgerId":"absent"}`, 404, failure("NotFound", "找不到帳本或沒有存取權")},
		{`{"type":"expense","date":"2026/11/20","amount":0}`, 400, badField("date", "日期格式無效")},
		{`{"type":"expense","categoryId":"absent"}`, 400, amount}, {`{"type":"expense","amount":5,"originalAmount":0}`, 400, amount}, {`{"type":"expense","amount":"1e999"}`, 400, amount},
		{`{"type":"expense","amount":5,"currency":"USD","fxRate":0,"categoryId":"absent"}`, 400, rate}, {`{"type":"expense","amount":5,"currency":"USD","fxRate":-1}`, 400, rate},
		{`{` + places + `"categoryId":"their-lunch","accountId":"absent"}`, 400, noCategory},
		{`{` + places + `"categoryId":"food"}`, 400, badField("categoryId", "交易必須指派至子分類，不能直接掛在父分類底下")},
		{`{` + places + `"accountId":"their-bank"}`, 400, noAccount}, {`{` + places + `"accountId":"home-bank"}`, 400, noAccount},
		{`{` + places + `"accountId":"off"}`, 409, failure("CreditCardDisabled", "此信用卡已停用，無法新增刷卡消費")},
		{`{` + places + `"accountId":"unset"}`, 409, failure("CreditCardDisabled", "此信用卡已停用，無法新增刷卡消費")},
		{`{` + places + `"note":"a\u0000b"}`, 400, failure("WriteFailed", "資料含有無法儲存的內容")},
	} {
		e.want("u", "POST", "/transactions", c.body, c.status, c.want)
	}
	if e.count("transactions") != before || len(e.events()) != queued {
		t.Error("被拒絕的請求寫入了交易或 Webhook")
	}
}

// 對應「PATCH 支出分類保留交易內容」與「PATCH 分類支援收入交易」。
func TestSetCategory(t *testing.T) {
	e := setup(t)
	e.basics("u", "")
	e.basics("other", "their-")
	e.subscribe("u")
	id := e.read(201, "u", "POST", "/transactions", `{"type":"expense","amount":5,"currency":"USD","fxRate":32,"fxFee":3,"date":"2026-11-20","note":"餐廳"}`)["transaction"].(obj)["id"].(string)
	fee := testdb.One[string](t, e.s, "SELECT linked_id FROM transactions WHERE id = $1", id)
	path := "/transactions/" + id + "/category"
	edit := func(next, expected string) string {
		return fmt.Sprintf(`{"categoryId":%q,"expectedCategoryId":%s}`, next, expected)
	}
	needs, original := badField("categoryId", "請提供子分類"), badField("expectedCategoryId", "請提供原分類 ID，無分類時傳入 null")
	for body, want := range map[string]string{
		"": needs, `{"categoryId":5}`: needs, `{"categoryId":" "}`: needs,
		`{"categoryId":"lunch"}`: original, edit("lunch", `" "`): original, edit("lunch", "0"): original,
	} {
		e.want("u", "PATCH", path+"?ledgerId=absent", body, 400, want)
	}
	missing := failure("NotFound", "找不到可更新的交易")
	e.want("other", "PATCH", path, edit("their-lunch", "null"), 404, missing)
	e.want("u", "PATCH", "/transactions/"+fee+"/category", edit("lunch", "null"), 404, missing)
	wrong := badField("categoryId", "分類必須是此帳本中與交易類型相同的子分類")
	for _, category := range []string{"food", "salary", "their-lunch", "absent"} {
		e.want("u", "PATCH", path, edit(category, `"stale"`), 400, wrong) // 分類先檢查，再核對原分類
	}
	conflict := failure("CategoryConflict", "交易分類已變更，請先核對目前的分類")
	e.want("u", "PATCH", path, edit("lunch", `"dinner"`), 409, conflict)

	before := e.read(200, "u", "GET", "/transactions/"+id, "")["transaction"].(obj)
	changed := e.read(200, "u", "PATCH", path, edit(" lunch ", "null"))["transaction"].(obj)
	if changed["id"] != id || changed["categoryId"] != "lunch" || len(changed) != 3 || changed["updatedAt"].(float64) <= before["updatedAt"].(float64) {
		t.Errorf("得到 %v", changed)
	}
	before["categoryId"], before["updatedAt"] = "lunch", changed["updatedAt"]
	if after := e.read(200, "u", "GET", "/transactions/"+id, "")["transaction"]; fmt.Sprint(after) != fmt.Sprint(before) {
		t.Errorf("改分類時動到其他欄位：%v", after)
	}
	if e.count("transactions WHERE id = $1 AND category_id = 'lunch' AND amount = 3", fee) != 1 {
		t.Error("手續費沒有跟著改分類")
	}
	events := e.events()
	want := fmt.Sprintf(`{"id":%q,"type":"expense","amount":160,"currency":"USD","date":"2026-11-20","accountId":null,"categoryId":"lunch","note":"餐廳"}`, id)
	if len(events) != 2 || canonical(t, strings.TrimPrefix(events[1], "transaction.updated ")) != canonical(t, want) {
		t.Errorf("Webhook 是 %q", events)
	}
	// 重送同一個請求得到相同的結果，不再送出 Webhook。
	e.want("u", "PATCH", path, edit("lunch", "null"), 200, fmt.Sprintf(`{"transaction":{"id":%q,"categoryId":"lunch","updatedAt":%.0f}}`, id, changed["updatedAt"]))
	e.want("u", "PATCH", path, edit("dinner", "null"), 409, conflict)
	if len(e.events()) != 2 {
		t.Error("沒有變更時也送出 Webhook")
	}
	e.spend("pay", "u", "income", 9, "2026-11-20", 9e12, "", "", nil) // 更新時間在未來時也要遞增
	e.want("u", "PATCH", "/transactions/pay/category", edit("salary", "null"), 200, `{"transaction":{"id":"pay","categoryId":"salary","updatedAt":9000000000001}}`)
}

// 事件和交易一起提交，寫不進去時兩個都不留下。
func TestWebhookFailureRollsBack(t *testing.T) {
	e := setup(t)
	e.subscribe("u")
	e.exec("ALTER TABLE webhook_deliveries ADD CONSTRAINT test_only CHECK (event_type = '')")
	r := e.request("u", "POST", "/transactions", `{"type":"expense","amount":5}`)
	w := httptest.NewRecorder()
	if e.ServeHTTP(w, r); e.count("transactions") != 0 || w.Code == 201 {
		t.Errorf("得到 %d，留下 %d 筆交易", w.Code, e.count("transactions"))
	}
}

// 提交之後才開始投遞，所以投遞的工作讀得到剛寫入的事件。密鑰是假的，會直接標成失敗而不連線。
func TestWebhookDeliveredAfterCommit(t *testing.T) {
	e := setup(t)
	e.subscribe("u")
	e.basics("u", "")
	e.d.Env = config.FromMap(map[string]string{"NODE_ENV": "test", "ASSETPILOT_GO_JOBS": config.JobWebhook})
	e.d.Tasks, e.d.Keys = tasks.New(e.d.Log), keyring.Static{}
	id := e.read(201, "u", "POST", "/transactions", `{"type":"expense","amount":5}`)["transaction"].(obj)["id"].(string)
	e.d.Tasks.Wait()
	e.read(200, "u", "PATCH", "/transactions/"+id+"/category", `{"categoryId":"lunch","expectedCategoryId":null}`)
	e.d.Tasks.Wait()
	e.read(200, "u", "PATCH", "/transactions/"+id, `{"type":"expense","amount":6,"date":"2026-12-01"}`)
	e.d.Tasks.Wait()
	e.read(200, "u", "DELETE", "/transactions/"+id, "")
	e.d.Tasks.Wait()
	if n := e.count("webhook_deliveries WHERE status <> 'pending'"); n != 4 {
		t.Errorf("4 個事件只處理了 %d 個", n)
	}
}

func TestCategorySuggestions(t *testing.T) {
	e := setup(t)
	e.basics("home", "")
	for i, date := range []string{"2026-09-20", "2026-10-15", "2026-11-20"} {
		e.spend(fmt.Sprint(i), "home", "expense", 80, date, 1, "lunch", nil, "商家")
	}
	path := "/transactions/category-suggestions"
	item := `{"key":"1","merchant":"商家","date":"2026-12-01"}`
	bad := badField("items", "請提供 1 至 100 筆交易，填寫不重複的 key、商家與有效的消費日期")
	many := strings.TrimSuffix(strings.Repeat(item+",", 101), ",")
	for _, items := range []string{
		"", `"items":null`, `"items":{}`, `"items":[]`, `"items":[` + item + `,` + item + `]`, `"items":[null]`, `"items":[[]]`, `"items":[` + many + `]`,
		`"items":[{"key":" ","merchant":"a","date":"2026-12-01"}]`, `"items":[{"key":"1","date":"2026-12-01"}]`, `"items":[{"key":"1","merchant":"a","date":"2026-02-30"}]`,
		`"items":[{"key":"` + strings.Repeat("k", 65) + `","merchant":"a","date":"2026-12-01"}]`, `"items":[{"key":"1","merchant":"` + strings.Repeat("m", 201) + `","date":"2026-12-01"}]`,
	} {
		e.want("u", "POST", path+"?ledgerId=absent", "{"+items+"}", 400, bad)
	}
	body := `{"ledgerId":"shared","items":[` + item + `]}`
	e.want("viewer", "POST", path, body, 200, `{"enabled":true,"items":[{"key":"1","autoCategoryId":"lunch","suggestions":[{"categoryId":"lunch","categoryName":"lunch","parentName":"food","matchedCount":3}]}]}`)
	empty := `"items":[{"key":"1","autoCategoryId":null,"suggestions":[]}]}`
	e.want("u", "POST", path, `{"items":[`+item+`]}`, 200, `{"enabled":true,`+empty)
	// 開關看權杖所屬的使用者，不是帳本的擁有者。
	e.exec("INSERT INTO user_settings (user_id, ai_assist_enabled, updated_at) VALUES ('viewer', 0, 1)")
	e.want("viewer", "POST", path, body, 200, `{"enabled":false,`+empty)
}

// 正式站的交易帳戶不可以是 NULL。沒有指定帳戶也要能新增、讀取、改分類與刪除，回應和全新的結構相同。
func TestCreateWithoutAccountInLegacyDatabase(t *testing.T) {
	e := prepare(t, testdb.NewLegacy(t, 5))
	e.basics("u", "")
	for _, body := range []string{`{"type":"expense","amount":5,"date":"2026-11-20"}`, `{"type":"income","amount":5,"date":"2026-11-20","accountId":null}`, `{"type":"expense","amount":5,"date":"2026-11-20","accountId":""}`} {
		made := e.read(201, "u", "POST", "/transactions", body)["transaction"].(obj)
		at := "/transactions/" + made["id"].(string)
		read := e.read(200, "u", "GET", at, "")["transaction"].(obj)
		if made["accountId"] != nil || read["accountId"] != nil || read["amount"] != 5.0 {
			t.Errorf("%s 得到 %v，讀回 %v", body, made, read)
		}
		if e.count("transactions WHERE id = $1 AND account_id = ''", made["id"]) != 1 {
			t.Errorf("%s 沒有存成空字串", body)
		}
		patch := fmt.Sprintf(`{"categoryId":%q,"expectedCategoryId":null,"expectedUpdatedAt":%.0f}`, map[any]string{"expense": "lunch", "income": "salary"}[made["type"]], read["updatedAt"])
		e.read(200, "u", "PATCH", at+"/category", patch)
	}
	if n := len(e.read(200, "u", "GET", "/transactions", "")["transactions"].([]any)); n != 3 {
		t.Errorf("清單有 %d 筆，應為 3 筆", n)
	}
}
