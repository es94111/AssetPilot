package webhooks_test

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json/v2"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/app"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const master = "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f"

type site struct {
	t     *testing.T
	app   *app.App
	db    *store.Store
	login map[string]string
}

// open 走完整的入口、登入與路由，和正式伺服器相同。
func open(t *testing.T, env map[string]string) *site {
	t.Helper()
	db := testdb.New(t)
	c := db.Pool.Config().ConnConfig
	values := map[string]string{
		"DATABASE_URL": fmt.Sprintf("postgres://%s:%s@%s/%s", c.User, c.Password, net.JoinHostPort(c.Host, fmt.Sprint(c.Port)), c.Database),
		"JWT_SECRET":   "webhook-tests-only-secret-not-real", "NODE_ENV": "test", "GO_ROUTES": "integrations,v1", "API_TOKEN_ENCRYPTION_KEY": master,
		"ALLOWED_ORIGINS": "https://asset.example.com",
	}
	for k, v := range env {
		values[k] = v
	}
	a, err := app.New(t.Context(), app.Options{
		Env: config.FromMap(values), Log: slog.New(slog.DiscardHandler), Now: time.Now, HTTP: &http.Client{Timeout: time.Second},
		Legacy: http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { _, _ = io.WriteString(w, "next") }),
	})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = a.Close(context.Background()) })
	if err := a.Check(t.Context()); err != nil {
		t.Fatal(err)
	}
	s := &site{t: t, app: a, db: db, login: map[string]string{}}
	for _, id := range []string{"u1", "u2"} {
		testdb.User(t, db, id)
		session, err := a.Deps.Auth.CreateSession(t.Context(), httptest.NewRequest("POST", "/", nil), id, 0)
		if err != nil {
			t.Fatal(err)
		}
		s.login[id] = session.Token
		for _, scope := range []string{"webhooks:manage", "transactions:read"} {
			sum := sha256.Sum256([]byte("ap_api_" + id + scope))
			testdb.Exec(t, db, `INSERT INTO api_tokens (id, user_id, name, token_hash, token_prefix, scopes, created_at, last_used_at, expires_at, revoked_at)
				VALUES ($1, $2, 't', $3, 'ap', $4, 1, 0, 0, 0)`, id+scope, id, hex.EncodeToString(sum[:]), scope)
		}
	}
	return s
}

type reply struct {
	status  int
	body    string
	noStore bool
}

// call 依路徑用 Cookie 或 API Token 送出。user 是空字串時不帶身分。
func (s *site) call(user, method, path, body string) reply {
	r := httptest.NewRequest(method, path, strings.NewReader(body))
	r.Header.Set("Origin", "https://asset.example.com")
	if user != "" && strings.HasPrefix(path, "/api/v1/") {
		scope := "webhooks:manage"
		if id, ok := strings.CutSuffix(user, "-唯讀"); ok {
			user, scope = id, "transactions:read"
		}
		r.Header.Set("Authorization", "Bearer ap_api_"+user+scope)
	} else if user != "" {
		r.Header.Set("Cookie", auth.CookieName+"="+s.login[user])
	}
	w := httptest.NewRecorder()
	s.app.Handler.ServeHTTP(w, r)
	return reply{w.Code, w.Body.String(), w.Header().Get("Cache-Control") == "no-store"}
}

func (s *site) expect(name string, got reply, status int, body string) {
	s.t.Helper()
	if got.status != status || got.body != body {
		s.t.Errorf("%s 得到 %d %s，應為 %d %s", name, got.status, got.body, status, body)
	}
}

type created struct {
	Subscription struct {
		ID            string   `json:"id"`
		URL           string   `json:"url"`
		Events        []string `json:"events"`
		Active        bool     `json:"active"`
		SecretPrefix  string   `json:"secretPrefix"`
		CreatedAt     string   `json:"createdAt"`
		UpdatedAt     string   `json:"updatedAt"`
		LastSuccessAt *string  `json:"lastSuccessAt"`
		LastFailureAt *string  `json:"lastFailureAt"`
	} `json:"subscription"`
	Secret string `json:"secret"`
}

