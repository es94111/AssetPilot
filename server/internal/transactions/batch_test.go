package transactions_test

import (
	"fmt"
	"net/http"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/transactions"
)

// batch 在一般的交易 API 之外，再登記批次與還原。
func (e env) batch() env {
	e.t.Helper()
	e.API = testapi.New(e.t, e.s, transactions.Register, transactions.RegisterBatch, func(_ *httpapi.Router, d *core.Deps) {
		d.Audit = audit.New(audit.Options{Store: d.Store, Env: d.Env, Now: d.Now, Log: d.Log})
	})
	return e
}

// seed 直接寫入一筆交易，extra 是額外的欄位。
func (e env) seed(id, extra string) {
	e.t.Helper()
	testdb.Exec(e.t, e.s, `INSERT INTO transactions (id, user_id, type, amount, date, note, linked_id, category_id, account_id, created_at, updated_at)
		VALUES ($1, 'u', 'expense', 10, '2026-01-01', '備註', '', 'lunch', 'bank', 1, 5)`, id)
	if extra != "" {
		testdb.Exec(e.t, e.s, "UPDATE transactions SET "+extra+" WHERE id = $1", id)
	}
}

func many(n int) string { return `["` + strings.Repeat(`x","`, n-1) + `x"]` }

func TestBatchDelete(t *testing.T) {
	e := setup(t).batch()
	e.seed("a", "linked_id = 'fee'")
	e.seed("fee", "is_fx_fee = 1, linked_id = 'a'")
	e.seed("b", "")
	e.seed("keep", "")
	e.seed("theirs-tx", "user_id = 'other'")
	const url = path + "/batch-delete"
	for body, want := range map[string]string{
		"": `400 {"error":"未選擇任何交易"}`, "null": `400 {"error":"未選擇任何交易"}`, `{"ids":[]}`: `400 {"error":"未選擇任何交易"}`, `{"ids":"a"}`: `400 {"error":"未選擇任何交易"}`,
		`{"ids":` + many(501) + `}`:                              `400 {"error":"單次最多 500 筆","code":"BatchTooLarge"}`,
		`{"ids":["a","none"]}`:                                   `404 {"error":"NotFound","missingId":"none"}`,
		`{"ids":["a",null]}`:                                     `404 {"error":"NotFound","missingId":null}`,
		`{"ids":["a","theirs-tx"]}`:                              `404 {"error":"NotFound","missingId":"theirs-tx"}`,
		`{"ids":["a","b","none"],"expected_updated_at":{"b":4}}`: `409 {"error":"OptimisticLockConflict","conflictId":"b","serverUpdatedAt":5,"message":"此筆已被其他裝置修改，請重新整理後再操作"}`,
		`{"ids":["a"],"expected_updated_at":{"a":"x"}}`:          `409 {"error":"OptimisticLockConflict","conflictId":"a","serverUpdatedAt":5,"message":"此筆已被其他裝置修改，請重新整理後再操作"}`,
	} {
		w := e.Do("u", "POST", url, body)
		if got := fmt.Sprint(w.Code, " ", strings.TrimSpace(w.Body.String())); got != want {
			t.Errorf("%.80s\n得到 %s\n應為 %s", body, got, want)
		}
	}
	if n := e.count("true"); n != 5 {
		t.Fatalf("被拒絕的請求仍刪除了資料，剩 %d 筆", n)
	}
	e.Want("u", "POST", url, `{"ids":["b","a","a"],"expected_updated_at":{"a":"5","b":null}}`, 200, `{"affectedIds":["b","a","fee"],"affectedCount":3,"deleted":3}`)
	if n := e.count("id IN ('keep', 'theirs-tx')"); n != 2 || e.count("true") != 2 {
		t.Errorf("刪到別的交易，剩 %d 筆", e.count("true"))
	}
}

