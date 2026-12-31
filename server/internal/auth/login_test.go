package auth_test

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"slices"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 對應 authzEnforcement.test.ts 的註冊資格三項。
func TestRegistrationDenied(t *testing.T) {
	f := setup(t, nil, nil)
	check := func(name, email, expect string) {
		t.Helper()
		got, err := f.RegistrationDenied(t.Context(), f.db.Pool, email)
		if err != nil || got != expect {
			t.Errorf("%s：得到 %q %v，應為 %q", name, got, err, expect)
		}
	}
	const setupFirst = "系統初始化尚未完成，請先由管理員完成部署初始化後再註冊"
	check("空白信箱", "  ", "電子郵件格式不正確")
	check("還沒有初始化紀錄", "attacker@example.com", setupFirst)
	testdb.Exec(t, f.db, "INSERT INTO system_bootstrap (id, token_hash, expires_at) VALUES (1, 'h', 9999999999999)")
	check("初始化未完成", "attacker@example.com", setupFirst)
	testdb.Exec(t, f.db, "UPDATE system_bootstrap SET completed_at = 123")
	testdb.Exec(t, f.db, "UPDATE system_settings SET public_registration = 0")
	check("已初始化但沒有使用者", "user@example.com", "")
	testdb.User(t, f.db, "u1")
	check("關閉註冊", "user@example.com", "目前已關閉第三方服務註冊，請聯絡管理員開放第三方登入")
	testdb.Exec(t, f.db, "UPDATE system_settings SET public_registration = 1")
	check("開放註冊", "user@example.com", "")
	testdb.Exec(t, f.db, "UPDATE system_settings SET allowed_registration_emails = '*@corp.example, vip@example.com'")
	check("清單優先於公開註冊", "user@example.com", "此 Email 未被管理員允許註冊")
	check("清單裡的信箱", " VIP@Example.com ", "")
	check("清單裡的網域", "a@corp.example", "")
	check("相似網域", "a@evilcorp.example", "此 Email 未被管理員允許註冊")
	testdb.Exec(t, f.db, "UPDATE system_settings SET public_registration = 0")
	check("清單裡的信箱不受開關影響", "vip@example.com", "")
}

func TestSetupRequired(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	f := setup(t, db, nil)
	required := func(expect bool) {
		t.Helper()
		if got, err := f.SetupRequired(t.Context(), db.Pool); err != nil || got != expect {
			t.Errorf("得到 %v %v，應為 %v", got, err, expect)
		}
	}
	required(true)
	if n := testdb.One[int](t, db, "SELECT count(*) FROM system_bootstrap"); n != 0 {
		t.Error("沒有使用者時不應寫入")
	}
	testdb.Exec(t, db, "INSERT INTO system_bootstrap (id, token_hash, created_at) VALUES (1, 'secret-hash', 5)")
	testdb.User(t, db, "u1")
	testdb.Warm(t, db, testdb.Workers)
	testdb.Together(testdb.Workers, func(int) { required(false) })
	row := testdb.One[string](t, db, "SELECT completed_at || '/' || created_at || '/' || token_hash FROM system_bootstrap")
	if row != "1798000000123/5/" {
		t.Errorf("應關閉入口並清掉憑證，得到 %s", row)
	}
	testdb.Exec(t, db, "DELETE FROM users")
	required(false) // 刪光使用者也不會再打開

	// 沒有初始化紀錄的舊系統也會關閉。
	testdb.Exec(t, db, "DELETE FROM system_bootstrap")
	testdb.User(t, db, "u1")
	testdb.Together(testdb.Workers, func(int) { required(false) })
	testdb.Exec(t, db, "DELETE FROM users")
	required(false)
}

