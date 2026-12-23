package notices

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type obj = map[string]any

// people 讓測試直接指定登入者。登入編號固定是 s-使用者，admin 才是管理員。
type people struct{}

func (people) Authenticate(r *http.Request) (auth.Identity, error) {
	user := r.Header.Get("X-Test-User")
	if user == "" {
		return auth.Identity{}, httpapi.Reject(http.StatusUnauthorized, "未登入")
	}
	return auth.Identity{OwnerID: user, ActorID: user, SessionID: "s-" + user, IsAdmin: user == "admin", Timezone: "Asia/Taipei"}, nil
}

func (people) CheckAdmin(_ *http.Request, id auth.Identity, _ bool) error {
	if !id.IsAdmin {
		return httpapi.Reject(http.StatusForbidden, "需要管理員權限")
	}
	return nil
}

type site struct {
	*testapi.API
	t   *testing.T
	db  *store.Store
	svc *service

	// 模擬的辨識服務。
	addrs  []netip.Addr
	status int
	reply  string
	onDNS  func() // 查詢網域時執行，用來在送出之前改變設定
	sent   []string
}

func (s *site) RoundTrip(r *http.Request) (*http.Response, error) {
	b, err := io.ReadAll(r.Body)
	if err != nil {
		return nil, err
	}
	s.sent = append(s.sent, r.URL.String()+" "+r.Header.Get("Authorization")+" "+string(b))
	if s.status == 0 {
		return nil, io.ErrUnexpectedEOF
	}
	return &http.Response{StatusCode: s.status, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(s.reply))}, nil
}

func completion(fields obj) string {
	content, _ := json.Marshal(fields)
	b, _ := json.Marshal(obj{"choices": []obj{{"message": obj{"content": string(content)}}}})
	return string(b)
}

var bought = completion(obj{"kind": "purchase", "amount": "75", "currency": "TWD", "merchant": "測試商店", "occurredAt": nil, "timeEvidence": nil})

func open(t *testing.T, db *store.Store) *site {
	t.Helper()
	s := &site{t: t, db: db, addrs: []netip.Addr{netip.MustParseAddr("2606:4700::1111"), netip.MustParseAddr("203.0.114.21")}, status: 200, reply: bought}
	s.API = testapi.New(t, db, func(rt *httpapi.Router, d *core.Deps) {
		d.Env = config.FromMap(map[string]string{"NOTIFICATION_AI_SETTINGS_KEY": strings.Repeat("aB", 32)})
		d.Access = &access.Guard{Auth: people{}, Ledgers: d.Ledger}
		d.Auth = auth.New(auth.Options{Store: db, Env: d.Env, Now: d.Now})
		d.Audit = audit.New(audit.Options{Store: db, Env: d.Env, Now: d.Now, Log: d.Log})
		s.svc = newService(d)
		s.svc.resolve = func(context.Context, string, time.Duration) []netip.Addr {
			if s.onDNS != nil {
				s.onDNS()
			}
			return s.addrs
		}
		s.svc.transport = func(addr netip.Addr) http.RoundTripper {
			if !addr.Is4() {
				t.Errorf("連到 %s，應該先挑 IPv4", addr)
			}
			return s
		}
		s.svc.registerApp(rt)
		s.svc.registerAdmin(rt)
	})
	return s
}

func newSite(t *testing.T) *site {
	t.Helper()
	db := testdb.New(t)
	for _, user := range []string{"u1", "admin"} {
		testdb.User(t, db, user)
		testdb.Exec(t, db, `INSERT INTO login_sessions (id, user_id, token_hash, device_name, ip_address, login_at, device_id)
			VALUES ('s-' || $1::text, $1, 'x', 'iPhone', '', 1, 'phone')`, user)
	}
	return open(t, db)
}

const (
	adminPath   = "/api/admin/notification-ai"
	capturePath = "/api/app/notification-capture"
	parsePath   = capturePath + "/parse"
	endpoint    = "https://recognizer.example.test/v1/"
)

