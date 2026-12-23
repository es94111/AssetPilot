package auth_test

import (
	"context"
	"encoding/base64"
	"errors"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// forge 用任意演算法、標頭與金鑰製作憑證，模擬攻擊者。
func forge(t *testing.T, method jwt.SigningMethod, key any, header, claims map[string]any) string {
	t.Helper()
	token := jwt.NewWithClaims(method, jwt.MapClaims(claims))
	for k, v := range header {
		token.Header[k] = v
	}
	s, err := token.SignedString(key)
	if err != nil {
		t.Fatal(err)
	}
	return s
}

func claimsFor(sessionID string, exp time.Time) map[string]any {
	return map[string]any{"userId": "u1", "tokenVersion": 0, "sessionId": sessionID, "iat": start.Unix(), "exp": exp.Unix()}
}

// sameSignature 換掉簽章最後一碼沒有用到的位元，解碼後的簽章不變。
func sameSignature(token string) string {
	const abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
	return token[:len(token)-1] + string(abc[strings.IndexByte(abc, token[len(token)-1])^1])
}

func TestAuthenticateIdentity(t *testing.T) {
	f := setup(t, nil, nil)
	testdb.Exec(t, f.db, `INSERT INTO users (id, email, password_hash, display_name, is_admin, admin_role, timezone, theme_mode, token_version)
		VALUES ('u1', 'Evan@example.test', 'x', '測試', 1, 'READONLY', 'America/Los_Angeles', 'dark', 3), ('u2', 'b@example.test', 'x', 'b', 0, 'super', '', NULL, NULL)`)
	s := f.signIn(t, "u1", 3, nil)
	id, err := f.Authenticate(request("GET", s.Token, nil))
	if err != nil {
		t.Fatal(err)
	}
	if want := (auth.Identity{OwnerID: "u1", ActorID: "u1", Timezone: "America/Los_Angeles", Email: "Evan@example.test", DisplayName: "測試",
		ThemeMode: "dark", IsAdmin: true, AdminRole: "readonly", SessionID: s.ID, TokenVersion: 3}); id != want {
		t.Errorf("得到 %+v\n應為 %+v", id, want)
	}
	s = f.signIn(t, "u2", 0, nil)
	id, err = f.Authenticate(request("GET", s.Token, nil))
	if err != nil {
		t.Fatal(err)
	}
	if want := (auth.Identity{OwnerID: "u2", ActorID: "u2", Timezone: "Asia/Taipei", Email: "b@example.test", DisplayName: "b",
		ThemeMode: "system", SessionID: s.ID}); id != want {
		t.Errorf("空白欄位應使用預設值，得到 %+v", id)
	}
}

// AUTH-01、AUTH-06、AUTH-07，以及五種錯誤的文字和是否清掉 Cookie。
func TestAuthenticateRejections(t *testing.T) {
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	s := f.signIn(t, "u1", 0, nil)
	get := func(token string) answer { return f.authenticate(request("GET", token, nil)) }

	want(t, "正常", get(s.Token), 200, "", false)
	want(t, "沒有 Cookie", get(""), 401, "未登入", false)
	want(t, "不是 JWT", get("nonsense"), 401, "登入已失效", true)
	other := f.signIn(t, "ghost", 0, nil)
	want(t, "使用者不存在", get(other.Token), 401, "使用者不存在", true)

	for _, value := range []string{"0", "NULL", "2"} {
		testdb.Exec(t, f.db, "UPDATE users SET is_active = "+value+" WHERE id = 'u1'")
		want(t, "停用 "+value, get(s.Token), 401, "帳號已停用，請聯繫管理員", true)
	}
	// 停用先於 token_version。
	testdb.Exec(t, f.db, "UPDATE users SET token_version = 1 WHERE id = 'u1'")
	want(t, "停用又換版本", get(s.Token), 401, "帳號已停用，請聯繫管理員", true)
	testdb.Exec(t, f.db, "UPDATE users SET is_active = 1 WHERE id = 'u1'")
	want(t, "token_version 增加", get(s.Token), 401, "登入已失效，請重新登入", true)
	testdb.Exec(t, f.db, "UPDATE users SET token_version = NULL WHERE id = 'u1'")
	want(t, "token_version 為 NULL 視同 0", get(s.Token), 200, "", false)

	noSession := forge(t, jwt.SigningMethodHS256, []byte(testSecret), nil, claimsFor("", start.Add(day)))
	want(t, "沒有登入紀錄識別碼", get(noSession), 401, "登入已失效，請重新登入", true)
	// 簽章正確、但不是這筆登入紀錄核發的憑證。
	swapped := forge(t, jwt.SigningMethodHS256, []byte(testSecret), nil, claimsFor(s.ID, start.Add(day)))
	want(t, "雜湊不符", get(swapped), 401, "登入已失效，請重新登入", true)
	testdb.User(t, f.db, "u2")
	mine := f.signIn(t, "u2", 0, nil)
	stolen := forge(t, jwt.SigningMethodHS256, []byte(testSecret), nil, claimsFor(mine.ID, start.Add(day)))
	want(t, "別人的登入紀錄", get(stolen), 401, "登入已失效，請重新登入", true)
}

// AUTH-04。
func TestAuthenticateForgedTokens(t *testing.T) {
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	s := f.signIn(t, "u1", 0, nil)
	good := claimsFor(s.ID, start.Add(day))
	secret := []byte(testSecret)
	parts := strings.Split(s.Token, ".")
	payload := base64.RawURLEncoding.EncodeToString([]byte(`{"userId":"admin","tokenVersion":0,"sessionId":"` + s.ID + `","exp":9999999999}`))
	for name, token := range map[string]string{
		"alg none":     forge(t, jwt.SigningMethodNone, jwt.UnsafeAllowNoneSignatureType, nil, good),
		"alg none 無簽章": parts[0] + "." + parts[1] + ".",
		"HS512":        forge(t, jwt.SigningMethodHS512, secret, nil, good),
		"HS384":        forge(t, jwt.SigningMethodHS384, secret, nil, good),
		"別的金鑰":         forge(t, jwt.SigningMethodHS256, []byte("wrong"), nil, good),
		"不存在的 kid":     forge(t, jwt.SigningMethodHS256, secret, map[string]any{"kid": "k_missing"}, good),
		"空的 kid":       forge(t, jwt.SigningMethodHS256, secret, map[string]any{"kid": ""}, good),
		"kid 是數字":      forge(t, jwt.SigningMethodHS256, secret, map[string]any{"kid": 1}, good),
		"kid 是 null":   forge(t, jwt.SigningMethodHS256, secret, map[string]any{"kid": nil}, good),
		"過期":           forge(t, jwt.SigningMethodHS256, secret, nil, claimsFor(s.ID, start.Add(-time.Second))),
		"剛好到期":         forge(t, jwt.SigningMethodHS256, secret, nil, claimsFor(s.ID, start)),
		"竄改內容":         parts[0] + "." + payload + "." + parts[2],
		"等值的簽章寫法":      sameSignature(s.Token),
		"夾帶換行":         s.Token + "%0A",
		"多一段":          s.Token + ".x",
	} {
		want(t, name, f.authenticate(request("GET", token, nil)), 401, "登入已失效", true)
	}
	want(t, "原本的憑證", f.authenticate(request("GET", s.Token, nil)), 200, "", false)
}

// 沒有設定 JWT_SECRET 時，用空金鑰簽的憑證不能通過，也不能簽發。
func TestEmptySecretFailsClosed(t *testing.T) {
	f := setup(t, nil, map[string]string{"JWT_SECRET": ""})
	testdb.User(t, f.db, "u1")
	forged := forge(t, jwt.SigningMethodHS256, []byte{}, nil, claimsFor("s", start.Add(day)))
	want(t, "空金鑰", f.authenticate(request("GET", forged, nil)), 401, "登入已失效", true)
	if _, err := f.CreateSession(t.Context(), request("POST", "", nil), "u1", 0); err == nil {
		t.Error("沒有金鑰時不應簽發憑證")
	}
}

func ring(active, legacy string) keyring.Static {
	r := keyring.Static{Keys: map[keyring.Purpose][]keyring.Key{keyring.PurposeJWT: {
		{KID: "k_new", Secret: []byte(active)}, {KID: "k_old", Secret: []byte("previous-key")}}}}
	if legacy != "" {
		r.LegacyKeys = map[keyring.Purpose][]keyring.Key{keyring.PurposeJWT: {{KID: "k_env", Secret: []byte(legacy)}}}
	}
	return r
}

// AUTH-05，以及金鑰環啟用前後的選擇規則。
func TestKeyringSelection(t *testing.T) {
	before := setup(t, nil, nil)
	testdb.User(t, before.db, "u1")
	old := before.signIn(t, "u1", 0, nil) // 金鑰環啟用前，沒有 kid
	with := func(k keyring.Ring) *fixture {
		return setup(t, before.db, nil, func(o *auth.Options) { o.Keys = k })
	}
	check := func(f *fixture, name, token string, ok bool) {
		t.Helper()
		if ok {
			want(t, name, f.authenticate(request("GET", token, nil)), 200, "", false)
		} else {
			want(t, name, f.authenticate(request("GET", token, nil)), 401, "登入已失效", true)
		}
	}
	after := with(ring("active-key", testSecret))
	check(after, "舊憑證仍可使用", old.Token, true)
	fresh := after.signIn(t, "u1", 0, nil)
	check(after, "新憑證", fresh.Token, true)
	parsed, _, err := jwt.NewParser().ParseUnverified(fresh.Token, jwt.MapClaims{})
	if err != nil || parsed.Header["kid"] != "k_new" {
		t.Errorf("新憑證要帶使用中金鑰的 kid，得到 %v（%v）", parsed.Header, err)
	}

	check(with(ring("active-key", "")), "環裡沒有舊金鑰，不能退回 JWT_SECRET", old.Token, false)
	check(with(ring("active-key", "rotated")), "舊金鑰不同", old.Token, false)
	check(before, "金鑰環未啟用，有 kid 的憑證", fresh.Token, false)
	// 輪替後舊的使用中金鑰變成前一把，仍可驗證。
	rotated := ring("next-key", testSecret)
	rotated.Keys[keyring.PurposeJWT][0].KID = "k_next"
	rotated.Keys[keyring.PurposeJWT][1] = keyring.Key{KID: "k_new", Secret: []byte("active-key")}
	check(with(rotated), "前一把金鑰", fresh.Token, true)
	// kid 指向另一把金鑰時，用該把驗證，所以不通過。
	mismatch := forge(t, jwt.SigningMethodHS256, []byte("active-key"), map[string]any{"kid": "k_old"}, claimsFor(fresh.ID, start.Add(day)))
	check(after, "kid 與金鑰不符", mismatch, false)
}

type brokenRing struct {
	keyring.Static
	err error
}

func (b brokenRing) Enabled(context.Context) (bool, error) { return false, b.err }
func (b brokenRing) Active(context.Context, keyring.Purpose) (keyring.Key, bool, error) {
	return keyring.Key{}, false, b.err
}

func TestBrokenKeyring(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s := setup(t, db, nil).signIn(t, "u1", 0, nil)
	broken := func(err error) *fixture {
		return setup(t, db, nil, func(o *auth.Options) { o.Keys = brokenRing{err: err} })
	}
	f := broken(errors.New("解不開"))
	want(t, "金鑰環壞掉時不登出", f.authenticate(request("GET", s.Token, nil)), 500, "伺服器發生錯誤，請稍後再試", false)
	if _, err := f.CreateSession(t.Context(), request("POST", "", nil), "u1", 0); err == nil {
		t.Error("取不到金鑰時不能改用 JWT_SECRET 簽發")
	}
	got := broken(store.ErrUnavailable).authenticate(request("GET", s.Token, nil))
	if got.Status != 503 || len(got.Cookies) != 0 {
		t.Errorf("資料庫暫時連不上時不能登出使用者，得到 %+v", got)
	}
}

func TestAuthenticateOrigin(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	f := setup(t, db, nil)
	token := f.signIn(t, "u1", 0, nil).Token
	const denied = "請求來源不被允許（CSRF 防護）"
	run := func(f *fixture, name, method, token string, h map[string]string, ok bool) {
		t.Helper()
		got := f.authenticate(request(method, token, h))
		if ok {
			want(t, name, got, 200, "", false)
		} else {
			want(t, name, got, 403, denied, false)
		}
	}
	evil := map[string]string{"Origin": "https://evil.example"}
	for _, m := range []string{"GET", "HEAD", "OPTIONS"} {
		run(f, m+" 不檢查來源", m, token, evil, true)
	}
	for _, m := range []string{"POST", "PUT", "PATCH", "DELETE"} {
		run(f, m+" 外站", m, token, evil, false)
		run(f, m+" 本站", m, token, nil, true)
	}
	run(f, "來源檢查先於 JWT", "POST", "nonsense", evil, false)
	want(t, "沒有 Cookie 先於來源檢查", f.authenticate(request("POST", "", evil)), 401, "未登入", false)
	run(f, "沒有來源", "POST", token, map[string]string{"Origin": ""}, false)
	run(f, "Origin null", "POST", token, map[string]string{"Origin": "null", "Referer": "https://asset.example.com/"}, false)
	run(f, "改用 Referer", "POST", token, map[string]string{"Origin": "", "Referer": "https://asset.example.com/finance?a=1"}, true)
	run(f, "外站 Referer", "POST", token, map[string]string{"Origin": "", "Referer": "https://evil.example/?https://asset.example.com"}, false)
	run(f, "帳號欄位偽裝", "POST", token, map[string]string{"Origin": "https://asset.example.com@evil.example"}, false)
	run(f, "子網域偽裝", "POST", token, map[string]string{"Origin": "https://asset.example.com.evil.example"}, false)
	run(f, "協定不同", "POST", token, map[string]string{"Origin": "http://asset.example.com"}, false)
	run(f, "預設連接埠與大小寫", "POST", token, map[string]string{"Origin": "https://ASSET.example.com:443"}, true)
	run(f, "Bearer 不檢查來源", "POST", token, map[string]string{"Origin": "https://evil.example", "Authorization": "Bearer x"}, true)
	run(f, "Basic 仍檢查", "POST", token, map[string]string{"Origin": "https://evil.example", "Authorization": "Basic x"}, false)

	twice := request("POST", token, nil)
	twice.Header.Add("Origin", "https://evil.example")
	want(t, "兩個 Origin", f.authenticate(twice), 403, denied, false)

	// 沒有設定 ALLOWED_ORIGINS 時，和請求自己的主機比對。
	own := setup(t, db, map[string]string{"ALLOWED_ORIGINS": " , ", "HOSTNAME": "127.0.0.1", "PORT": "3100"})
	host := map[string]string{"X-Forwarded-Host": "app.test", "X-Forwarded-Proto": "https", "Origin": "https://app.test"}
	run(own, "轉送的主機", "POST", token, host, true)
	run(own, "直接連線的主機", "POST", token, map[string]string{"Origin": "http://example.com"}, true) // httptest 的 Host
	run(own, "沒有轉送協定時不當成 https", "POST", token, map[string]string{"Origin": "https://example.com"}, false)
	run(own, "自己監聽的位址", "POST", token, map[string]string{"Origin": "http://localhost:3100"}, true)
	run(own, "其他網站", "POST", token, evil, false)
}

func TestCookieToken(t *testing.T) {
	for _, c := range []struct {
		headers []string
		want    string
	}{
		{nil, ""},
		{[]string{"other=1; authToken=a.b.c"}, "a.b.c"},
		{[]string{"authToken=first; authToken=second"}, "second"}, // Next.js 取最後一個
		{[]string{"authToken=first", "authToken=second"}, "second"},
		{[]string{"authToken=good; authToken=%zz"}, "good"},
		{[]string{"authToken=good; authToken=%ff"}, "good"},
		{[]string{"authToken=a%2Eb+c"}, "a.b+c"},
		{[]string{"authToken="}, ""},
		{[]string{"authToken"}, "true"},
		{[]string{"xauthToken=no; AuthToken=no"}, ""},
	} {
		r := &http.Request{Header: http.Header{"Cookie": c.headers}}
		if got := auth.CookieToken(r); got != c.want {
			t.Errorf("%q 得到 %q，應為 %q", c.headers, got, c.want)
		}
	}
}

// AUTH-16、AUTH-17，以及檢查順序。
func TestCheckAdmin(t *testing.T) {
	f := setup(t, nil, map[string]string{"ADMIN_IP_ALLOWLIST": "::FFFF:198.51.100.7"})
	reader, super := auth.Identity{IsAdmin: true, AdminRole: "readonly"}, auth.Identity{IsAdmin: true, AdminRole: "super", IsSuperAdmin: true}
	const notAdmin, badIP, readOnly, needSuper = "需要管理員權限", "此 IP 不允許存取管理員功能", "一般管理員僅具讀取權限，無法執行此操作", "一般管理員無匯出/此項權限"
	run := func(name string, id auth.Identity, method, ip string, needsSuper bool, message string) {
		t.Helper()
		got := respond(func(r *http.Request) (*httpapi.Response, error) {
			if err := f.CheckAdmin(r, id, needsSuper); err != nil {
				return nil, err
			}
			return httpapi.Empty(200), nil
		}, request(method, "", map[string]string{"X-Forwarded-For": ip}))
		status := 403
		if message == "" {
			status = 200
		}
		want(t, name, got, status, message, false)
	}
	run("不是管理員，先於 IP", auth.Identity{IsSuperAdmin: true}, "GET", "192.0.2.1", true, notAdmin)
	run("環境變數允許", super, "GET", "198.51.100.7", false, "")
	run("IP 不在清單，先於唯讀", reader, "POST", "192.0.2.1", true, badIP)
	run("偽造前段 IP", super, "GET", "198.51.100.7, 192.0.2.1", false, badIP)
	run("最後一段才是真實 IP", super, "GET", "192.0.2.1, 198.51.100.7", false, "")
	testdb.Exec(t, f.db, "UPDATE system_settings SET admin_ip_allowlist = E'192.0.2.1\\n2001:DB8::1' WHERE id = 1")
	run("資料庫允許", super, "GET", "192.0.2.1", false, "")
	run("IPv6 不分大小寫", super, "GET", "2001:db8::1", false, "")
	run("環境變數仍有效", super, "GET", "198.51.100.7", false, "")
	for _, m := range []string{"POST", "PUT", "PATCH", "DELETE"} {
		run("唯讀 "+m, reader, m, "192.0.2.1", false, readOnly)
		run("唯讀先於超級管理員 "+m, reader, m, "192.0.2.1", true, readOnly)
		run("超級管理員 "+m, super, m, "192.0.2.1", true, "")
	}
	run("唯讀可讀取", reader, "GET", "192.0.2.1", false, "")
	run("需要超級管理員", reader, "GET", "192.0.2.1", true, needSuper)

	open := setup(t, nil, nil)
	if err := open.CheckAdmin(request("GET", "", nil), super, false); err != nil {
		t.Errorf("沒有設定清單時不限制 IP：%v", err)
	}
}
