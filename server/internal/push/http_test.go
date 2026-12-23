package push

import (
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func site(d *core.Deps) http.Handler {
	rt := httpapi.NewRouter("push", http.NotFoundHandler())
	rt.Log = d.Log
	Register(rt, d)
	return rt
}

func request(method, path, user, body string) *http.Request {
	r := httptest.NewRequest(method, "/api/push/"+path, strings.NewReader(body))
	if user != "" {
		r.Header.Set("Cookie", "authToken="+user)
	}
	r.Header.Set("User-Agent", "測試")
	return r
}

type tester struct {
	t *testing.T
	h http.Handler
}

func (c tester) want(method, path, user, body string, status int, expected string) string {
	c.t.Helper()
	w := httptest.NewRecorder()
	c.h.ServeHTTP(w, request(method, path, user, body))
	got := strings.TrimSpace(w.Body.String())
	if w.Code != status || (expected != "" && got != expected) {
		c.t.Errorf("%s %s %s\n得到 %d %s\n應為 %d %s", method, path, body, w.Code, got, status, expected)
	}
	if method == http.MethodGet && status == 200 && w.Header().Get("Cache-Control") != "no-store" {
		c.t.Errorf("%s 不能快取", path)
	}
	return got
}

func body(sub subscription) string {
	return fmt.Sprintf(`{"subscription":{"endpoint":%q,"keys":{"p256dh":%q,"auth":%q}}}`, sub.endpoint, sub.p256dh, sub.auth)
}

func TestSubscriptionEndpoints(t *testing.T) {
	t.Parallel()
	s, to := testdb.New(t), &service{}
	testdb.User(t, s, "u1")
	testdb.User(t, s, "u2")
	c := tester{t, site(deps(s, to, nil))}
	for _, op := range []string{"GET public-key", "GET preferences", "PUT preferences", "GET subscriptions", "POST subscriptions", "DELETE subscriptions/x", "POST unsubscribe", "POST test"} {
		method, path, _ := strings.Cut(op, " ")
		c.want(method, path, "", "{}", 401, `{"error":"請先登入"}`)
	}
	c.want("GET", "public-key", "u1", "", 200, `{"enabled":true,"publicKey":"`+testKeys.public+`"}`)
	c.want("GET", "subscriptions", "u1", "", 200, `{"subscriptions":[],"maxSubscriptions":20,"count":0}`)
	c.want("POST", "test", "u1", "", 409, `{"error":"尚未訂閱任何裝置","code":"NoSubscription"}`)
	c.want("POST", "subscriptions", "u1", "{bad", 400, `{"error":"推播端點格式不正確","code":"InvalidPushSubscription"}`)
	c.want("POST", "subscriptions", "u1", `{"subscription":"x"}`, 400, `{"error":"缺少訂閱內容","code":"InvalidPushSubscription"}`)

	var created struct {
		OK, Created bool
		ID          string
	}
	if err := json.Unmarshal([]byte(c.want("POST", "subscriptions", "u1", body(device1("a")), 200, "")), &created); err != nil || !created.OK || !created.Created || len(created.ID) != 32 {
		t.Fatalf("得到 %+v：%v", created, err)
	}
	c.want("POST", "subscriptions", "u1", body(device1("a")), 200, `{"ok":true,"id":"`+created.ID+`","created":false}`)
	entry := `{"id":"` + created.ID + `","endpointHost":"fcm.googleapis.com","userAgent":"æ¸¬è©¦","createdAt":1797912000000,"lastSuccessAt":%s,"failureCount":0,"disabled":false,"isCurrent":%s}`
	c.want("GET", "subscriptions", "u1", "", 200, `{"subscriptions":[`+fmt.Sprintf(entry, "null", "false")+`],"maxSubscriptions":20,"count":1}`)
	c.want("POST", "test", "u1", "", 200, `{"ok":true,"delivered":1,"expired":0}`)

	r := request("GET", "subscriptions", "u1", "")
	r.Header.Set("X-Push-Endpoint", device1("a").endpoint)
	w := httptest.NewRecorder()
	c.h.ServeHTTP(w, r)
	if got := w.Body.String(); !strings.Contains(got, fmt.Sprintf(entry, "1797912000000", "true")) || strings.Contains(got, "/fcm/send/") {
		t.Errorf("得到 %s", got)
	}

	to.reply(500, nil)
	c.want("POST", "test", "u1", "", 502, `{"error":"Received unexpected push service response","code":"PushFailed"}`)
	to.reply(410, nil)
	c.want("POST", "test", "u1", "", 502, `{"error":"推播發送失敗","code":"PushFailed"}`)
	c.want("GET", "subscriptions", "u1", "", 200, `{"subscriptions":[],"maxSubscriptions":20,"count":0}`)
}

func TestRemoveOnlyOwnSubscriptions(t *testing.T) {
	t.Parallel()
	s, _, db := setup(t)
	testdb.User(t, db, "u2")
	c := tester{t, site(s.d)}
	id := subscribe(t, s, "u1", device1("a"))
	const none, one = `{"ok":true,"removed":0}`, `{"ok":true,"removed":1}`
	c.want("DELETE", "subscriptions/"+id, "u2", "", 200, none)
	c.want("DELETE", "subscriptions/%20", "u1", "", 200, none)
	c.want("DELETE", "subscriptions/"+id, "u1", "", 200, one)
	c.want("DELETE", "subscriptions/"+id, "u1", "", 200, none)
	subscribe(t, s, "u1", device1("b"))
	unsubscribe := `{"endpoint":" ` + device1("b").endpoint + ` "}`
	for _, missing := range []string{"", "{}", `{"endpoint":null}`, `{"endpoint":"  "}`} {
		c.want("POST", "unsubscribe", "u1", missing, 400, `{"error":"缺少端點","code":"ValidationError"}`)
	}
	c.want("POST", "unsubscribe", "u1", `{"endpoint":5}`, 200, none)
	c.want("POST", "unsubscribe", "u2", unsubscribe, 200, none)
	c.want("POST", "unsubscribe", "u1", unsubscribe, 200, one)
}

func TestPreferenceEndpoints(t *testing.T) {
	t.Parallel()
	s, _, db := setup(t)
	c := tester{t, site(s.d)}
	state := func(bill, budget, dividend bool) string {
		return fmt.Sprintf(`"preferences":{"bill_due":%t,"budget_exceeded":%t,"dividend":%t}`, bill, budget, dividend)
	}
	show := func(want string) {
		t.Helper()
		c.want("GET", "preferences", "u1", "", 200, `{`+want+`,"categories":["bill_due","budget_exceeded","dividend"]}`)
	}
	show(state(true, true, true))
	for _, empty := range []string{"", "{}", "[]", `{"preferences":{}}`, `{"preferences":"bill_due"}`, `{"preferences":null}`, `{"other":true}`, `{"bill_due":true} x`} {
		c.want("PUT", "preferences", "u1", empty, 400, `{"error":"未提供任何有效的通知種類","code":"ValidationError"}`)
	}
	if n := testdb.One[int](t, db, "SELECT count(*) FROM user_settings"); n != 0 {
		t.Error("沒有要改的種類時不應寫入")
	}
	// 沒有設定列的舊使用者也能更新，其他欄位和 Node 建立的相同。
	c.want("PUT", "preferences", "u1", `{"preferences":{"bill_due":false,"other":1}}`, 200, `{"ok":true,`+state(false, true, true)+`}`)
	testdb.User(t, db, "u2")
	testdb.Exec(t, db, "INSERT INTO user_settings (user_id, updated_at, push_bill_due) VALUES ('u2', $1, 0)", noon.UnixMilli())
	if !testdb.One[bool](t, db, "SELECT (SELECT to_jsonb(a) - 'user_id' FROM user_settings a WHERE user_id = 'u1') = (SELECT to_jsonb(b) - 'user_id' FROM user_settings b WHERE user_id = 'u2')") {
		t.Error("新增的設定列和資料表預設值不同")
	}
	c.want("PUT", "preferences", "u1", `{"dividend":false,"bill_due":true}`, 200, `{"ok":true,`+state(true, true, false)+`}`)
	// 依欄位順序處理：錯誤之前的已經生效，之後的沒有。
	c.want("PUT", "preferences", "u1", `{"dividend":true,"bill_due":"no","budget_exceeded":false}`, 400, `{"error":"bill_due 必須為布林值","code":"ValidationError","field":"bill_due"}`)
	show(state(true, true, true))
	c.want("PUT", "preferences", "u1", `{"dividend":null}`, 400, `{"error":"dividend 必須為布林值","code":"ValidationError","field":"dividend"}`)
	c.want("PUT", "preferences", "u1", `{"dividend":1,"bill_due":false,"dividend":false}`, 200, `{"ok":true,`+state(false, true, false)+`}`)
	if got := testdb.One[int64](t, db, "SELECT updated_at FROM user_settings WHERE user_id = 'u1'"); got != noon.UnixMilli() {
		t.Errorf("更新時間 %d", got)
	}
}

// 同時改不同的種類，沒有設定列時也不會互相蓋掉。
func TestConcurrentPreferences(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	testdb.User(t, s, "u1")
	h := site(deps(s, &service{}, nil))
	testdb.Warm(t, s, testdb.Workers)
	responses := testdb.Contend(t, s, h, func(i int) *http.Request {
		return request("PUT", "preferences", "u1", `{"`+categories[i%3]+`":false}`)
	})
	if got := testdb.Statuses(responses); got[200] != testdb.Workers {
		t.Errorf("狀態碼 %v", got)
	}
	if got := testdb.One[int](t, s, "SELECT push_bill_due + push_budget_exceeded + push_dividend FROM user_settings"); got != 0 {
		t.Errorf("還有 %d 種沒有關閉", got)
	}
}

func fill(t *testing.T, s *store.Store, user string, n int) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO web_push_subscriptions (id, user_id, endpoint, p256dh, auth, created_at, updated_at)
		SELECT $1 || n, $1, 'https://fcm.googleapis.com/' || $1 || n, 'x', 'x', n, n FROM generate_series(1, $2) n`, user, n)
}

func TestSubscriptionLimit(t *testing.T) {
	t.Parallel()
	s, _, db := setup(t)
	testdb.User(t, db, "u2")
	fill(t, db, "u1", maxSubscriptions)
	refused := func(name string, sub subscription) {
		t.Helper()
		_, _, err := s.save(t.Context(), "u1", sub, "")
		var reject *httpapi.RejectError
		if !errors.As(err, &reject) || !strings.Contains(string(reject.Response.Body), "訂閱裝置數已達上限（20）") {
			t.Errorf("%s應拒絕，得到 %v", name, err)
		}
	}
	existing := subscription{"https://fcm.googleapis.com/u11", validKey, validAuth}
	refused("新增", device1("new"))
	subscribe(t, s, "u1", existing) // 更新啟用中的端點不受上限影響
	testdb.Exec(t, db, "UPDATE web_push_subscriptions SET disabled_at = 1 WHERE endpoint = $1", existing.endpoint)
	subscribe(t, s, "u1", device1("new"))
	refused("重新啟用", existing)
	subscribe(t, s, "u2", device1("shared"))
	refused("從別人轉入", device1("shared"))
	if got := testdb.One[string](t, db, "SELECT user_id FROM web_push_subscriptions WHERE endpoint = $1", device1("shared").endpoint); got != "u2" {
		t.Errorf("拒絕時不能先改綁，得到 %s", got)
	}
}

// 已有 19 個裝置時同時新增 20 個，只有一個成功。
func TestConcurrentSubscriptionLimit(t *testing.T) {
	testdb.LockCases(t, []string{"web_push_subscriptions"}, func(t *testing.T, s *store.Store, locked bool) {
		testdb.User(t, s, "u1")
		fill(t, s, "u1", maxSubscriptions-1)
		responses := testdb.Contend(t, s, site(deps(s, &service{}, nil)), func(i int) *http.Request {
			return request("POST", "subscriptions", "u1", body(device1(fmt.Sprint(i))))
		})
		statuses, total := testdb.Statuses(responses), active(t, s, "u1")
		if !locked {
			if total <= maxSubscriptions {
				t.Errorf("對照組應超過上限，得到 %d", total)
			}
			return
		}
		if total != maxSubscriptions || statuses[200] != 1 || statuses[400] != testdb.Workers-1 {
			t.Errorf("共 %d 個裝置，狀態碼 %v", total, statuses)
		}
	})
}

// 20 個人同時登記同一個端點。每人的鎖不同，擋不住這種情況，要靠唯一條件讓後到的改用更新。
func TestConcurrentSameEndpoint(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	for i := range testdb.Workers {
		testdb.User(t, s, fmt.Sprintf("u%d", i))
	}
	testdb.SlowWrites(t, s, "web_push_subscriptions")
	testdb.Warm(t, s, testdb.Workers)
	responses := testdb.Contend(t, s, site(deps(s, &service{}, nil)), func(i int) *http.Request {
		return request("POST", "subscriptions", fmt.Sprintf("u%d", i), body(device1("shared")))
	})
	created := 0
	for _, r := range responses {
		if strings.Contains(r.Body.String(), `"created":true`) {
			created++
		}
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM web_push_subscriptions"); n != 1 || created != 1 || testdb.Statuses(responses)[200] != testdb.Workers {
		t.Errorf("共 %d 列，新增 %d 次，狀態碼 %v", n, created, testdb.Statuses(responses))
	}
}

// 鍵值要和 Node 相同，兩邊同時新增時才會互相排隊。
func TestSharesLockWithNode(t *testing.T) {
	t.Parallel()
	s, _, db := setup(t)
	tx, err := db.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(t.Context()) }()
	if _, err := tx.Exec(t.Context(), "SELECT pg_advisory_xact_lock(hashtext($1))", "assetpilot:web-push-subscription-limit:u1"); err != nil {
		t.Fatal(err)
	}
	done := make(chan error, 1)
	go func() { _, _, err := s.save(t.Context(), "u1", device1("a"), ""); done <- err }()
	for testdb.One[int](t, db, "SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND NOT granted AND database = (SELECT oid FROM pg_database WHERE datname = current_database())") == 0 {
		select {
		case err := <-done:
			t.Fatalf("沒有等 Node 的鎖就寫入了：%v", err)
		default:
		}
	}
	if err := tx.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	if err := <-done; err != nil {
		t.Error(err)
	}
}