func TestSystemSettings(t *testing.T) {
	f := setup(t, nil, map[string]string{"ADMIN_IP_ALLOWLIST": "1.1.1.1"})
	read := func() auth.SystemSettings {
		t.Helper()
		got, err := f.SystemSettings(t.Context(), f.db.Pool)
		if err != nil {
			t.Fatal(err)
		}
		return got
	}
	testdb.Exec(t, f.db, `UPDATE system_settings SET public_registration = 0, allowed_registration_emails = E'A@b.co\nbad\n*@c.co', admin_ip_allowlist = '2.2.2.2;1.1.1.1',
		route_audit_mode = 'extended', transaction_photo_storage = ' s3 ', transaction_photo_max_bytes = 5, stock_auto_update_enabled = 0,
		stock_auto_update_interval_min = 5000, stock_auto_update_last_run = 7, stock_auto_update_last_summary = 'ok'`)
	got := read()
	if got.PublicRegistration || !slices.Equal(got.AllowedRegistrationEmails, []string{"a@b.co", "*@c.co"}) || !slices.Equal(got.AdminIPAllowlist, []string{"1.1.1.1", "2.2.2.2"}) ||
		got.RouteAuditMode != "extended" || got.TransactionPhotoStorage != "s3" || got.TransactionPhotoMaxBytes != 5 ||
		got.StockAutoUpdateEnabled || got.StockAutoUpdateIntervalMin != 1440 || got.StockAutoUpdateLastRun != 7 || got.StockAutoUpdateLastSummary != "ok" {
		t.Errorf("得到 %+v", got)
	}
	testdb.Exec(t, f.db, `UPDATE system_settings SET public_registration = NULL, route_audit_mode = 'x', transaction_photo_storage = 'ftp',
		transaction_photo_max_bytes = -1, stock_auto_update_enabled = NULL, stock_auto_update_interval_min = 0`)
	got = read()
	if got.PublicRegistration || got.RouteAuditMode != "security" || got.TransactionPhotoStorage != "" || got.TransactionPhotoMaxBytes != 0 ||
		!got.StockAutoUpdateEnabled || got.StockAutoUpdateIntervalMin != 10 {
		t.Errorf("無效的值應使用預設，得到 %+v", got)
	}
	testdb.Exec(t, f.db, "DELETE FROM system_settings")
	if got = read(); !got.PublicRegistration || !got.StockAutoUpdateEnabled || got.StockAutoUpdateIntervalMin != 10 || got.RouteAuditMode != "security" {
		t.Errorf("沒有設定列時使用預設，得到 %+v", got)
	}
}

// ipinfo 用本機的假伺服器代替 ipinfo.io，並記下收到的請求。
func ipinfo(t *testing.T, handler http.HandlerFunc) func(*auth.Options) {
	t.Helper()
	srv := httptest.NewServer(handler)
	t.Cleanup(srv.Close)
	target, err := url.Parse(srv.URL)
	if err != nil {
		t.Fatal(err)
	}
	return func(o *auth.Options) {
		o.HTTP = &http.Client{Transport: roundTrip(func(r *http.Request) (*http.Response, error) {
			if r.URL.Scheme != "https" || r.URL.Host != "ipinfo.io" {
				t.Errorf("連到 %s", r.URL)
			}
			r = r.Clone(r.Context())
			r.URL.Scheme, r.URL.Host = target.Scheme, target.Host
			return http.DefaultTransport.RoundTrip(r)
		})}
	}
}

func TestIPCountry(t *testing.T) {
	var calls atomic.Int32
	var status atomic.Int32
	status.Store(200)
	f := setup(t, nil, map[string]string{"IPINFO_TOKEN": "a&b"}, ipinfo(t, func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		if r.RequestURI != "/2001%3Adb8%3A%3A1/json?token=a%26b" && r.RequestURI != "/8.8.8.8/json?token=a%26b" {
			t.Errorf("網址 %s", r.RequestURI)
		}
		w.WriteHeader(int(status.Load()))
		_, _ = w.Write([]byte(`{"country":" us "}`))
	}))
	get := func(ip, expect string, total int32) {
		t.Helper()
		if got := f.IPCountry(t.Context(), ip); got != expect || calls.Load() != total {
			t.Errorf("%q 得到 %q、查詢 %d 次，應為 %q、%d 次", ip, got, calls.Load(), expect, total)
		}
	}
	for ip, expect := range map[string]string{"": "-", "unknown": "-", " UNKNOWN": "LOCAL", "127.0.0.1": "LOCAL", "10.1.1.1": "LOCAL", "192.168.1.1": "LOCAL",
		"169.254.0.1": "LOCAL", "172.16.0.1": "LOCAL", "172.31.0.1": "LOCAL", "::1": "LOCAL", "FE80::1": "LOCAL", "fd00::1": "LOCAL", "localhost": "LOCAL"} {
		get(ip, expect, 0)
	}
	get("8.8.8.8", "US", 1)
	f.clock.Add(time.Hour - time.Millisecond)
	get("8.8.8.8", "US", 1)
	f.clock.Add(time.Millisecond)
	status.Store(429)
	get("8.8.8.8", "-", 2) // 快取到期後重新查詢，失敗也保留一小時
	get("8.8.8.8", "-", 2)
	status.Store(200)
	get("2001:db8::1", "US", 3)

	down := setup(t, f.db, nil, func(o *auth.Options) {
		o.HTTP = &http.Client{Transport: roundTrip(func(*http.Request) (*http.Response, error) { return nil, errors.New("斷線") })}
	})
	if got := down.IPCountry(t.Context(), "8.8.8.8"); got != "-" {
		t.Errorf("得到 %q", got)
	}
	bad := setup(t, f.db, nil, func(o *auth.Options) {
		o.HTTP = &http.Client{Transport: roundTrip(func(r *http.Request) (*http.Response, error) {
			if deadline, ok := r.Context().Deadline(); !ok || time.Until(deadline) > 2500*time.Millisecond {
				t.Error("查詢期限應為 2.5 秒")
			}
			return reply(200, "<html>"), nil
		})}
	})
	if got := bad.IPCountry(t.Context(), "8.8.8.8"); got != "-" {
		t.Errorf("得到 %q", got)
	}
}