func (s *site) call(user, method, path string, body any, status int, headers ...string) (obj, *httptest.ResponseRecorder) {
	s.t.Helper()
	text := ""
	if body != nil {
		b, err := json.Marshal(body)
		if err != nil {
			s.t.Fatal(err)
		}
		text = string(b)
	}
	w := s.Do(user, method, path, text, headers...)
	var out obj
	if err := json.Unmarshal(w.Body.Bytes(), &out); err != nil || w.Code != status {
		s.t.Fatalf("%s %s %s\n得到 %d %s，應為 %d", method, path, text, w.Code, w.Body, status)
	}
	return out, w
}

func (s *site) configure(version int, change obj, status int) obj {
	s.t.Helper()
	body := obj{"version": version, "endpoint": endpoint, "model": "test-model", "enabled": true}
	for k, v := range change {
		body[k] = v
	}
	out, _ := s.call("admin", "PUT", adminPath, body, status)
	return out
}

// consent 以 App 登入同意目前的設定，回傳擷取憑證的標頭。
func (s *site) consent() []string {
	s.t.Helper()
	config, _ := s.call("u1", "GET", capturePath, nil, 200)
	out, _ := s.call("u1", "PUT", capturePath, obj{"revision": config["revision"]}, 200, "X-AssetPilot-Device-Id", "phone")
	return []string{"Authorization", "Bearer " + out["token"].(string)}
}

func notification() obj {
	return obj{"sourceId": "line-pay", "title": "付款通知", "body": "卡號末四碼 5678 於測試商店支付 NT$75。", "receivedAt": "2026-12-23T12:00:00+08:00"}
}

func TestSettings(t *testing.T) {
	s := newSite(t)
	s.Want("u1", "GET", capturePath, "", 200, `{"available":false,"origin":"","model":"","revision":"","sources":`+encoded(t, sources)+`}`)
	s.Want("admin", "GET", adminPath, "", 200, `{"endpoint":"`+defaultEndpoint+`","model":"`+defaultModel+`","enabled":false,"version":0,"hasApiKey":false,"canStoreKey":true}`)
	s.call("u1", "GET", adminPath, nil, 403)
	s.call("u1", "PUT", adminPath, obj{}, 403)
	s.call("admin", "POST", adminPath, nil, 400) // 還沒設定

	for _, change := range []obj{
		{"model": ""}, {"model": " "}, {"model": "a b"}, {"model": 1}, {"model": strings.Repeat("x", 201)}, {"enabled": 1}, {"enabled": nil},
		{"apiKey": ""}, {"apiKey": "有中文"}, {"apiKey": 5}, {"apiKey": strings.Repeat("k", 1025)}, {"apiKey": "a b"},
		{"endpoint": "http://a.example.test"}, {"endpoint": endpoint + "?key=x"}, {"endpoint": "https://127.0.0.1"}, {"endpoint": nil},
		{}, // 要啟用就一定要有 API Key
	} {
		s.configure(0, change, 400)
	}
	for _, body := range []string{"", "x", "[]", "5", "null"} {
		if w := s.Do("admin", "PUT", adminPath, body); w.Code != 400 {
			t.Errorf("%q 得到 %d %s", body, w.Code, w.Body)
		}
	}
	if w := s.Do("admin", "PUT", adminPath, `{"x":"`+strings.Repeat("x", 4096)+`"}`); w.Code != 413 {
		t.Errorf("內容太大得到 %d", w.Code)
	}
	s.configure(1, obj{"apiKey": "k"}, 409)

	const key = "test-notification-provider-key"
	saved := s.configure(0, obj{"apiKey": key, "model": " test-model "}, 200)
	if got := encoded(t, saved); got != `{"canStoreKey":true,"enabled":true,"endpoint":"https://recognizer.example.test/v1/chat/completions","hasApiKey":true,"model":"test-model","version":1}` {
		t.Errorf("儲存後得到 %s", got)
	}
	if stored := testdb.One[string](t, s.db, "SELECT key_encrypted FROM notification_ai_settings"); stored == "" || strings.Contains(stored, key) {
		t.Errorf("API Key 沒有加密：%s", stored)
	}
	revision := func() string { return testdb.One[string](t, s.db, "SELECT revision FROM notification_ai_settings") }
	first := revision()
	s.configure(1, obj{"endpoint": "https://other.example.test/v1"}, 400) // 換網址要重新輸入 Key
	s.configure(1, obj{"enabled": false}, 200)
	if revision() != first {
		t.Error("只改啟用狀態，不需要使用者重新同意")
	}
	s.configure(2, obj{"model": "new-model"}, 200)
	if revision() == first {
		t.Error("換了模型，使用者要重新同意")
	}
	s.configure(3, obj{"apiKey": nil, "enabled": false}, 200)
	if got, _ := s.call("admin", "GET", adminPath, nil, 200); got["hasApiKey"] != false {
		t.Errorf("移除 Key 之後得到 %v", got)
	}
	if n := testdb.One[int](t, s.db, "SELECT count(*) FROM data_operation_audit_log WHERE action = 'admin.notification_ai.update' AND user_id = 'admin'"); n != 4 {
		t.Errorf("稽核有 %d 筆，應為 4", n)
	}

	s.svc.d.Env = config.FromMap(nil)
	s.configure(4, obj{"apiKey": key}, 503)
}