func TestManagement(t *testing.T) {
	s := open(t, nil)
	for _, base := range []string{"/api/user/webhooks", "/api/v1/webhooks"} {
		v1 := strings.Contains(base, "v1")
		missing, deleted := `{"error":"找不到此 Webhook 訂閱"}`, `{"success":true}`
		if v1 {
			missing, deleted = `{"error":"找不到此 Webhook 訂閱","code":"NotFound"}`, `{"ok":true}`
			s.expect("權限不足", s.call("u1-唯讀", "GET", base, ""), 403, `{"error":"此 API Token 缺少必要權限範圍：webhooks:manage","code":"InsufficientScope"}`)
		}
		if got := s.call("", "GET", base, ""); got.status != 401 {
			t.Errorf("沒有登入得到 %d", got.status)
		}
		s.expect("空清單", s.call("u1", "GET", base, ""), 200, `{"subscriptions":[]}`)
		got := s.call("u1", "POST", base, `{"url":" https://EXAMPLE.com/a b ","events":["transaction.created","transaction.deleted"]}`)
		var c created
		if err := json.Unmarshal([]byte(got.body), &c, json.RejectUnknownMembers(true)); err != nil {
			t.Fatal(err, got)
		}
		sub := c.Subscription
		if got.status != 201 || got.noStore != v1 || sub.URL != "https://example.com/a%20b" || !sub.Active || len(sub.Events) != 2 || sub.SecretPrefix != c.Secret[:14] ||
			!strings.HasPrefix(c.Secret, "whsec_") || len(c.Secret) != 49 || sub.CreatedAt != sub.UpdatedAt || sub.LastSuccessAt != nil || sub.LastFailureAt != nil {
			t.Errorf("%s 建立得到 %+v", base, got)
		}
		if text := testdb.One[string](t, s.db, "SELECT secret_encrypted FROM webhook_subscriptions WHERE id = $1", sub.ID); strings.Contains(text, c.Secret) {
			t.Error("資料庫存了明文密鑰")
		}
		if list := s.call("u1", "GET", base, ""); !strings.Contains(list.body, sub.ID) || strings.Contains(list.body, c.Secret) {
			t.Errorf("清單 %s", list.body)
		}
		s.expect("別人的清單", s.call("u2", "GET", base, ""), 200, `{"subscriptions":[]}`)
		s.expect("改別人的訂閱", s.call("u2", "PATCH", base+"/"+sub.ID, `{"active":false}`), 404, missing)
		s.expect("刪別人的訂閱", s.call("u2", "DELETE", base+"/"+sub.ID, ""), 404, missing)
		if got := s.call("u1", "PATCH", base+"/"+sub.ID, `{"active":false,"events":null}`); got.status != 200 || got.noStore != v1 ||
			!strings.Contains(got.body, `"active":false`) || !strings.Contains(got.body, `"transaction.updated"`) || strings.Contains(got.body, c.Secret) {
			t.Errorf("修改得到 %+v", got)
		}
		s.expect("刪除", s.call("u1", "DELETE", base+"/"+sub.ID, ""), 200, deleted)
		s.expect("再刪一次", s.call("u1", "DELETE", base+"/"+sub.ID, ""), 404, missing)
		wantAudit := `webhook_subscription_create {"webhook_subscription_id":"` + sub.ID + `","webhook_url":"https://example.com/a%20b","webhook_events":"transaction.created transaction.deleted"}` + "\n" +
			`webhook_subscription_update {"webhook_subscription_id":"` + sub.ID + `","webhook_url":"https://example.com/a%20b","webhook_events":"transaction.created transaction.updated transaction.deleted"}` + "\n" +
			`webhook_subscription_delete {"webhook_subscription_id":"` + sub.ID + `"}`
		if got := testdb.One[string](t, s.db, `SELECT string_agg(action || ' ' || metadata, E'\n' ORDER BY timestamp, CASE action WHEN 'webhook_subscription_create' THEN 0 WHEN 'webhook_subscription_update' THEN 1 ELSE 2 END)
			FROM data_operation_audit_log WHERE user_id = 'u1' AND result = 'success' AND metadata LIKE '%' || $1 || '%'`, sub.ID); got != wantAudit {
			t.Errorf("稽核\n%s\n應為\n%s", got, wantAudit)
		}
	}
}