func TestLoginRecordsCountryInBackground(t *testing.T) {
	release := make(chan struct{})
	f := setup(t, nil, nil, ipinfo(t, func(w http.ResponseWriter, _ *http.Request) {
		<-release
		_, _ = w.Write([]byte(`{"country":"TW"}`))
	}))
	r := request("POST", "", map[string]string{"X-Forwarded-For": "8.8.8.8"})
	user := auth.LoginUser{ID: "u1", Email: "A@Example.test", IsAdmin: true}
	got, err := f.RecordLogin(t.Context(), r, user, "")
	if err != nil {
		t.Fatal(err)
	}
	if want := (auth.LoginRecord{ID: got.ID, LoginAt: start.UnixMilli(), IPAddress: "8.8.8.8", LoginMethod: "password", IsAdminLogin: true}); *got != want {
		t.Errorf("得到 %+v", *got)
	}
	if err := f.RecordLoginAttempt(t.Context(), r, auth.LoginAttempt{User: &user, FailureReason: " Bad "}); err != nil {
		t.Fatal(err)
	}
	// 查詢還沒回來，紀錄已經寫好，國家是空的。
	if n := testdb.One[int](t, f.db, `SELECT (SELECT count(*) FROM login_audit_logs WHERE country IS NULL) + (SELECT count(*) FROM login_attempt_logs WHERE country IS NULL)`); n != 2 {
		t.Errorf("應先寫好 2 筆紀錄，得到 %d 筆", n)
	}
	close(release)
	f.Tasks.Wait()
	if n := testdb.One[int](t, f.db, `SELECT (SELECT count(*) FROM login_audit_logs WHERE country = 'TW') + (SELECT count(*) FROM login_attempt_logs WHERE country = 'TW' AND failure_reason = 'bad')`); n != 2 {
		t.Errorf("應補上 2 筆國家，得到 %d 筆", n)
	}
	if got, err := f.RecordLogin(t.Context(), r, auth.LoginUser{}, ""); got != nil || err != nil {
		t.Errorf("沒有使用者時不寫紀錄，得到 %v %v", got, err)
	}
}

// 送出登入後立刻斷線，失敗紀錄仍要寫入。
func TestLoginAttemptSurvivesDisconnect(t *testing.T) {
	f := setup(t, nil, nil)
	ctx, leave := context.WithCancel(t.Context())
	leave()
	r := request("POST", "", map[string]string{"CF-IPCountry": "tw"})
	if err := f.RecordLoginAttempt(ctx, r, auth.LoginAttempt{Email: "a@example.test"}); err != nil {
		t.Fatal(err)
	}
	if got := testdb.One[string](t, f.db, "SELECT country || failure_reason || is_success FROM login_attempt_logs"); got != "TWunknown0" {
		t.Errorf("得到 %s", got)
	}
}

