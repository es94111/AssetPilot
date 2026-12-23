package auth_test

import (
	"bytes"
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type nodeRequest struct {
	Guard   string            `json:"guard"`
	Method  string            `json:"method"`
	Headers map[string]string `json:"headers"`
}

type nodeSession struct {
	UserID       string            `json:"userId"`
	TokenVersion int64             `json:"tokenVersion"`
	Headers      map[string]string `json:"headers"`
}

type nodeUser struct {
	ID      string `json:"id"`
	Email   string `json:"email"`
	IsAdmin int    `json:"is_admin"`
}

type nodeAudit struct {
	User          *nodeUser         `json:"user"`
	Email         string            `json:"email"`
	Method        string            `json:"method"`
	IsSuccess     bool              `json:"isSuccess"`
	FailureReason string            `json:"failureReason"`
	Headers       map[string]string `json:"headers"`
}

type nodeInput struct {
	Now      int64          `json:"now"`
	Pure     map[string]any `json:"pure"`
	Requests []nodeRequest  `json:"requests"`
	Sessions []nodeSession  `json:"sessions"`
	Audits   []nodeAudit    `json:"audits"`
	AnyAge   []string       `json:"anyAge"`
}

type nodeOutput struct {
	Pure     map[string][]any `json:"pure"`
	Requests []struct {
		Status  int            `json:"status"`
		Body    map[string]any `json:"body"`
		Cookies []string       `json:"cookies"`
	} `json:"requests"`
	Sessions []struct {
		Token   string         `json:"token"`
		Cookies []string       `json:"cookies"`
		Row     map[string]any `json:"row"`
	} `json:"sessions"`
	Audits []struct {
		Record  map[string]any `json:"record"`
		Audit   map[string]any `json:"audit"`
		Attempt map[string]any `json:"attempt"`
	} `json:"audits"`
	AnyAge  []string `json:"anyAge"`
	Fetched []string `json:"fetched"`
	JWTKid  string   `json:"jwtKid"`
}

// runNode 讓現行 Node 程式處理同一批輸入，連到同一個測試資料庫。
func runNode(t *testing.T, db *store.Store, env map[string]string, in nodeInput) nodeOutput {
	t.Helper()
	payload, err := json.Marshal(in)
	if err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	result := filepath.Join(dir, "out.json")
	cmd := exec.CommandContext(t.Context(), "node", "--experimental-transform-types", "--import", "./tests/setup/register.mjs", "server/testdata/auth-reference.mjs", result)
	cmd.Dir = "../../.." // Node 的資料庫執行緒從專案根目錄載入
	cmd.Stdin = bytes.NewReader(payload)
	var output bytes.Buffer
	cmd.Stdout, cmd.Stderr = &output, &output
	cmd.Env = []string{"PATH=" + os.Getenv("PATH"), "TZ=UTC", "ENV_PATH=" + filepath.Join(dir, ".env"), "DATABASE_URL=" + db.Pool.Config().ConnString(),
		"API_TOKEN_ENCRYPTION_KEY=" + strings.Repeat("0", 64),
		"ASSETPILOT_GO_JOBS=recurring,invoice-match,stock-recurring,stock-price,webhook,push,audit-prune,reports,restic,keyring"}
	for k, v := range baseEnv(env) {
		cmd.Env = append(cmd.Env, k+"="+v)
	}
	if err := cmd.Run(); err != nil {
		t.Fatalf("Node 執行失敗：%v\n%s", err, output.String())
	}
	b, err := os.ReadFile(result)
	if err != nil {
		t.Fatal(err)
	}
	var out nodeOutput
	if err := json.Unmarshal(b, &out); err != nil {
		t.Fatal(err)
	}
	return out
}

// plain 轉成和 JSON 相同的型別，才能直接比較。
func plain[T any](t *testing.T, v any) T {
	t.Helper()
	b, err := json.Marshal(v)
	if err != nil {
		t.Fatal(err)
	}
	var out T
	if err := json.Unmarshal(b, &out); err != nil {
		t.Fatal(err)
	}
	return out
}

// attributes 列出 Cookie 的所有屬性。屬性的順序和大小寫不影響瀏覽器，登入憑證另外驗證。
func attributes(t *testing.T, lines []string) []string {
	t.Helper()
	out := []string{}
	for _, line := range lines {
		c, err := http.ParseSetCookie(line)
		if err != nil {
			t.Fatal(err)
		}
		out = append(out, fmt.Sprintf("%s 有值=%v path=%s domain=%s expires=%s maxage=%d secure=%v httponly=%v samesite=%d 其他=%v",
			c.Name, c.Value != "", c.Path, c.Domain, c.RawExpires, c.MaxAge, c.Secure, c.HttpOnly, c.SameSite, c.Unparsed))
	}
	return out
}

func rowOf(t *testing.T, db *store.Store, sql string, args ...any) map[string]any {
	t.Helper()
	rows, err := db.Pool.Query(t.Context(), sql, args...)
	if err != nil {
		t.Fatal(err)
	}
	m, err := pgx.CollectExactlyOneRow(rows, store.RowMap)
	if err != nil {
		t.Fatal(err)
	}
	return plain[map[string]any](t, m)
}

func drop(m map[string]any, keys ...string) map[string]any {
	for _, k := range keys {
		delete(m, k)
	}
	return m
}

func same(t *testing.T, name string, got, want any) {
	t.Helper()
	if !reflect.DeepEqual(got, want) {
		t.Errorf("%s\nGo   %v\nNode %v", name, got, want)
	}
}

// 兩邊共用同一個資料庫：Node 簽發的登入由 Go 驗證，Go 建立的由 Node 驗證，
// 每個請求的狀態碼、內容與 Set-Cookie 都要相同。金鑰環啟用前後各跑一次。
func TestNodeInterop(t *testing.T) {
	root := "Kioq" + strings.Repeat("Kioq", 9) + "Kio=" // 32 個 *，只用於測試
	for name, env := range map[string]map[string]string{
		"金鑰環未啟用": {},
		"金鑰環已啟用": {"KEYRING_ENABLE": "true", "KEYRING_ROOT_KEK": root},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			interop(t, env)
		})
	}
}

