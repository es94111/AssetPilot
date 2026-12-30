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

func site(d *core.Deps, to http.RoundTripper) http.Handler {
	rt := httpapi.NewRouter("push", http.NotFoundHandler())
	rt.Log = d.Log
	Register(rt, d)
	simulated(From(d), to)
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
	c := tester{t, site(deps(s, nil), to)}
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
		OK      bool   `json:"ok"`
		Created bool   `json:"created"`
		ID      string `json:"id"`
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
	s, to, db := setup(t)
	testdb.User(t, db, "u2")
	c := tester{t, site(s.d, to)}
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
	s, to, db := setup(t)
	c := tester{t, site(s.d, to)}
	state := func(bill, budget, dividend bool) string {
		return fmt.Sprintf(`"preferences":{"bill_due":%t,"budget_exceeded":%t,"dividend":%t,"ledger":true}`, bill, budget, dividend)
	}
	show := func(want string) {
		t.Helper()
		c.want("GET", "preferences", "u1", "", 200, `{`+want+`,"categories":["bill_due","budget_exceeded","dividend","ledger"]}`)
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
		_, _, err := s.save(t.Context(), always, "u1", sub, "")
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
	go func() { _, _, err := s.save(t.Context(), always, "u1", device1("a"), ""); done <- err }()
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

// 每一種通知只看自己的開關。少加一個 case 時不能沿用股利的。
func TestEveryCategoryHasItsOwnSwitch(t *testing.T) {
	t.Parallel()
	for _, on := range categories {
		body, err := json.Marshal(map[string]bool{on: true})
		if err != nil {
			t.Fatal(err)
		}
		var p Preferences
		if err := json.Unmarshal(body, &p); err != nil {
			t.Fatal(err)
		}
		for _, category := range append([]string{"unknown"}, categories...) {
			if got := p.allows(category); got != (category == on) {
				t.Errorf("只打開 %s 時，%s 的結果是 %v", on, category, got)
			}
		}
	}
}
