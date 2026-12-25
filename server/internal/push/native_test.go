package push

import (
	"bytes"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 測試用的金鑰，每次執行都重新產生。
var (
	googleKey = func() *rsa.PrivateKey {
		key, err := rsa.GenerateKey(rand.Reader, 2048)
		if err != nil {
			panic(err)
		}
		return key
	}()
	appleKey = func() *ecdsa.PrivateKey {
		key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
		if err != nil {
			panic(err)
		}
		return key
	}()
)

func pkcs8(key any) string {
	der, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		panic(err)
	}
	return string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der}))
}

func account(project string) string {
	b, _ := json.Marshal(map[string]string{"type": "service_account", "project_id": project, "client_email": "push@example.test", "private_key": pkcs8(googleKey)})
	return string(b)
}

const (
	fid1   = "cT8x_firebase-installation1"
	fid2   = "cT8x_firebase-installation2"
	apiKey = "test-api-key-not-a-real-one"
	appID  = "1:1234567890:android:0123456789abcdef"
)

var iphone = strings.Repeat("0a", 32)

func phoneEnv() map[string]string {
	return map[string]string{
		"FCM_SERVICE_ACCOUNT": account("asset-test"), "FCM_APP_ID": appID, "FCM_API_KEY": apiKey,
		"APNS_KEY": strings.ReplaceAll(pkcs8(appleKey), "\n", `\n`), "APNS_KEY_ID": "ABCDE12345", "APNS_TEAM_ID": "TEAM123456",
	}
}

// gateway 是 Google 與 Apple 的替身。answer 決定某個請求的回應，nil 或回傳 0 代表收下。
type gateway struct {
	t      *testing.T
	mu     sync.Mutex
	calls  []call
	tokens int // 換過幾次 Google 的存取權杖
	answer func(call) (status int, body string)
	header http.Header
	down   bool
}

type call struct {
	host, path string
	header     http.Header
	body       string
}

const googleLogin = "oauth2.googleapis.com"

func (g *gateway) RoundTrip(r *http.Request) (*http.Response, error) {
	b, err := io.ReadAll(r.Body)
	if err != nil {
		return nil, err
	}
	g.mu.Lock()
	defer g.mu.Unlock()
	if g.down {
		return nil, fmt.Errorf("dial %s: connection refused", r.URL)
	}
	status, body := 200, "{}"
	c := call{r.URL.Host, r.URL.Path, r.Header, string(b)}
	if c.host == googleLogin {
		g.tokens++
		body = fmt.Sprintf(`{"access_token":"google-%d","expires_in":3600}`, g.tokens)
		g.verifyAssertion(c.body)
	} else {
		g.calls = append(g.calls, c)
		if g.answer != nil {
			if s, text := g.answer(c); s != 0 {
				status, body = s, text
			}
		}
	}
	return &http.Response{StatusCode: status, Header: g.header.Clone(), Body: io.NopCloser(strings.NewReader(body)), Request: r}, nil
}

func (g *gateway) verifyAssertion(form string) {
	v, _ := url.ParseQuery(form)
	claims := jwt.MapClaims{}
	_, err := jwt.ParseWithClaims(v.Get("assertion"), claims, func(*jwt.Token) (any, error) { return &googleKey.PublicKey, nil },
		jwt.WithValidMethods([]string{"RS256"}), jwt.WithTimeFunc(func() time.Time { return noon }))
	if err != nil || v.Get("grant_type") != "urn:ietf:params:oauth:grant-type:jwt-bearer" || claims["iss"] != "push@example.test" ||
		claims["scope"] != fcmScope || claims["aud"] != googleToken {
		g.t.Errorf("換權杖的內容不對：%v %v", err, claims)
	}
}

// take 取出並清空收到的請求。
func (g *gateway) take() []call {
	g.mu.Lock()
	defer g.mu.Unlock()
	out := g.calls
	g.calls = nil
	return out
}

func (g *gateway) reply(status int, body string) {
	g.answer = func(call) (int, string) { return status, body }
}