func TestBatchUpdate(t *testing.T) {
	e := setup(t).batch()
	e.seed("a", "")
	e.seed("b", "")
	const url = path + "/batch-update"
	for body, want := range map[string]string{
		`{"patch":{"date":"2026-02-02"}}`:                  `400 {"error":"未選擇任何交易"}`,
		`{"ids":` + many(501) + `}`:                        `400 {"error":"單次最多 500 筆","code":"BatchTooLarge"}`,
		`{"ids":["a"]}`:                                    `400 {"error":"未指定更新欄位"}`,
		`{"ids":["a"],"patch":5}`:                          `400 {"error":"未指定更新欄位"}`,
		`{"ids":["a"],"patch":{},"fields":{"date":"x"}}`:   `400 {"error":"未指定更新欄位"}`,
		`{"ids":["a"],"patch":{"amount":1}}`:               `400 {"error":"無有效更新欄位"}`,
		`{"ids":["a"],"patch":"abc"}`:                      `400 {"error":"無有效更新欄位"}`,
		`{"ids":["none"],"patch":{"amount":1}}`:            `404 {"error":"NotFound","missingId":"none"}`,
		`{"ids":["none"],"patch":{"date":"bad"}}`:          `400 {"error":"日期格式無效"}`,
		`{"ids":["a"],"patch":{"date":null}}`:              `400 {"error":"日期格式無效"}`,
		`{"ids":["a"],"patch":{"categoryId":"their-cat"}}`: `422 {"error":"CategoryForeign","message":"分類不存在或無權限"}`,
		`{"ids":["a"],"patch":{"accountId":"theirs"}}`:     `422 {"error":"AccountForeign","message":"帳戶不存在或無權限"}`,
		`{"ids":["b","a"],"patch":{"date":"2026-02-02"},"expected_updated_at":{"b":5,"a":6}}`: `409 {"error":"OptimisticLockConflict","conflictId":"a","serverUpdatedAt":5,"message":"此筆已被其他裝置修改，請重新整理後再操作"}`,
	} {
		w := e.Do("u", "POST", url, body)
		if got := fmt.Sprint(w.Code, " ", strings.TrimSpace(w.Body.String())); got != want {
			t.Errorf("%.80s\n得到 %s\n應為 %s", body, got, want)
		}
	}
	for _, id := range []string{"a", "b"} {
		e.wantRow(id, map[string]any{"date": "2026-01-01", "category_id": "lunch", "account_id": "bank", "updated_at": 5})
	}

	got := testapi.Read[struct {
		AffectedIDs            []string `json:"affectedIds"`
		AffectedCount, Updated int
		UpdatedAt              int64 `json:"updatedAt"`
	}](t, e.Do("u", "POST", url, `{"ids":["a","b"],"fields":{"date":"2026/2/3","categoryId":"dinner"},"expected_updated_at":{"a":5}}`), 200)
	if fmt.Sprint(got.AffectedIDs, got.AffectedCount, got.Updated) != "[a b] 2 2" {
		t.Errorf("得到 %+v", got)
	}
	for _, id := range []string{"a", "b"} {
		e.wantRow(id, map[string]any{"date": "2026-02-03", "category_id": "dinner", "account_id": "bank", "note": "備註", "updated_at": int(got.UpdatedAt)})
	}
	e.Do("u", "POST", url, `{"ids":["a"],"patch":{"categoryId":null,"accountId":""}}`)
	e.wantRow("a", map[string]any{"category_id": nil, "account_id": "", "date": "2026-02-03"})
}

// 手續費要和原交易留在同一個帳戶、分類與日期。轉帳的另一筆只有日期跟著改，並記下新的對方帳戶。
func TestBatchUpdateMovesFee(t *testing.T) {
	e := setup(t).batch()
	e.seed("a", "linked_id = 'fee'")
	e.seed("fee", "is_fx_fee = 1, linked_id = 'a', amount = 3, updated_at = 9")
	e.seed("out", "type = 'transfer_out', linked_id = 'in', category_id = ''")
	e.seed("in", "type = 'transfer_in', linked_id = 'out', category_id = '', account_id = 'cash'")
	got := testapi.Read[struct {
		AffectedIDs []string `json:"affectedIds"`
		UpdatedAt   int      `json:"updatedAt"`
	}](t, e.Do("u", "POST", path+"/batch-update",
		`{"ids":["a","out"],"patch":{"date":"2026-02-03","categoryId":"dinner","accountId":"card"}}`), 200)
	if fmt.Sprint(got.AffectedIDs) != "[a out]" {
		t.Errorf("回應只列出使用者選取的交易：%v", got.AffectedIDs)
	}
	for id, category := range map[string]string{"a": "dinner", "fee": "dinner", "out": ""} { // 轉帳沒有分類
		e.wantRow(id, map[string]any{"date": "2026-02-03", "category_id": category, "account_id": "card", "updated_at": got.UpdatedAt})
	}
	e.wantRow("fee", map[string]any{"amount": 3, "linked_id": "a"})
	e.wantRow("in", map[string]any{"date": "2026-02-03", "category_id": "", "account_id": "cash", "transfer_to_account_id": "card", "updated_at": got.UpdatedAt})

	e.Do("u", "POST", path+"/batch-update", `{"ids":["a"],"patch":{"date":"2026-03-04"}}`)
	e.wantRow("fee", map[string]any{"date": "2026-03-04", "category_id": "dinner", "account_id": "card"})

	// 轉帳的兩筆不能在同一個帳戶，幣別也要相同，整批都不改。
	for body, want := range map[string]string{
		`{"ids":["a","out"],"patch":{"accountId":"cash"}}`:  `400 {"error":"轉出與轉入帳戶不可相同"}`,
		`{"ids":["out","in"],"patch":{"accountId":"bank"}}`: `400 {"error":"轉出與轉入帳戶不可相同"}`,
		`{"ids":["a","out"],"patch":{"accountId":"usd"}}`:   `422 {"error":"轉帳的兩個帳戶幣別要相同，跨幣別請分開記一筆支出和一筆收入","code":"CrossCurrencyTransfer"}`,
	} {
		if w := e.Do("u", "POST", path+"/batch-update", body); fmt.Sprint(w.Code, " ", strings.TrimSpace(w.Body.String())) != want {
			t.Errorf("%s 得到 %d %s", body, w.Code, w.Body)
		}
	}
	for _, id := range []string{"a", "out"} {
		e.wantRow(id, map[string]any{"account_id": "card"})
	}
}

