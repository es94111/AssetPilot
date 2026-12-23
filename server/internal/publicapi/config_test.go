package publicapi

import (
	"encoding/json"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestConfig(t *testing.T) {
	s := testdb.New(t)
	get := func(env map[string]string) map[string]any {
		t.Helper()
		w := do(site(deps(env, s)), "GET", "/api/config", "", "")
		var body map[string]any
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &body) != nil {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
		return body
	}
	check := func(name string, got, want map[string]any) {
		t.Helper()
		for k, v := range want {
			if value, ok := got[k]; !ok || value != v {
				t.Errorf("%s：%s 是 %v，應為 %v", name, k, value, v)
			}
		}
	}
	fresh := get(nil)
	check("剛安裝", fresh, map[string]any{ // 取自 Next.js 在空資料庫的回應
		"googleClientId": nil, "googleCodeFlow": false, "turnstileSiteKey": nil, "turnstileEnabled": false,
		"turnstileVerificationEnabled": false, "appleClientId": nil, "appleEnabled": false, "registrationEnabled": false,
		"oauthRegistrationEnabled": true, "publicRegistration": true, "allowlistEnabled": false,
	})
	if len(fresh) != 11 {
		t.Errorf("欄位數 %d", len(fresh))
	}
	check("全部設定", get(map[string]string{
		"GOOGLE_CLIENT_ID": "g", "GOOGLE_CLIENT_SECRET": "s", "APPLE_CLIENT_ID": "a",
		"CLOUDFLARE_TURNSTILE_SITE_KEY": "k", "CLOUDFLARE_TURNSTILE_SECRET_KEY": "s",
	}), map[string]any{
		"googleClientId": "g", "googleCodeFlow": true, "turnstileSiteKey": "k", "turnstileEnabled": true,
		"turnstileVerificationEnabled": true, "appleClientId": "a", "appleEnabled": true,
	})
	check("只設定一半", get(map[string]string{"GOOGLE_CLIENT_ID": "g", "CLOUDFLARE_TURNSTILE_SITE_KEY": "k"}), map[string]any{
		"googleCodeFlow": false, "turnstileEnabled": true, "turnstileVerificationEnabled": false,
	})
	check("只有密鑰", get(map[string]string{"GOOGLE_CLIENT_SECRET": "s", "CLOUDFLARE_TURNSTILE_SECRET_KEY": "s"}), map[string]any{
		"googleCodeFlow": false, "turnstileEnabled": false, "turnstileVerificationEnabled": false, "turnstileSiteKey": nil,
	})

	testdb.Exec(t, s, "UPDATE system_settings SET public_registration = 0 WHERE id = 1")
	check("關閉註冊但還沒有人", get(nil), map[string]any{"oauthRegistrationEnabled": true, "publicRegistration": false})
	testdb.User(t, s, "u")
	check("關閉註冊", get(nil), map[string]any{"oauthRegistrationEnabled": false, "publicRegistration": false})
	testdb.Exec(t, s, "UPDATE system_settings SET allowed_registration_emails = 'bad, *@example.test' WHERE id = 1")
	check("允許清單", get(nil), map[string]any{"oauthRegistrationEnabled": true, "publicRegistration": false, "allowlistEnabled": true})
	testdb.Exec(t, s, "UPDATE system_settings SET allowed_registration_emails = 'bad', public_registration = NULL WHERE id = 1")
	check("允許清單都無效", get(nil), map[string]any{"oauthRegistrationEnabled": false, "allowlistEnabled": false})
	testdb.Exec(t, s, "DELETE FROM system_settings")
	check("沒有設定列", get(nil), map[string]any{"oauthRegistrationEnabled": true, "publicRegistration": true})
}

func TestHasAllowedEmail(t *testing.T) {
	for raw, want := range map[string]bool{
		"": false, "a@b.c": true, "A@B.C": true, "x;\n a@b.c": true, "a@b": false, "@b.c": false, "a@@b.c": false, "a@b@c.d": false,
		"a..b@c.d": false, "*@example.com": true, "*@example": false, "*@例え.jp": true, " , ;": false, "a@.": true,
	} {
		if got := hasAllowedEmail(raw); got != want {
			t.Errorf("%q 得到 %v", raw, got)
		}
	}
}

// 資料庫離線時的回應與 Node 逐字相同，並帶 Retry-After。
func TestConfigWhenDatabaseIsOffline(t *testing.T) {
	s, err := store.OpenTimeout(t.Context(), "postgres://u:secret@127.0.0.1:1/x_test?sslmode=disable", 1, time.Second)
	if err != nil {
		t.Fatal(err)
	}
	defer s.Pool.Close()
	w := do(site(deps(nil, s)), "GET", "/api/config", "", "")
	if w.Code != 503 || w.Body.String() != `{"error":"資料庫連線暫時不可用，請稍後再試","code":"DATABASE_UNAVAILABLE"}` ||
		w.Header().Get("Retry-After") != "5" || w.Header().Get("Cache-Control") != "no-store" {
		t.Errorf("%d %s %v", w.Code, w.Body, w.Header())
	}
}