// phoneService 是設定好手機推播的服務。等待不會真的發生，只記下等多久。
func phoneService(t *testing.T, db *store.Store, env map[string]string) (*Service, *gateway, *[]time.Duration) {
	t.Helper()
	g, waits := &gateway{t: t, header: http.Header{}}, &[]time.Duration{}
	d := deps(db, env)
	d.HTTP = &http.Client{Transport: g}
	s := simulated(New(d), &service{})
	s.pause = func(_ context.Context, w time.Duration) { *waits = append(*waits, w) }
	return s, g, waits
}

func signIn(t *testing.T, db *store.Store, user, session string) auth.Identity {
	t.Helper()
	testdb.Exec(t, db, `INSERT INTO login_sessions (id, user_id, token_hash, device_name, ip_address, login_at, revoked_at) VALUES ($1, $2, '', '', '', 1, 0) ON CONFLICT DO NOTHING`, session, user)
	return auth.Identity{ActorID: user, OwnerID: user, SessionID: session}
}

func enroll(t *testing.T, s *Service, id auth.Identity, platform, token string) {
	t.Helper()
	if err := s.register(t.Context(), id, platform, token); err != nil {
		t.Fatal(err)
	}
}

func enrolled(t *testing.T, db *store.Store) string {
	t.Helper()
	return testdb.One[string](t, db, "SELECT COALESCE(string_agg(user_id || ':' || session_id || ':' || platform || ':' || left(token, 27), ' ' ORDER BY token), '') FROM push_devices")
}

// 同一則通知送到 Android 與 iPhone，內容不帶識別碼與金額，憑證與標頭符合 Google 和 Apple 的規定。
func TestPhonesReceiveEvents(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s, g, _ := phoneService(t, db, phoneEnv())
	enroll(t, s, signIn(t, db, "u1", "a"), android, fid1)
	testdb.Exec(t, db, "UPDATE push_devices SET created_at = 1") // 固定順序
	enroll(t, s, signIn(t, db, "u1", "b"), ios, iphone)
	event := billDueEvent("secret-account-id", "2026-12-22")
	if out := send(t, s, "u1", event); out.status != statusCompleted || out.delivered != 2 {
		t.Fatalf("結果 %+v", out)
	}
	calls := g.take()
	if len(calls) != 2 {
		t.Fatalf("送出 %d 次", len(calls))
	}
	for _, c := range calls {
		if strings.Contains(c.body, "secret-account-id") || !strings.Contains(c.body, "信用卡今天結帳") {
			t.Errorf("內容 %s", c.body)
		}
	}
	google, apple := calls[0], calls[1]
	var sent struct {
		Message struct {
			FID     string            `json:"fid"`
			Data    map[string]string `json:"data"`
			Android map[string]string `json:"android"`
		} `json:"message"`
	}
	if err := json.Unmarshal([]byte(google.body), &sent); err != nil {
		t.Fatal(err)
	}
	m := sent.Message
	if google.path != "/v1/projects/asset-test/messages:send" || google.header.Get("Authorization") != "Bearer google-1" || m.FID != fid1 ||
		m.Android["priority"] != "HIGH" || m.Android["ttl"] != "43200s" || m.Data["target"] != "accounts" || m.Data["channel"] != billDue || len(m.Data["tag"]) != 43 {
		t.Errorf("送給 Google 的是 %s %v %s", google.path, google.header, google.body)
	}
	token, err := jwt.Parse(strings.TrimPrefix(apple.header.Get("Authorization"), "bearer "), func(*jwt.Token) (any, error) { return &appleKey.PublicKey, nil },
		jwt.WithValidMethods([]string{"ES256"}), jwt.WithIssuer("TEAM123456"), jwt.WithTimeFunc(func() time.Time { return noon }))
	if err != nil || token.Header["kid"] != "ABCDE12345" {
		t.Errorf("給 Apple 的憑證 %v %v", token, err)
	}
	if apple.host != "api.push.apple.com" || apple.path != "/3/device/"+iphone || apple.header.Get("apns-topic") != defaultTopic ||
		apple.header.Get("apns-push-type") != "alert" || apple.header.Get("apns-priority") != "10" || apple.header.Get("apns-expiration") != fmt.Sprint(noon.Add(12*time.Hour).Unix()) ||
		apple.header.Get("apns-collapse-id") != m.Data["tag"] || !strings.Contains(apple.body, `"target":"accounts"`) {
		t.Errorf("送給 Apple 的是 %s%s %v %s", apple.host, apple.path, apple.header, apple.body)
	}
	// 每則只送一次，權杖不用每次重換。
	if out := send(t, s, "u1", event); out.status != statusDuplicate || len(g.take()) != 0 {
		t.Errorf("重送的結果 %+v", out)
	}
	if send(t, s, "u1", budgetEvent("b", "2026-12")); g.tokens != 1 || !strings.Contains(g.take()[0].body, `"target":"budget"`) {
		t.Errorf("換了 %d 次權杖", g.tokens)
	}
}