func TestBatchTags(t *testing.T) {
	e := setup(t).batch()
	e.seed("a", "")
	e.seed("b", "")
	e.seed("move", "type = 'transfer_out'")
	const url = path + "/batch-tags"
	for body, want := range map[string]string{
		`{"action":"add"}`:                                      `400 {"error":"未選擇任何交易"}`,
		`{"ids":["a"],"action":"bad"}`:                          `400 {"error":"action 須為 add 或 remove","code":"ValidationError","field":"action"}`,
		`{"ids":["a"],"action":"add"}`:                          `400 {"error":"未選擇任何標籤","code":"ValidationError"}`,
		`{"ids":["a"],"action":"add","tagIds":["stopped"]}`:     `409`,
		`{"ids":["a","none"],"action":"add","tagIds":["trip"]}`: `404 {"error":"交易不存在","code":"NotFound"}`,
	} {
		w := e.Do("u", "POST", url, body)
		if got := fmt.Sprint(w.Code, " ", strings.TrimSpace(w.Body.String())); !strings.HasPrefix(got, want) {
			t.Errorf("%s\n得到 %s\n應為 %s", body, got, want)
		}
	}
	e.Want("u", "POST", url, `{"ids":["a","b","move","a"],"action":"add","tagIds":["trip","gift"]}`, 200, `{"ok":true,"changed":4,"skippedIds":["move"]}`)
	e.Want("u", "POST", url, `{"ids":["a"],"action":"remove","tagIds":["trip"]}`, 200, `{"ok":true,"changed":1,"skippedIds":[]}`)
	if n := testdb.One[int](t, e.s, "SELECT count(*) FROM transaction_tag_links"); n != 3 {
		t.Errorf("剩下 %d 個標籤，應為 3", n)
	}
}

func TestRestoreCreated(t *testing.T) {
	e := setup(t).batch()
	e.seed("ai", "ai_created = 1")
	e.seed("out", "ai_created = 1, type = 'transfer_out', linked_id = 'in'")
	e.seed("in", "ai_created = 1, type = 'transfer_in', linked_id = 'out'")
	e.seed("mine", "")
	e.seed("theirs-tx", "user_id = 'other', ai_created = 1")
	post := func(id string, status int, want string) {
		t.Helper()
		e.Want("u", "POST", path+"/"+id+"/restore-ai-created", "", status, want)
	}
	post("mine", 409, `{"error":"此交易並非 AI／MCP 建立，無法以此方式還原","code":"NotRestorable"}`)
	post("theirs-tx", 404, `{"error":"NotFound"}`)
	post("missing", 404, `{"error":"NotFound"}`)
	post("ai", 200, `{"ok":true,"removedIds":["ai"]}`)
	post("out", 200, `{"ok":true,"removedIds":["out","in"]}`)
	if n := e.count("true"); n != 2 {
		t.Errorf("剩 %d 筆，應為 2", n)
	}
	audits := testdb.One[string](t, e.s, "SELECT string_agg(role || metadata, ' ' ORDER BY timestamp) FROM data_operation_audit_log WHERE action = 'restore_ai_created_transaction'")
	if want := `user{"transaction_id":"ai","linked_transaction_id":""} user{"transaction_id":"out","linked_transaction_id":"in"}`; audits != want {
		t.Errorf("稽核是 %s，應為 %s", audits, want)
	}
}