func TestRequirePage(t *testing.T) {
	f := setup(t, nil, nil)
	testdb.User(t, f.db, "u1")
	s := f.signIn(t, "u1", 0, nil)
	page := func(token, returnTo string) (auth.PageUser, string) {
		t.Helper()
		user, err := f.RequirePage(request("GET", token, nil), returnTo)
		var reject *httpapi.RejectError
		if errors.As(err, &reject) {
			if reject.Response.Status != 307 {
				t.Errorf("狀態碼 %d", reject.Response.Status)
			}
			return user, reject.Response.Header.Get("Location")
		}
		if err != nil {
			t.Fatal(err)
		}
		return user, ""
	}
	if user, to := page(s.Token, ""); to != "" || user != (auth.PageUser{ID: "u1", Email: "u1@example.test", DisplayName: "u1", ThemeMode: "system", Timezone: "Asia/Taipei"}) {
		t.Errorf("得到 %+v，轉到 %q", user, to)
	}
	for returnTo, expect := range map[string]string{
		"":                          "/login",
		"/dashboard":                "/login",
		"https://evil.example":      "/login",
		"/settings/ledgers?i=a b&c": "/login?returnTo=%2Fsettings%2Fledgers%3Fi%3Da%2520b%26c",
	} {
		if _, to := page("", returnTo); to != expect {
			t.Errorf("%q 轉到 %q，應為 %q", returnTo, to, expect)
		}
	}
	if _, to := page("nonsense", "/settings/ledgers"); to != "/login?returnTo=%2Fsettings%2Fledgers" {
		t.Errorf("憑證無效時轉到 %q", to)
	}
	admin := func() string {
		_, err := f.RequireAdminPage(request("GET", s.Token, nil))
		var reject *httpapi.RejectError
		if errors.As(err, &reject) {
			return reject.Response.Header.Get("Location")
		}
		if err != nil {
			t.Fatal(err)
		}
		return ""
	}
	if to := admin(); to != "/dashboard" {
		t.Errorf("一般使用者轉到 %q", to)
	}
	testdb.Exec(t, f.db, "UPDATE users SET is_admin = 1, is_active = 0") // 網頁沿用 Node，不檢查停用
	if to := admin(); to != "" {
		t.Errorf("管理員轉到 %q", to)
	}
	testdb.Exec(t, f.db, "UPDATE users SET token_version = 1")
	if to := admin(); to != "/login" {
		t.Errorf("登入失效轉到 %q", to)
	}
}

// 這些寫法 Node 會先整理網址，部分仍會通過。Go 一律拒絕，見 SafeReturnTo 的說明。
func TestSafeReturnToRejectsOddForms(t *testing.T) {
	for _, v := range []string{
		`/settings\ledgers`, `/\evil.example/settings/ledgers`, `\/evil.example`, "/\t/evil.example", "/settings/ledgers\n", "/settings/ledgers?a=\x00",
		"/x/../settings/ledgers", "/x/%2e%2e/oauth/authorize", "/./oauth/authorize", "/oauth/authorize/", "/oauth/authorize?" + strings.Repeat("a", 8192),
	} {
		if got := auth.SafeReturnTo(v); got != "" {
			t.Errorf("%.60q 得到 %q", v, got)
		}
	}
}

// 登入頁自己也會檢查一次。兩邊的清單不同時，伺服器記住的頁面會在登入頁被丟掉，登入後到了首頁。
func TestReturnPagesMatchLoginPage(t *testing.T) {
	source, err := os.ReadFile("../../../lib/loginReturn.ts")
	if err != nil {
		t.Fatal(err)
	}
	_, rest, _ := strings.Cut(string(source), "!['")
	list, _, ok := strings.Cut(rest, "'].includes(")
	if !ok {
		t.Fatal("lib/loginReturn.ts 找不到清單")
	}
	pages := strings.Split(list, "', '")
	for _, page := range pages {
		if auth.SafeReturnTo(page) != page {
			t.Errorf("登入頁接受 %s，伺服器不接受", page)
		}
	}
	for _, page := range []string{httpapi.AdminPage, httpapi.AccountPage, httpapi.TransferPage} {
		if !slices.Contains(pages, page) || httpapi.SettingsReturn(page, url.Values{}) != page {
			t.Errorf("%s 登入後回不去", page)
		}
	}
}

func TestFormatUser(t *testing.T) {
	one, dark, google := int64(1), "dark", "g"
	readonly := "readonly"
	got, err := httpapi.JSON(200, auth.FormatUser(dbq.User{ID: "u", Email: "e", DisplayName: "d", IsAdmin: &one, AdminRole: &readonly, ThemeMode: &dark, GoogleID: &google, HasPassword: &one}))
	if err != nil {
		t.Fatal(err)
	}
	const want = `{"id":"u","email":"e","displayName":"d","isAdmin":true,"adminRole":"readonly","isSuperAdmin":false,"themeMode":"dark","hasPassword":false,"googleLinked":true,"appleLinked":false,"avatarUrl":""}`
	if string(got.Body) != want {
		t.Errorf("得到 %s", got.Body)
	}
	if auth.IsSuperAdmin(true, "readonly") || auth.IsSuperAdmin(false, "super") || !auth.IsSuperAdmin(true, "") || auth.AdminRole(false, "super") != "" {
		t.Error("管理員層級判斷錯誤")
	}
}