func interop(t *testing.T, env map[string]string) {
	db := testdb.New(t)
	testdb.Exec(t, db, `INSERT INTO users (id, email, password_hash, display_name, is_admin, admin_role, is_active, token_version, timezone, theme_mode) VALUES
		('normal', 'n@example.test', 'x', '一般', 0, 'super', 1, 2, 'Europe/London', 'light'),
		('blank', 'b@example.test', 'x', '', NULL, NULL, 1, NULL, NULL, ''),
		('super', 's@example.test', 'x', 's', 1, '', 1, 0, 'Asia/Taipei', 'dark'),
		('reader', 'r@example.test', 'x', 'r', 1, 'ReadOnly', 1, 0, 'Asia/Taipei', 'dark'),
		('spaced', 'p@example.test', 'x', 'p', 1, ' readonly ', 1, 0, 'Asia/Taipei', 'dark'),
		('disabled', 'd@example.test', 'x', 'd', 0, '', 0, 0, 'Asia/Taipei', 'dark'),
		('unknown', 'u@example.test', 'x', 'u', 0, '', NULL, 0, 'Asia/Taipei', 'dark'),
		('bumped', 'v@example.test', 'x', 'v', 0, '', 1, 9, 'Asia/Taipei', 'dark')`)
	testdb.Exec(t, db, "UPDATE system_settings SET admin_ip_allowlist = '203.0.113.9' WHERE id = 1")

	browser := map[string]string{"user-agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/120.0.0.0 Safari/537.36", "x-forwarded-for": "198.51.100.1, 203.0.113.9"}
	app := map[string]string{"user-agent": " AssetPilotApp (iOS) ", "x-assetpilot-device-id": appID, "x-forwarded-for": "::ffff:203.0.113.9"}
	in := nodeInput{Now: start.UnixMilli()}
	versions := map[string]int64{"normal": 2, "blank": 0, "super": 0, "reader": 0, "spaced": 0, "disabled": 0, "unknown": 0, "bumped": 8, "ghost": 0}
	users := []string{"normal", "blank", "super", "reader", "spaced", "disabled", "unknown", "bumped", "ghost"}
	for i, u := range users {
		in.Sessions = append(in.Sessions, nodeSession{u, versions[u], []map[string]string{browser, app}[i%2]})
	}
	first := runNode(t, db, env, in)

	var keys keyring.Ring = keyring.Static{}
	if len(env) > 0 {
		if first.JWTKid == "" {
			t.Fatal("Node 沒有啟用金鑰環")
		}
		key := []keyring.Key{{KID: first.JWTKid, Secret: []byte(testSecret)}}
		keys = keyring.Static{Keys: map[keyring.Purpose][]keyring.Key{keyring.PurposeJWT: key}, LegacyKeys: map[keyring.Purpose][]keyring.Key{keyring.PurposeJWT: key}}
	}
	f := setup(t, db, env, func(o *auth.Options) { o.Keys = keys })

	// 同樣的輸入由 Go 建立一次，除了識別碼和雜湊，資料列與 Cookie 都要相同。
	tokens := map[string][]string{}
	for i, u := range users {
		s := f.signIn(t, u, versions[u], in.Sessions[i].Headers)
		n := first.Sessions[i]
		if n.Row["token_hash"] != auth.HashToken(n.Token) {
			t.Error("Node 的憑證雜湊和 Go 不同")
		}
		same(t, "登入紀錄 "+u, drop(rowOf(t, db, "SELECT * FROM login_sessions WHERE id = $1", s.ID), "id", "token_hash"), drop(n.Row, "id", "token_hash"))
		resp := httpapi.Empty(200)
		f.SetCookie(resp, s.Token)
		same(t, "登入 Cookie "+u, attributes(t, []string{resp.Cookies[0].String()}), attributes(t, n.Cookies))
		tokens[u] = []string{s.Token, n.Token}
	}

	var requests []nodeRequest
	add := func(guard, method, cookie string, headers map[string]string) {
		h := map[string]string{"x-forwarded-for": "203.0.113.9", "origin": "https://asset.example.com", "cookie": cookie}
		for k, v := range headers {
			h[k] = v
			if v == "" {
				delete(h, k)
			}
		}
		if h["cookie"] == "" {
			delete(h, "cookie")
		}
		requests = append(requests, nodeRequest{guard, method, h})
	}
	outside := map[string]string{"x-forwarded-for": "203.0.113.9, 192.0.2.1"}
	for _, u := range users {
		for _, token := range tokens[u] {
			cookie := "authToken=" + token
			add("user", "GET", cookie, nil)
			for _, guard := range []string{"admin", "super"} {
				add(guard, "GET", cookie, nil)
				add(guard, "DELETE", cookie, nil)
				add(guard, "POST", cookie, outside)
			}
		}
	}
	good := tokens["normal"][0]
	id := func(token string) string {
		c, err := f.VerifyToken(t.Context(), token)
		if err != nil {
			t.Fatal(err)
		}
		return c.SessionID
	}(good)
	claims := map[string]any{"userId": "normal", "tokenVersion": 2, "sessionId": id, "exp": start.Add(day).Unix()}
	expired := map[string]any{"userId": "normal", "tokenVersion": 2, "sessionId": id, "exp": start.Unix()}
	kid := map[string]any{"kid": first.JWTKid}
	secret := []byte(testSecret)
	forged := []string{
		"nonsense", "a.b.c", good + ".x", good + "%0A", sameSignature(good), good[:len(good)-2],
		forge(t, jwt.SigningMethodNone, jwt.UnsafeAllowNoneSignatureType, nil, claims),
		forge(t, jwt.SigningMethodHS512, secret, nil, claims), forge(t, jwt.SigningMethodHS512, secret, kid, claims),
		forge(t, jwt.SigningMethodHS256, []byte("wrong"), nil, claims), forge(t, jwt.SigningMethodHS256, secret, nil, claims),
		forge(t, jwt.SigningMethodHS256, secret, kid, claims),
		forge(t, jwt.SigningMethodHS256, secret, map[string]any{"kid": "k_missing"}, claims),
		forge(t, jwt.SigningMethodHS256, secret, map[string]any{"kid": 1}, claims), forge(t, jwt.SigningMethodHS256, secret, map[string]any{"kid": nil}, claims),
		forge(t, jwt.SigningMethodHS256, secret, nil, expired), forge(t, jwt.SigningMethodHS256, secret, kid, expired),
	}
	for _, token := range forged {
		add("user", "GET", "authToken="+token, nil)
	}
	for _, cookie := range []string{"", "authToken=", "authToken", "other=1", "authToken=bad; authToken=" + good, "authToken=" + good + "; authToken=bad", "authToken=" + good + "; authToken=%zz", "x=1;   authToken=" + good} {
		add("user", "GET", cookie, nil)
		add("user", "POST", cookie, map[string]string{"origin": "https://evil.example"})
	}
	for _, h := range []map[string]string{
		{"origin": "https://evil.example"}, {"origin": ""}, {"origin": "null"}, {"origin": "", "referer": "https://asset.example.com/a?b"},
		{"origin": "", "referer": "https://evil.example/https://asset.example.com"}, {"origin": "https://ASSET.example.com:443"}, {"origin": "https://asset.example.com:8443"},
		{"origin": "https://asset.example.com, https://evil.example"}, {"origin": "https://asset.example.com@evil.example"}, {"origin": "http://asset.example.com"},
		{"origin": "https://evil.example", "authorization": "Bearer x"}, {"origin": "https://evil.example", "authorization": "bearer x"},
	} {
		for _, m := range []string{"POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"} {
			add("user", m, "authToken="+good, h)
		}
	}
	second := runNode(t, db, env, nodeInput{Now: start.UnixMilli(), Requests: requests, AnyAge: append(forged, good)})

	statuses := map[int]int{}
	for i, q := range requests {
		n := second.Requests[i]
		statuses[n.Status]++
		r := request(q.Method, "", nil)
		r.Header = http.Header{}
		for k, v := range q.Headers {
			r.Header.Set(k, v)
		}
		got := respond(func(r *http.Request) (*httpapi.Response, error) {
			id, err := f.Authenticate(r)
			if err == nil && q.Guard != "user" {
				err = f.CheckAdmin(r, id, q.Guard == "super")
			}
			if err != nil {
				return nil, err
			}
			return httpapi.JSON(200, map[string]any{
				"userId": id.OwnerID, "actorUserId": id.ActorID, "userTimezone": id.Timezone, "email": id.Email, "displayName": id.DisplayName,
				"isAdmin": id.IsAdmin, "adminRole": id.AdminRole, "isSuperAdmin": id.IsSuperAdmin, "themeMode": id.ThemeMode,
				"sessionId": id.SessionID, "sessionTokenVersion": id.TokenVersion,
			})
		}, r)
		what := fmt.Sprintf("第 %d 個請求 %s %s %v", i, q.Guard, q.Method, q.Headers)
		same(t, what+" 狀態碼", got.Status, n.Status)
		same(t, what+" 內容", plain[map[string]any](t, json.RawMessage(got.Body)), n.Body)
		same(t, what+" Cookie", attributes(t, got.Cookies), attributes(t, n.Cookies))
	}
	if statuses[200] < 20 || statuses[401] < 20 || statuses[403] < 20 {
		t.Errorf("案例不足，沒有涵蓋各種結果：%v", statuses)
	}
	for i, token := range append(forged, good) {
		got := ""
		if c, err := f.VerifyTokenAnyAge(t.Context(), strings.ReplaceAll(token, "%0A", "\n")); err == nil {
			got = c.SessionID
		}
		if token == good+"%0A" {
			continue // Node 的測試直接收到 %0A 三個字元，兩邊輸入不同
		}
		same(t, fmt.Sprintf("登出用的驗證 %d", i), got, second.AnyAge[i])
	}
}