// 錯誤文字與檢查順序：網址 → 事件 → 啟用 → 沒有任何欄位 → 找不到。
func TestInvalidInput(t *testing.T) {
	s := open(t, nil)
	const crash = `{"error":"伺服器發生錯誤，請稍後再試"}`
	invalid := func(message, code string) string { return `{"error":"` + message + `","code":"` + code + `"}` }
	noURL, badJSON := invalid("必須提供 Webhook 目標網址（url）", "ValidationError"), invalid("JSON 格式無效", "ValidationError")
	nothing := invalid("必須提供 url、events 或 active 其中之一", "ValidationError")
	for _, c := range []struct {
		method, body string
		user, v1     string
		status       int
	}{
		{"POST", ``, noURL, noURL, 400}, {"POST", `壞掉`, noURL, badJSON, 400}, {"POST", `[1]`, noURL, badJSON, 400}, {"POST", `5`, noURL, badJSON, 400}, {"POST", `{"url":5}`, noURL, noURL, 400},
		{"POST", `{"url":"http://a.com","events":["x"]}`, invalid("Webhook 目標網址必須使用 HTTPS", "InsecureWebhookUrl"), "", 400},
		{"POST", `{"url":"https://127.0.0.1/"}`, invalid("Webhook 目標網址不得指向本機或內部網路", "InsecureWebhookUrl"), "", 400},
		{"POST", `{"url":"https://a.com","events":["x"]}`, invalid("不支援的事件類型：x", "InvalidEvent"), "", 400},
		{"POST", `{"url":"https://a.com","events":[]}`, invalid("至少需要訂閱一個事件類型", "ValidationError"), "", 400},
		{"PATCH", `{"url":"x","events":["x"],"active":1}`, invalid("Webhook 目標網址格式無效", "ValidationError"), "", 400},
		{"PATCH", `{"events":["x"],"active":1}`, invalid("不支援的事件類型：x", "InvalidEvent"), "", 400},
		{"PATCH", `{"active":1}`, invalid("active 必須為布林值", "ValidationError"), "", 400},
		{"PATCH", `{"name":1}`, nothing, "", 400}, {"PATCH", `[]`, nothing, badJSON, 400}, {"PATCH", `0`, nothing, badJSON, 400},
	} {
		if c.v1 == "" {
			c.v1 = c.user
		}
		path := ""
		if c.method == "PATCH" {
			path = "/missing"
		}
		s.expect(c.body, s.call("u1", c.method, "/api/user/webhooks"+path, c.body), c.status, c.user)
		s.expect(c.body, s.call("u1", c.method, "/api/v1/webhooks"+path, c.body), c.status, c.v1)
	}
	for _, body := range []string{`5`, `true`, `"url"`} { // Node 在這裡會出錯
		s.expect(body, s.call("u1", "PATCH", "/api/user/webhooks/missing", body), 500, crash)
	}
	if n := testdb.One[int](t, s.db, "SELECT count(*) FROM webhook_subscriptions"); n != 0 {
		t.Errorf("寫入了 %d 組", n)
	}
}

func TestMissingMasterKey(t *testing.T) {
	for key, want := range map[string]string{
		"":    `{"error":"尚未設定 Webhook 簽章密鑰的加密主密鑰","code":"EncryptionKeyMissing"}`,
		"old": `{"error":"Webhook 加密主密鑰須使用至少 32 位元組的隨機金鑰，例如由 openssl rand -hex 32 產生","code":"EncryptionKeyInvalid"}`,
	} {
		s := open(t, map[string]string{"API_TOKEN_ENCRYPTION_KEY": key})
		s.expect("主密鑰 "+key, s.call("u1", "POST", "/api/user/webhooks", `{"url":"https://a.com"}`), 500, want)
		s.expect("主密鑰 "+key, s.call("u1", "POST", "/api/v1/webhooks", `{"url":"https://a.com"}`), 500, want)
	}
}