// 手機跟著登入走。登出、換人登入、復原帳號之後，原本的人不會再送到那支手機。
func TestPhoneFollowsLogin(t *testing.T) {
	db := testdb.New(t)
	for _, u := range []string{"u1", "u2"} {
		testdb.User(t, db, u)
	}
	s, g, _ := phoneService(t, db, phoneEnv())
	first := signIn(t, db, "u1", "a")
	enroll(t, s, first, android, fid1)
	enroll(t, s, first, android, fid1) // 每次打開 App 都會登記
	old := testdb.One[string](t, db, "SELECT id FROM push_devices")

	enroll(t, s, signIn(t, db, "u2", "b"), android, fid1) // 同一支手機換人
	if got := enrolled(t, db); got != "u2:b:android:"+fid1 {
		t.Fatalf("登記的是 %s", got)
	}
	if testdb.One[string](t, db, "SELECT id FROM push_devices") == old {
		t.Error("換人後識別碼沒有換，送出中的結果會記到新的人身上")
	}
	if out := send(t, s, "u1", dividendEvent("d")); out.status != statusNoSubscription || len(g.take()) != 0 {
		t.Errorf("換人後仍送給原本的人：%+v", out)
	}
	if n := recorded(t, db, dividendEvent("d")); n != 0 {
		t.Errorf("沒有裝置時不該留下紀錄：%d", n)
	}

	// 權杖更新後只留新的。
	second := signIn(t, db, "u2", "b")
	enroll(t, s, second, android, fid2)
	if got := enrolled(t, db); got != "u2:b:android:"+fid2 {
		t.Errorf("更新後是 %s", got)
	}
	// 遠端登出，不用等 App 回報。
	testdb.Exec(t, db, "UPDATE login_sessions SET revoked_at = 5 WHERE id = 'b'")
	if out := send(t, s, "u2", dividendEvent("d")); out.status != statusNoSubscription {
		t.Errorf("登出後的結果 %+v", out)
	}
	if err := s.register(t.Context(), second, android, fid2); err == nil {
		t.Error("登出後還能登記")
	}
	// 登入過期不算登出，太久沒打開 App 才停。掃描時清掉用不到的。
	enroll(t, s, signIn(t, db, "u2", "c"), ios, iphone)
	testdb.Exec(t, db, "UPDATE login_sessions SET expires_at = 5, last_seen_at = 5 WHERE id = 'c'")
	if out := send(t, s, "u2", dividendEvent("e")); out.delivered != 1 {
		t.Errorf("登入過期後的結果 %+v", out)
	}
	if _, err := s.RunAll(t.Context()); err != nil || enrolled(t, db) != "u2:c:ios:"+iphone[:27] {
		t.Errorf("清理後是 %s（%v）", enrolled(t, db), err)
	}
	testdb.Exec(t, db, "UPDATE push_devices SET updated_at = $1", s.staleBefore()-1)
	if out := send(t, s, "u2", dividendEvent("f")); out.status != statusNoSubscription {
		t.Errorf("太久沒打開的結果 %+v", out)
	}
	if _, err := s.RunAll(t.Context()); err != nil || enrolled(t, db) != "" {
		t.Errorf("清理後是 %s（%v）", enrolled(t, db), err)
	}
}