// 對應 notificationCaptureRoutes.test.ts：只回傳草稿，憑證綁定這次登入與同意的版本。
func TestCapture(t *testing.T) {
	s := newSite(t)
	s.call("u1", "PUT", capturePath, obj{}, 503) // 還沒開放
	s.configure(0, obj{"apiKey": "k"}, 200)
	config, _ := s.call("u1", "GET", capturePath, nil, 200)
	if config["available"] != true || config["origin"] != "https://recognizer.example.test" || config["model"] != "test-model" {
		t.Errorf("設定得到 %v", config)
	}
	for _, body := range []any{obj{}, obj{"revision": "old"}, obj{"revision": 1}, []int{1}} {
		if got, _ := s.call("u1", "PUT", capturePath, body, 409); got["code"] != "consent_required" {
			t.Errorf("%v 得到 %v", body, got)
		}
	}
	agreed := obj{"revision": config["revision"]}
	s.call("u1", "PUT", capturePath, agreed, 403)
	s.call("u1", "PUT", capturePath, agreed, 403, "X-AssetPilot-Device-Id", "another")
	if w := s.Do("u1", "PUT", capturePath, `"`+strings.Repeat("x", 1024)+`"`); w.Code != 413 {
		t.Errorf("內容太大得到 %d", w.Code)
	}
	old, bearer := s.consent(), s.consent()

	parse := func(headers []string, body any, status int) (obj, *httptest.ResponseRecorder) {
		t.Helper()
		out, w := s.call("", "POST", parsePath, body, status, headers...)
		if w.Header().Get("Cache-Control") != "no-store" {
			t.Error("回應可以被快取")
		}
		return out, w
	}
	parse(old, notification(), 401) // 重新同意之後，前一個憑證失效
	parse(nil, notification(), 401)
	parse([]string{"Authorization", "Bearer ap_notice_" + strings.Repeat("a", 43)}, notification(), 401)
	if w := s.Do("u1", "POST", parsePath, encoded(t, notification())); w.Code != 401 {
		t.Errorf("用登入 Cookie 呼叫得到 %d", w.Code)
	}
	parse(bearer, obj{}, 400)
	parse(bearer, obj{"x": strings.Repeat("x", 8192)}, 413)
	if w := s.Do("", "POST", parsePath, "{", bearer...); w.Code != 400 {
		t.Errorf("壞掉的 JSON 得到 %d", w.Code)
	}
	stop := notification()
	stop["body"] = "刷卡驗證碼 567891"
	if got, _ := parse(bearer, stop, 200); encoded(t, got) != `{"outcome":"ignored"}` {
		t.Errorf("驗證碼得到 %v", got)
	}
	if len(s.sent) != 0 {
		t.Fatalf("不該送出的內容送出去了：%v", s.sent)
	}

	got, _ := parse(bearer, notification(), 200)
	if encoded(t, got) != `{"draft":{"amount":"75","currency":"TWD","date":null,"merchant":"測試商店","occurredAt":null},"outcome":"needs_review"}` {
		t.Errorf("辨識得到 %v", got)
	}
	if len(s.sent) != 1 || !strings.HasPrefix(s.sent[0], "https://recognizer.example.test/v1/chat/completions Bearer k {") || strings.Contains(s.sent[0], "5678") {
		t.Errorf("送出 %v", s.sent)
	}
	if n := testdb.One[int](t, s.db, "SELECT count(*) FROM transactions"); n != 0 {
		t.Error("辨識不可以寫入交易")
	}

	// 換了模型就要重新同意，在那之前一筆都不送。
	s.configure(1, obj{"model": "new-model"}, 200)
	if got, _ := parse(bearer, notification(), 409); got["code"] != "consent_required" {
		t.Errorf("得到 %v", got)
	}
	bearer = s.consent()
	s.configure(2, obj{"model": "new-model", "enabled": false}, 200)
	if got, w := parse(bearer, notification(), 503); got["code"] != "provider_unavailable" || w.Header().Get("Retry-After") != "300" {
		t.Errorf("停用後得到 %v %v", got, w.Header())
	}
	s.configure(3, obj{"model": "new-model"}, 200)
	for sql, undo := range map[string]string{
		"UPDATE users SET token_version = 1 WHERE id = 'u1'":              "UPDATE users SET token_version = 0 WHERE id = 'u1'",
		"UPDATE users SET is_active = 0 WHERE id = 'u1'":                  "UPDATE users SET is_active = 1 WHERE id = 'u1'",
		"UPDATE login_sessions SET revoked_at = 1 WHERE user_id = 'u1'":   "UPDATE login_sessions SET revoked_at = 0 WHERE user_id = 'u1'",
		"UPDATE login_sessions SET expires_at = 1 WHERE user_id = 'u1'":   "UPDATE login_sessions SET expires_at = 0 WHERE user_id = 'u1'",
		"UPDATE login_sessions SET last_seen_at = 1 WHERE user_id = 'u1'": "UPDATE login_sessions SET last_seen_at = 0 WHERE user_id = 'u1'", // 閒置太久
	} {
		testdb.Exec(t, s.db, sql)
		parse(bearer, notification(), 401)
		testdb.Exec(t, s.db, undo)
	}
	parse(bearer, notification(), 200)
	for range 2 {
		s.Want("u1", "DELETE", capturePath, "", 200, `{"success":true}`)
	}
	parse(bearer, notification(), 401)
}