func TestNodeLoginRecords(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	user := &nodeUser{ID: "u1", Email: " A@Example.test", IsAdmin: 1}
	in := nodeInput{Now: start.UnixMilli(), Audits: []nodeAudit{
		{User: user, Method: "Passkey", IsSuccess: true, FailureReason: "ignored", Headers: map[string]string{"x-forwarded-for": "8.8.4.4", "user-agent": "curl/8"}},
		{User: &nodeUser{ID: "u2", Email: "b@example.test"}, Email: "typed@example.test", FailureReason: " Account_Disabled ", Headers: map[string]string{"cf-ipcountry": " tw ", "x-forwarded-for": "8.8.4.4"}},
		{Email: "c@example.test", Method: "google", Headers: map[string]string{"cf-ipcountry": "XX", "x-forwarded-for": "10.0.0.1", "x-assetpilot-device-id": appID}},
		{Email: "d@example.test", Headers: map[string]string{"cf-ipcountry": "T1", "x-forwarded-for": "2001:db8::5"}},
		{Email: "e@example.test", Headers: map[string]string{"x-forwarded-for": ","}},
	}}
	node := runNode(t, db, map[string]string{"IPINFO_TOKEN": "t/1"}, in)
	testdb.Exec(t, db, "DELETE FROM login_attempt_logs")

	fetched := map[string]bool{}
	f := setup(t, db, map[string]string{"IPINFO_TOKEN": "t/1"}, func(o *auth.Options) {
		o.HTTP = &http.Client{Transport: roundTrip(func(r *http.Request) (*http.Response, error) {
			fetched[r.URL.String()] = true
			return reply(200, `{"country":" jp "}`), nil
		})}
	})
	for i, a := range in.Audits {
		r := request("POST", "", nil)
		r.Header = http.Header{}
		for k, v := range a.Headers {
			r.Header.Set(k, v)
		}
		r.RemoteAddr = "" // Node 的測試沒有連線位址
		var u *auth.LoginUser
		var record *auth.LoginRecord
		if a.User != nil {
			u = &auth.LoginUser{ID: a.User.ID, Email: a.User.Email, IsAdmin: a.User.IsAdmin != 0}
			var err error
			if record, err = f.RecordLogin(t.Context(), r, *u, a.Method); err != nil {
				t.Fatal(err)
			}
			f.Tasks.Wait()
		}
		if err := f.RecordLoginAttempt(t.Context(), r, auth.LoginAttempt{User: u, Email: a.Email, Method: a.Method, Success: a.IsSuccess, FailureReason: a.FailureReason}); err != nil {
			t.Fatal(err)
		}
		f.Tasks.Wait()
		n := node.Audits[i]
		email := auth.NormalizeEmail(a.Email)
		if email == "" {
			email = auth.NormalizeEmail(a.User.Email)
		}
		same(t, fmt.Sprintf("登入嘗試 %d", i), drop(rowOf(t, db, "SELECT * FROM login_attempt_logs WHERE email = $1", email), "id"), drop(n.Attempt, "id"))
		if record == nil {
			continue
		}
		same(t, fmt.Sprintf("登入稽核 %d", i), drop(rowOf(t, db, "SELECT * FROM login_audit_logs WHERE id = $1", record.ID), "id"), drop(n.Audit, "id"))
		same(t, fmt.Sprintf("currentLogin %d", i), drop(plain[map[string]any](t, record), "id"), drop(n.Record, "id"))
	}
	want := map[string]bool{}
	for _, u := range node.Fetched {
		want[u] = true
	}
	same(t, "查詢國家的網址", fetched, want)
}