const (
	unregistered = `{"error":{"code":404,"status":"NOT_FOUND","details":[{"@type":"type.googleapis.com/google.firebase.fcm.v1.FcmError","errorCode":"UNREGISTERED"}]}}`
	badArgument  = `{"error":{"code":400,"status":"INVALID_ARGUMENT","details":[{"@type":"type.googleapis.com/google.firebase.fcm.v1.FcmError","errorCode":"INVALID_ARGUMENT"}]}}`
)

// 只有推播服務明確說裝置失效時才刪除。設定錯誤和對方忙碌都不能怪到裝置頭上。
func TestPhoneFailures(t *testing.T) {
	for _, c := range []struct {
		name, platform string
		status         int
		body           string
		left           string // 剩下的裝置的失敗次數，空字串代表刪除
		calls          int
	}{
		{"Android 已移除", android, 404, unregistered, "", 1},
		{"Firebase 專案不存在", android, 404, `{"error":{"code":404,"status":"NOT_FOUND"}}`, "0", 1},
		{"識別碼不對", android, 400, badArgument, "1", 1},
		{"欄位寫錯", android, 400, `{"error":{"status":"INVALID_ARGUMENT","details":[{"@type":"type.googleapis.com/google.rpc.BadRequest"}]}}`, "0", 1},
		{"別的專案", android, 403, `{"error":{"status":"PERMISSION_DENIED","details":[{"errorCode":"SENDER_ID_MISMATCH"}]}}`, "0", 1},
		{"Google 忙碌", android, 503, `<html>`, "0", 2},
		{"iPhone 失效後又登記過", ios, 410, `{"reason":"Unregistered","timestamp":1}`, "1", 1},
		{"iPhone 已移除", ios, 410, fmt.Sprintf(`{"reason":"Unregistered","timestamp":%d}`, noon.Add(time.Hour).UnixMilli()), "", 1},
		{"兩個環境都不認得", ios, 400, `{"reason":"BadDeviceToken"}`, "1", 2},
		{"金鑰不對", ios, 403, `{"reason":"InvalidProviderToken"}`, "0", 1},
		{"Apple 忙碌", ios, 500, `{"reason":"InternalServerError"}`, "0", 2},
	} {
		t.Run(c.name, func(t *testing.T) {
			db := testdb.New(t)
			testdb.User(t, db, "u1")
			s, g, waits := phoneService(t, db, phoneEnv())
			token := map[string]string{android: fid1, ios: iphone}[c.platform]
			enroll(t, s, signIn(t, db, "u1", "a"), c.platform, token)
			g.reply(c.status, c.body)
			out := send(t, s, "u1", dividendEvent("d"))
			if out.status != statusFailed || len(g.take()) != c.calls {
				t.Errorf("結果 %+v", out)
			}
			left := testdb.One[string](t, db, "SELECT COALESCE(max(failure_count::text), '') FROM push_devices")
			if left != c.left {
				t.Errorf("剩下 %q，應為 %q", left, c.left)
			}
			if busy := c.status >= 500; busy != (len(*waits) == 1) || busy && (*waits)[0] != defaultWait {
				t.Errorf("等了 %v", *waits)
			}
			message := testdb.One[string](t, db, "SELECT error_message FROM web_push_send_log")
			if strings.Contains(message, token) || strings.Contains(message, "google-") || (c.left != "" && message == "") {
				t.Errorf("紀錄是 %q", message)
			}
		})
	}
}