func TestRestoreNote(t *testing.T) {
	e := setup(t).batch()
	e.seed("ai", "note = 'AI 改過', note_ai_modified = 1, pre_ai_note = '修改前的備註'")
	e.seed("mine", "pre_ai_note = '不可外流'")
	url := func(id string) string { return path + "/" + id + "/restore-ai-note" }
	e.Want("u", "GET", url("ai"), "", 200, `{"ok":true,"restorable":true,"preAiNote":"修改前的備註","currentNote":"AI 改過","updatedAt":5}`)
	e.Want("u", "GET", url("mine"), "", 200, `{"ok":true,"restorable":false,"preAiNote":null,"currentNote":"備註","updatedAt":5}`)
	e.Want("other", "GET", url("ai"), "", 404, `{"error":"NotFound"}`)
	for body, want := range map[string]string{
		"":                        `400 {"error":"請帶 expected_updated_at","code":"MissingExpectedUpdatedAt"}`,
		`{"expectedUpdatedAt":4}`: `409 {"error":"目前備註已是最新狀態，請重新查看該筆交易後再判斷是否還原","code":"NoteChanged"}`,
	} {
		w := e.Do("u", "POST", url("ai"), body)
		if got := fmt.Sprint(w.Code, " ", strings.TrimSpace(w.Body.String())); got != want {
			t.Errorf("%s 得到 %s，應為 %s", body, got, want)
		}
	}
	e.Want("u", "POST", url("mine"), `{"expectedUpdatedAt":5}`, 409, `{"error":"此交易目前沒有可還原的備註修改紀錄","code":"NotRestorable"}`)
	e.Want("other", "POST", url("ai"), `{"expectedUpdatedAt":5}`, 404, `{"error":"NotFound"}`)
	e.wantRow("ai", map[string]any{"note": "AI 改過", "updated_at": 5})

	got := testapi.Read[struct {
		OK        bool
		Note      string
		UpdatedAt int `json:"updatedAt"`
	}](t, e.Do("u", "POST", url("ai"), `{"expectedUpdatedAt":"5"}`), 200)
	if !got.OK || got.Note != "修改前的備註" {
		t.Errorf("得到 %+v", got)
	}
	e.wantRow("ai", map[string]any{"note": "修改前的備註", "note_ai_modified": 0, "pre_ai_note": "", "updated_at": got.UpdatedAt})
	if n := testdb.One[int](t, e.s, "SELECT count(*) FROM data_operation_audit_log WHERE action = 'restore_ai_modified_note'"); n != 1 {
		t.Errorf("稽核有 %d 筆，應為 1", n)
	}
}

// 唯讀成員不能使用任何批次或還原，路由都要經過帳本寫入檢查。
func TestBatchNeedsWriteAccess(t *testing.T) {
	e := setup(t).batch()
	testdb.User(t, e.s, "shared-data")
	testdb.Exec(t, e.s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at)
		VALUES ('shared', '家庭', 'other', 'shared-data', 'Asia/Taipei', 1, 1)`)
	testdb.Exec(t, e.s, "INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ('shared', 'other', 'owner'), ('shared', 'u', 'viewer')")
	e.seed("x", "user_id = 'shared-data', ai_created = 1, note_ai_modified = 1")
	for _, url := range []string{"/batch-delete", "/batch-update", "/batch-tags", "/x/restore-ai-created", "/x/restore-ai-note"} {
		if w := e.Do("u", "POST", path+url, `{"ids":["x"]}`, "X-Ledger-Id", "shared"); w.Code != 403 {
			t.Errorf("%s 得到 %d %s", url, w.Code, w.Body)
		}
	}
	if w := e.Do("u", "GET", path+"/x/restore-ai-note", "", "X-Ledger-Id", "shared"); w.Code != 200 {
		t.Errorf("唯讀成員可以預覽，得到 %d %s", w.Code, w.Body)
	}
}

// 20 個請求選取相同的交易。選取順序相反也不能死結，而且只有一個成功。
// 沒有先鎖住資料列的對照組見 TestUpdateSameVersionTogether。
func TestBatchTogether(t *testing.T) {
	for _, c := range []struct {
		name, url, body string
		refused         int
	}{
		{"刪除", "/batch-delete", `{"ids":[%s]}`, http.StatusNotFound},
		{"修改", "/batch-update", `{"ids":[%s],"patch":{"date":"2026-02-02"},"expected_updated_at":{"a":5,"b":5}}`, http.StatusConflict},
	} {
		for _, locks := range []bool{false, true} { // false 模擬過渡期的 Node，它不拿擁有者鎖
			t.Run(fmt.Sprintf("%s/擁有者鎖=%v", c.name, locks), func(t *testing.T) {
				e := crowd(t, locks).batch()
				e.seed("a", "")
				e.seed("b", "")
				responses := e.send(func(i int) *http.Request {
					ids := `"a","b"`
					if i%2 == 1 {
						ids = `"b","a"`
					}
					return e.Request("u", "POST", path+c.url, fmt.Sprintf(c.body, ids))
				})
				if got := testdb.Statuses(responses); got[200] != 1 || got[c.refused] != testdb.Workers-1 {
					t.Errorf("狀態碼是 %v", got)
				}
			})
		}
	}
}