// 登入在發憑證的那一刻被撤銷，不可以拿到新的憑證。
func TestRevokedLoginCannotEnable(t *testing.T) {
	s := newSite(t)
	s.configure(0, obj{"apiKey": "k"}, 200)
	config, _ := s.call("u1", "GET", capturePath, nil, 200)
	for _, sql := range []string{"UPDATE login_sessions SET revoked_at = 1 WHERE user_id = 'u1'", "UPDATE login_sessions SET revoked_at = 0; UPDATE users SET token_version = 1 WHERE id = 'u1'"} {
		for part := range strings.SplitSeq(sql, "; ") {
			testdb.Exec(t, s.db, part)
		}
		s.call("u1", "PUT", capturePath, obj{"revision": config["revision"]}, 403, "X-AssetPilot-Device-Id", "phone")
	}
	if n := testdb.One[int](t, s.db, "SELECT count(*) FROM notification_capture_grants"); n != 0 {
		t.Errorf("發出了 %d 張憑證", n)
	}
}

// 查網域要一點時間。送出前設定、同意或登入改變了，就不能再送。
func TestNothingIsSentAfterChanges(t *testing.T) {
	for sql, want := range map[string]struct {
		status      int
		code, retry string
	}{
		"DELETE FROM notification_capture_grants":              {401, "capture_unauthorized", ""},
		"UPDATE notification_ai_settings SET revision = 'new'": {409, "consent_required", ""},
		"UPDATE notification_ai_settings SET enabled = 0":      {503, "provider_unavailable", "60"},
		"UPDATE notification_ai_settings SET version = 9":      {503, "provider_unavailable", "60"},
	} {
		s := newSite(t)
		s.configure(0, obj{"apiKey": "k"}, 200)
		bearer := s.consent()
		s.onDNS = func() { testdb.Exec(t, s.db, sql) }
		got, w := s.call("", "POST", parsePath, notification(), want.status, bearer...)
		if got["code"] != want.code || w.Header().Get("Retry-After") != want.retry || len(s.sent) != 0 {
			t.Errorf("%s 之後得到 %v %v，送出 %d 筆", sql, got, w.Header(), len(s.sent))
		}
	}
	s := newSite(t)
	s.configure(0, obj{"apiKey": "k"}, 200)
	s.onDNS = func() { testdb.Exec(t, s.db, "UPDATE notification_ai_settings SET version = 9") }
	s.call("admin", "POST", adminPath, nil, 409)
	if len(s.sent) != 0 {
		t.Error("設定改變後仍送出測試")
	}
}