func TestPhoneRecovers(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s, g, waits := phoneService(t, db, phoneEnv())
	enroll(t, s, signIn(t, db, "u1", "a"), android, fid1)

	// 存取權杖提早失效時換一次新的。
	g.answer = func(c call) (int, string) {
		if c.header.Get("Authorization") == "Bearer google-1" {
			return 401, `{"error":{"status":"UNAUTHENTICATED"}}`
		}
		return 0, ""
	}
	if out := send(t, s, "u1", dividendEvent("1")); out.delivered != 1 || g.tokens != 2 {
		t.Errorf("換權杖後 %+v，換了 %d 次", out, g.tokens)
	}
	// 忙碌一下就好，第二次送成功。
	busy := true
	g.answer = func(call) (int, string) {
		if busy {
			busy = false
			return 503, ""
		}
		return 0, ""
	}
	g.header.Set("Retry-After", "20")
	if out := send(t, s, "u1", dividendEvent("2")); out.delivered != 1 || len(*waits) != 1 || (*waits)[0] != 20*time.Second {
		t.Errorf("重試後 %+v，等了 %v", out, *waits)
	}
	// 要等太久就放棄這一則。
	g.header.Set("Retry-After", "600")
	g.reply(503, "")
	if out := send(t, s, "u1", dividendEvent("3")); out.status != statusFailed || len(*waits) != 1 {
		t.Errorf("要等十分鐘時 %+v，等了 %v", out, *waits)
	}
	// 斷線時不知道對方有沒有收到，不重送。紀錄裡也不能有網址。
	g.header.Del("Retry-After")
	g.answer, g.down = nil, true
	if out := send(t, s, "u1", dividendEvent("4")); out.status != statusFailed || len(*waits) != 1 || out.reason() != "手機推播連線失敗" {
		t.Errorf("斷線時 %+v，等了 %v", out, *waits)
	}
	g.down = false

	// 連續被拒絕五次就刪除，成功一次就歸零。
	g.reply(400, badArgument)
	for i := range 4 {
		send(t, s, "u1", dividendEvent(fmt.Sprint("r", i)))
	}
	g.answer = nil
	send(t, s, "u1", dividendEvent("ok"))
	if n := testdb.One[int](t, db, "SELECT failure_count FROM push_devices"); n != 0 {
		t.Errorf("成功後失敗次數是 %d", n)
	}
	g.reply(400, badArgument)
	for i := range 5 {
		send(t, s, "u1", dividendEvent(fmt.Sprint("s", i)))
	}
	if got := enrolled(t, db); got != "" {
		t.Errorf("五次之後還有 %s", got)
	}
}

// 用 Xcode 裝的 App 屬於測試環境。App 不必知道，伺服器試過一次就會記住。
func TestAppleSandboxAndExpiredKey(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s, g, _ := phoneService(t, db, phoneEnv())
	enroll(t, s, signIn(t, db, "u1", "a"), ios, iphone)
	g.answer = func(c call) (int, string) {
		if c.host == "api.push.apple.com" {
			return 400, `{"reason":"BadDeviceToken"}`
		}
		return 0, ""
	}
	for i, want := range []int{2, 1} {
		if out := send(t, s, "u1", dividendEvent(fmt.Sprint(i))); out.delivered != 1 || len(g.take()) != want {
			t.Errorf("第 %d 則 %+v", i+1, out)
		}
	}
	first := ""
	g.answer = func(c call) (int, string) {
		if token := c.header.Get("Authorization"); first == "" || first == token {
			first = token
			return 403, `{"reason":"ExpiredProviderToken"}`
		}
		return 0, ""
	}
	if out := send(t, s, "u1", dividendEvent("expired")); out.delivered != 1 || len(g.take()) != 2 {
		t.Errorf("憑證過期後 %+v", out)
	}
}