func TestDeliveryList(t *testing.T) {
	s := open(t, nil)
	testdb.Exec(t, s.db, `INSERT INTO webhook_deliveries (id, subscription_id, user_id, event_type, payload, status, attempts, last_status_code, last_error, response_body, created_at, updated_at, next_retry_at, delivered_at)
		SELECT 'd' || i, CASE WHEN i % 2 = 0 THEN 'even' ELSE 'odd' END, CASE WHEN i = 250 THEN 'u2' ELSE 'u1' END, 'transaction.created', '不可外流', 'pending', 0, 0, '', '', i, i, 0, 0 FROM generate_series(1, 250) i`)
	testdb.Exec(t, s.db, "UPDATE webhook_deliveries SET status = 'success', attempts = 2, last_status_code = 200, last_error = '舊', delivered_at = 1000 WHERE id = 'd249'")
	const first = `{"id":"d249","subscriptionId":"odd","eventType":"transaction.created","status":"success","attempts":2,"lastStatusCode":200,"lastError":"舊","createdAt":"1970-01-01T00:00:00.249Z","updatedAt":"1970-01-01T00:00:00.249Z","deliveredAt":"1970-01-01T00:00:01.000Z"}`
	const second = `{"id":"d248","subscriptionId":"even","eventType":"transaction.created","status":"pending","attempts":0,"lastStatusCode":null,"lastError":"","createdAt":"1970-01-01T00:00:00.248Z","updatedAt":"1970-01-01T00:00:00.248Z","deliveredAt":null}`
	badLimit := `{"code":"ValidationError","error":"limit 必須為正整數","field":"limit"}`
	for _, base := range []string{"/api/user/webhooks/deliveries", "/api/v1/webhooks/deliveries"} {
		s.expect("前兩筆", s.call("u1", "GET", base+"?limit=2", ""), 200, `{"deliveries":[`+first+`,`+second+`]}`)
		s.expect("依訂閱", s.call("u1", "GET", base+"?limit=1&subscriptionId=even", ""), 200, `{"deliveries":[`+second+`]}`)
		s.expect("查不到", s.call("u1", "GET", base+"?subscriptionId=none", ""), 200, `{"deliveries":[]}`)
		for query, want := range map[string]int{"": 50, "?subscriptionId=": 50, "?limit=1000": 200, "?limit=3&limit=9": 3, "?limit=0x5": 5} {
			if got := s.call("u1", "GET", base+query, ""); strings.Count(got.body, `"id"`) != want || strings.Contains(got.body, "不可外流") {
				t.Errorf("%s%s 得到 %d 筆", base, query, strings.Count(got.body, `"id"`))
			}
		}
	}
	for query, want := range map[string]int{"limit=": 50, "limit=0": 50, "limit=abc": 50, "limit=-3": 1, "limit=0.4": 1, "limit=200.5": 200} {
		if got := s.call("u1", "GET", "/api/user/webhooks/deliveries?"+query, ""); strings.Count(got.body, `"id"`) != want {
			t.Errorf("%s 得到 %d 筆", query, strings.Count(got.body, `"id"`))
		}
		s.expect(query, s.call("u1", "GET", "/api/v1/webhooks/deliveries?"+query, ""), 400, badLimit)
	}
	s.expect("小數", s.call("u1", "GET", "/api/user/webhooks/deliveries?limit=1.5", ""), 500, `{"error":"伺服器發生錯誤，請稍後再試"}`) // Node 也是 500
	s.expect("小數", s.call("u1", "GET", "/api/v1/webhooks/deliveries?limit=1.5", ""), 400, badLimit)
}

// 已登入的請求和 API Token 的請求都會順便投遞。這裡用訂閱已刪除的事件，不需要對外連線。
func TestRequestsTriggerDelivery(t *testing.T) {
	for _, path := range []string{"/api/user/webhooks", "/api/v1/webhooks"} {
		for jobs, want := range map[string]string{"webhook": "failed", "": "pending"} {
			s := open(t, map[string]string{"ASSETPILOT_GO_JOBS": jobs})
			testdb.Exec(t, s.db, `INSERT INTO webhook_deliveries (id, subscription_id, user_id, event_type, payload, status, attempts, last_status_code, last_error, response_body, created_at, updated_at, next_retry_at, delivered_at)
				VALUES ('d', 'gone', 'u1', 'transaction.created', '{}', 'pending', 0, 0, '', '', 1, 1, 0, 0)`)
			s.expect(path, s.call("u1", "GET", path, ""), 200, `{"subscriptions":[]}`)
			s.app.Deps.Tasks.Wait()
			if got := testdb.One[string](t, s.db, "SELECT status FROM webhook_deliveries"); got != want {
				t.Errorf("%s 工作 %q：狀態 %s，應為 %s", path, jobs, got, want)
			}
		}
	}
}