func TestProviderFailures(t *testing.T) {
	type failure struct {
		change  func(*site)
		message providerError
		status  int
		retry   string
	}
	for name, c := range map[string]failure{
		"查不到主機":   {func(s *site) { s.addrs = nil }, errNetwork, 503, "60"},
		"內部位址":    {func(s *site) { s.addrs = append(s.addrs, netip.MustParseAddr("10.0.0.1")) }, errAddress, 503, "60"},
		"連線中斷":    {func(s *site) { s.status = 0 }, errNetwork, 503, "60"},
		"轉址":      {func(s *site) { s.status = 307 }, errRedirect, 503, "60"},
		"金鑰錯誤":    {func(s *site) { s.status = 401 }, errCredentials, 503, "60"},
		"沒有權限":    {func(s *site) { s.status = 403 }, errCredentials, 503, "60"},
		"用量限制":    {func(s *site) { s.status = 429 }, errLimited, 429, "120"},
		"服務故障":    {func(s *site) { s.status = 500 }, errUpstream, 503, "60"},
		"升級協定":    {func(s *site) { s.status = 101 }, errResponse, 503, "60"},
		"不是 JSON": {func(s *site) { s.reply = "<html>" }, errResponse, 503, "60"},
		"沒有內容":    {func(s *site) { s.reply = "{}" }, errResponse, 503, "60"},
		"回應太大":    {func(s *site) { s.reply = bought + strings.Repeat(" ", maxCompletion) }, errResponse, 503, "60"},
	} {
		s := newSite(t)
		s.configure(0, obj{"apiKey": "k"}, 200)
		bearer := s.consent()
		s.Want("admin", "POST", adminPath, "", 200, `{"success":true}`)
		c.change(s)
		if got, _ := s.call("admin", "POST", adminPath, nil, 502); got["error"] != testMessages[c.message] {
			t.Errorf("%s：管理員看到 %v", name, got)
		}
		_, w := s.call("", "POST", parsePath, notification(), c.status, bearer...)
		if got := w.Header().Get("Retry-After"); got != c.retry {
			t.Errorf("%s：請 App 等 %q 秒，應為 %s", name, got, c.retry)
		}
	}
	s := newSite(t)
	s.configure(0, obj{"apiKey": "k"}, 200)
	s.reply = completion(obj{"kind": "purchase", "amount": "76", "currency": "TWD"}) // 連得上，但答案不對
	s.call("admin", "POST", adminPath, nil, 502)
}

func TestLimits(t *testing.T) {
	s := newSite(t)
	s.configure(0, obj{"apiKey": "k"}, 200)
	bearer := s.consent()
	for range 5 {
		s.call("admin", "POST", adminPath, nil, 200)
	}
	s.call("admin", "POST", adminPath, nil, 429)
	for range 12 {
		s.call("", "POST", parsePath, notification(), 200, bearer...)
	}
	if got, w := s.call("", "POST", parsePath, notification(), 429, bearer...); got["code"] != "limited" || w.Header().Get("Retry-After") != "60" {
		t.Errorf("超過次數得到 %v %v", got, w.Header())
	}
}

// 20 個管理員同時儲存，只有一個成功，其他人要重新載入。
//
// 沒有不上鎖的對照組：版本檢查和寫入在同一句 SQL，沒有另外上鎖。
func TestSettingsAreSavedOnce(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	testdb.User(t, db, "admin")
	s := open(t, db)
	testdb.Warm(t, db, testdb.Workers)
	for version := range 2 { // 第一次是新增，第二次是修改
		responses := testdb.Contend(t, db, s, func(int) *http.Request {
			return s.Request("admin", "PUT", adminPath, encoded(t, obj{"version": version, "endpoint": endpoint, "model": "m", "enabled": true, "apiKey": "k"}))
		})
		if got := testdb.Statuses(responses); got[200] != 1 || got[409] != testdb.Workers-1 {
			t.Errorf("第 %d 版的狀態碼是 %v", version, got)
		}
	}
}