// 只設定手機、沒有瀏覽器推播的金鑰時，掃描照常進行。兩者都有時，瀏覽器與手機都會收到。
func TestPhonesWithoutBrowserKeys(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	testdb.Exec(t, db, "INSERT INTO web_push_vapid_config (id, public_key, created_at) VALUES (1, 'another-key', 1)")
	s, g, _ := phoneService(t, db, phoneEnv())
	if _, ok := s.configured(t.Context()); ok {
		t.Fatal("測試的前提不成立")
	}
	testdb.Exec(t, db, `INSERT INTO stocks (id, user_id, symbol, name) VALUES ('s', 'u1', '2330', '台積電')`)
	testdb.Exec(t, db, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend) VALUES ('d', 'u1', 's', '2026-12-22', 10)`)
	enroll(t, s, signIn(t, db, "u1", "a"), android, fid1)
	if n, err := s.RunAll(t.Context()); err != nil || n != 1 || len(g.take()) != 1 {
		t.Errorf("掃描 %d 人（%v）", n, err)
	}

	testdb.Exec(t, db, "DELETE FROM web_push_vapid_config")
	both, g, _ := phoneService(t, db, phoneEnv())
	browser := &service{}
	simulated(both, browser)
	subscribe(t, both, "u1", device1("browser"))
	if out := send(t, both, "u1", dividendEvent("both")); out.delivered != 2 || browser.count() != 1 || len(g.take()) != 1 {
		t.Errorf("兩種都有時 %+v", out)
	}
	browser.reply(500, nil)
	if out := send(t, both, "u1", dividendEvent("one")); out.status != statusCompleted || out.failed != 1 {
		t.Errorf("只有手機收到時 %+v", out)
	}
}

func TestDeviceEndpoints(t *testing.T) {
	db := testdb.New(t)
	for _, u := range []string{"u1", "u2"} {
		testdb.User(t, db, u)
	}
	s, g, _ := phoneService(t, db, phoneEnv())
	do := func(s *Service, user, method, path, body string) *httptest.ResponseRecorder {
		rt, h := httpapi.NewRouter("push", http.NotFoundHandler()), handlers{s.d, s}
		for pattern, handler := range map[string]func(*http.Request, auth.Identity) (*httpapi.Response, error){
			"GET /api/push/device": h.device, "PUT /api/push/device": h.registerDevice, "DELETE /api/push/device": h.removeDevice, "POST /api/push/device/test": h.testDevice,
		} {
			rt.API("push", pattern, s.d.Access.User(handler))
		}
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		r.Header.Set("Cookie", "authToken="+user)
		w := httptest.NewRecorder()
		rt.ServeHTTP(w, r)
		return w
	}
	want := func(w *httptest.ResponseRecorder, status int, body string) {
		t.Helper()
		if got := strings.TrimSpace(w.Body.String()); w.Code != status || got != body {
			t.Errorf("得到 %d %s\n應為 %d %s", w.Code, got, status, body)
		}
	}
	const settings = `{"android":true,"ios":true,"firebase":{"projectId":"asset-test","appId":"` + appID + `","apiKey":"` + apiKey + `","senderId":"1234567890"},"registered":%t}`
	const path, body = "/api/push/device", `{"platform":"android","token":"` + fid1 + `"}`
	w := do(s, "u1", "GET", path, "")
	want(w, 200, fmt.Sprintf(settings, false))
	if w.Header().Get("Cache-Control") != "no-store" {
		t.Error("回應可能被快取")
	}
	want(do(s, "u1", "POST", path+"/test", ""), 409, `{"error":"這支手機還沒有打開通知","code":"NoSubscription"}`)
	for _, bad := range []string{
		``, `{}`, `{"platform":"windows","token":"` + fid1 + `"}`, `{"platform":"android","token":"short"}`, `{"platform":"android","token":["a"]}`,
		`{"platform":"android","token":"` + strings.Repeat("a", 513) + `"}`, `{"platform":"ios","token":"` + iphone + `/../x"}`, `{"platform":"ios","token":"` + fid1 + `"}`,
	} {
		if w := do(s, "u1", "PUT", path, bad); w.Code != 400 {
			t.Errorf("%.60s 得到 %d %s", bad, w.Code, w.Body)
		}
	}
	want(do(s, "u1", "PUT", path, body), 200, `{"ok":true}`)
	want(do(s, "u1", "GET", path, ""), 200, fmt.Sprintf(settings, true))
	want(do(s, "u2", "GET", path, ""), 200, fmt.Sprintf(settings, false)) // 別人看不到
	want(do(s, "u1", "POST", path+"/test", ""), 200, `{"ok":true}`)
	if calls := g.take(); len(calls) != 1 || !strings.Contains(calls[0].body, `"target":"notifications"`) {
		t.Errorf("測試通知送出 %v", calls)
	}
	g.reply(403, `{"error":{"status":"PERMISSION_DENIED"}}`)
	want(do(s, "u1", "POST", path+"/test", ""), 502, `{"error":"手機推播的設定有問題：FCM PERMISSION_DENIED","code":"PushFailed"}`)
	want(do(s, "u2", "DELETE", path, ""), 200, `{"ok":true,"removed":0}`)
	want(do(s, "u1", "DELETE", path, ""), 200, `{"ok":true,"removed":1}`)
	want(do(s, "u1", "PUT", path, `{"platform":"ios","token":"`+strings.ToUpper(iphone)+`"}`), 200, `{"ok":true}`)
	if got := testdb.One[string](t, db, "SELECT token FROM push_devices"); got != iphone {
		t.Errorf("存成 %s", got)
	}

	plain, _, _ := phoneService(t, db, nil)
	want(do(plain, "u2", "GET", path, ""), 200, `{"android":false,"ios":false,"firebase":null,"registered":false}`)
	want(do(plain, "u2", "PUT", path, body), 409, `{"error":"這個網站沒有開放手機通知","code":"PushUnavailable"}`)
}

// 很多人同時用同一個權杖登記，最後只能有一個人擁有。一個人最多留二十支。
func TestRegisterTogether(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	s, _, _ := phoneService(t, db, phoneEnv())
	people := make([]auth.Identity, testdb.Workers)
	for i := range people {
		user := fmt.Sprint("p", i)
		testdb.User(t, db, user)
		people[i] = signIn(t, db, user, "session-"+user)
	}
	errs := make([]error, testdb.Workers)
	testdb.Together(testdb.Workers, func(i int) { errs[i] = s.register(t.Context(), people[i], android, fid1) })
	for _, err := range errs {
		if err != nil {
			t.Error(err)
		}
	}
	if n := testdb.One[int](t, db, "SELECT count(*) FROM push_devices"); n != 1 {
		t.Errorf("有 %d 個人擁有同一支手機", n)
	}
	testdb.User(t, db, "many")
	for i := range maxDevices + 3 {
		enroll(t, s, signIn(t, db, "many", fmt.Sprint("m", i)), android, fmt.Sprintf("installation-%02d", i))
	}
	if n := testdb.One[int](t, db, "SELECT count(*) FROM push_devices WHERE user_id = 'many'"); n != maxDevices {
		t.Errorf("留下 %d 支", n)
	}
}

// 設定寫錯時只停用那一個平台，錯誤訊息要說得出改哪裡，也不能帶出金鑰。
func TestPhoneSettings(t *testing.T) {
	for _, c := range []struct{ name, key, value string }{
		{"不是 JSON", "FCM_SERVICE_ACCOUNT", "synthetic-secret"},
		{"缺私鑰", "FCM_SERVICE_ACCOUNT", `{"project_id":"asset-test","client_email":"a@b.c","private_key":"synthetic-secret"}`},
		{"專案代號夾帶路徑", "FCM_SERVICE_ACCOUNT", account("a/../../b")},
		{"只設定一半", "FCM_APP_ID", ""},
		{"填成 iOS 的 App ID", "FCM_APP_ID", "1:123:ios:abc"},
		{"缺 API Key", "FCM_API_KEY", ""},
		{"不是 p8", "APNS_KEY", "synthetic-secret"},
		{"Key ID 不對", "APNS_KEY_ID", "abc"},
		{"Bundle ID 不對", "APNS_TOPIC", "com example"},
	} {
		env := phoneEnv()
		env[c.key] = c.value
		var logs bytes.Buffer
		d := deps(nil, env)
		d.Log = slog.New(slog.NewTextHandler(&logs, nil))
		s, broken := New(d), strings.HasPrefix(c.key, "FCM")
		if (s.fcm == nil) != broken || (s.apns == nil) == broken {
			t.Errorf("%s：fcm %v，apns %v", c.name, s.fcm != nil, s.apns != nil)
		}
		if text := logs.String(); !strings.Contains(text, c.key) || strings.Contains(text, "synthetic-secret") {
			t.Errorf("%s 的紀錄是 %s", c.name, text)
		}
	}
	env := phoneEnv()
	env["FCM_SERVICE_ACCOUNT"] = base64.StdEncoding.EncodeToString([]byte(env["FCM_SERVICE_ACCOUNT"]))
	if s := New(deps(nil, env)); s.fcm == nil || s.fcm.client.ProjectID != "asset-test" {
		t.Error("應該接受 Base64")
	}
	if s := New(deps(nil, nil)); len(s.phones()) != 0 {
		t.Error("沒有設定時不該啟用")
	}
}