// 純文字規則直接和 Node 比對。測資涵蓋 describeDevice.test.ts 的全部輸入。
func TestNodeTextRules(t *testing.T) {
	t.Parallel()
	chrome := "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
	safari := "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
	devices := []string{"", "   ", "curl/8.0", "Dart/3.13 (dart:io)", "my (dart:io)", "AssetPilotApp", "AssetPilotApp (iOS)", "assetpilotapp (android)",
		"AssetPilotApp (iOS) AssetPilotDeviceId/abc", "AssetPilotApp (iOS) AssetPilotDeviceId/" + appID, "Dart/3 AssetPilotDeviceId/abcdef", chrome, safari, chrome + " Edg/120.0", chrome + " OPR/1", chrome + " SamsungBrowser/1",
		"Mozilla (iPad) EdgiOS/1", "EdgA/1 Android", "Mozilla/5.0 (X11; Linux x86_64; rv:1) Firefox/1", "X11; CrOS x86 Chrome/1", "Macintosh Safari/1", "Safari/1 Version/2 Macintosh", "Opera", "\u3000Linux\ufeff"}
	emails := []string{"", " A@B.co ", "a@b", "a@@b.co", "@b.co", "a@", "a..b@c.co", "a@.co", "admİn@example.com", "ΟΔΟΣ@example.com", "\u212a@example.com", "ＡＢ@example.com", "é@b.co",
		strings.Repeat("a", 249) + "@b.co", strings.Repeat("a", 250) + "@b.co", strings.Repeat("🙂", 125) + "@b.co", "\u0085a@b.co", "a b@c.co", "ẞ@b.co"}
	lists := []string{"", " , ;\n", "a@b.co,A@B.co;*@C.co\nbad *@x *@*.co  é@b.co", "*@a_b.co", "*@.co", "1.1.1.1;::FFFF:2.2.2.2\u30001.1.1.1\ufeff::1\u0085x"}
	var matches [][2]string
	for _, e := range []string{"a@b.co", " X@C.CO", "x@sub.c.co", "x@cc.co", "", "*@c.co"} {
		for _, l := range lists {
			matches = append(matches, [2]string{e, l})
		}
	}
	returns := []string{"", "/", "//evil.example", "https://evil.example/oauth/authorize", "javascript:alert(1)", "/dashboard", "oauth/authorize", "/OAuth/authorize", "/oauth/authorize", "/oauth/authorize?", "/oauth/authorize#x", "/oauth/authorize?#x",
		"/settings/ledgers?invite=a b&n=中文🙂\"<>'`{}|^[]", "/oauth/authorize?redirect_uri=https%3A%2F%2Fx.y%2F&a=b\\c&d=%zz", "/oauth/authorize?a=1#b?c", "/oauth/authorize?a=1  ", "/oauth/authorizex", "/oauth/%61uthorize", "/oauth/authorize?" + strings.Repeat("é", 8174), "/oauth/authorize?" + strings.Repeat("é", 8175), "/oauth/authorize?a=\u007e\u0080"}
	themes := []string{"", "Dark ", "LIGHT", "system", "auto"}
	node := runNode(t, testdb.New(t), nil, nodeInput{Now: time.Now().UnixMilli(), Pure: map[string]any{
		"device": devices, "email": emails, "ips": lists, "emails": lists, "match": matches, "returnTo": returns, "theme": themes}}).Pure

	compare := func(name string, i int, input, got any) {
		t.Helper()
		same(t, fmt.Sprintf("%s %.80q", name, input), plain[any](t, got), node[name][i])
	}
	for i, v := range devices {
		compare("device", i, v, auth.DescribeDevice(v))
	}
	for i, v := range emails {
		compare("email", i, v, []any{auth.NormalizeEmail(v), auth.IsValidEmail(v)})
	}
	for i, v := range lists {
		compare("ips", i, v, auth.ParseIPAllowlist(v))
		compare("emails", i, v, auth.ParseRegistrationEmails(v))
	}
	for i, v := range matches {
		compare("match", i, v, auth.MatchAllowlist(v[0], auth.ParseRegistrationEmails(v[1])))
	}
	for i, v := range returns {
		compare("returnTo", i, v, auth.SafeReturnTo(v))
	}
	for i, v := range themes {
		compare("theme", i, v, auth.NormalizeThemeMode(v))
	}
}
