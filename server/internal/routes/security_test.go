package routes_test

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 登入撤銷、錯誤訊息與伺服器路徑的外洩檢查。

// Apple 登入已停用。沒有登入、內容無效或已登入的人都得到同樣的 410，不會先被擋成「請先登入」。
func TestAppleLoginRetired(t *testing.T) {
	t.Parallel()
	v := isoNew(t)
	const gone = `{"error":"Apple 登入已停止提供，請改用 Google 或 Passkey","code":"apple_login_retired"}`
	for _, op := range [][2]string{{"POST", "/api/auth/apple"}, {"GET", "/api/auth/apple/state"}, {"GET", "/api/auth/apple/state?flow=link"}, {"POST", "/api/account/link-apple"}} {
		for _, user := range []string{"", "jia"} {
			w := v.Do(user, op[0], op[1], []byte(`{`))
			if w.Code != http.StatusGone || w.Body.String() != gone || w.Header().Get("Cache-Control") != "no-store" || len(w.Header().Values("Set-Cookie")) > 0 {
				t.Errorf("%s %s（%q）得到 %d %s %v", op[0], op[1], user, w.Code, w.Body, w.Header())
			}
		}
	}
	if w := v.Do("", "GET", "/api/app/integrity/nonce", nil); w.Code == http.StatusUnauthorized {
		t.Errorf("App 登入前要用的端點得到 %d %s", w.Code, w.Body)
	}
}

// 登入端點每個來源 15 分鐘 20 次。已停用的 Apple 不佔用這個額度，舊版 App 一直重試也不會害人登不進去。
func TestLoginLimit(t *testing.T) {
	t.Parallel()
	v := isoNew(t)
	send := func(path string) int {
		return v.Do("", "POST", path, []byte(`{}`), "Cookie", "authToken=x", "X-Forwarded-For", "198.51.100.9").Code
	}
	for range 25 {
		if code := send("/api/auth/apple"); code != http.StatusGone {
			t.Fatalf("Apple 得到 %d", code)
		}
	}
	limited := 0
	for range 25 {
		if send("/api/auth/google") == http.StatusTooManyRequests {
			limited++
		}
	}
	if limited != 5 {
		t.Errorf("送 25 次，被限流 %d 次，應為 5 次", limited)
	}
	if code := send("/api/auth/apple"); code != http.StatusGone {
		t.Errorf("Google 達到限流後，停用的 Apple 應回 410，得到 %d", code)
	}
}

// 登出所有裝置（復原帳號時也是）之後，兩分鐘內還能用先前發出的 App 票券換到新的登入。
func TestTicketAfterRevocation(t *testing.T) {
	t.Parallel()
	v := isoNew(t)
	var made struct {
		Ticket string `json:"ticket"`
	}
	w := v.Do("yi", "POST", "/api/app/auth-ticket?deviceNonce=attacker", nil)
	if err := json.Unmarshal(w.Body.Bytes(), &made); err != nil || made.Ticket == "" {
		t.Fatalf("沒有拿到票券：%d %s", w.Code, w.Body)
	}
	if err := v.Deps.Auth.RevokeAllSessions(t.Context(), v.s.Pool, "yi"); err != nil {
		t.Fatal(err)
	}
	if w := v.Do("yi", "GET", "/api/auth/me", nil); w.Code != 401 {
		t.Fatalf("原本的登入應該失效：%d", w.Code)
	}
	w = v.Do("", "POST", "/api/app/auth-ticket/exchange", map[string]string{"ticket": made.Ticket, "deviceNonce": "attacker"}, "Content-Type", "application/json", "Origin", "")
	if w.Code == 200 {
		t.Errorf("登入全部撤銷後，票券仍換到新的登入：%s", w.Body)
	}
}

// SEC-07：公開 API 寫入失敗時，不能把資料庫的原文送出去。
func TestDatabaseMessage(t *testing.T) {
	t.Parallel()
	v := isoNew(t)
	w := v.send("jia", "POST /api/v1/transactions", "/api/v1/transactions", `{"type":"expense","amount":1,"date":"2026-12-20","note":"a\u0000b"}`)
	if strings.Contains(w.Body.String(), "encoding") {
		t.Errorf("回應是資料庫的原文：%d %s", w.Code, w.Body)
	}
}

// SEC-07：任何登入的人都看得到照片在伺服器上的完整路徑。
func TestStoragePath(t *testing.T) {
	t.Parallel()
	v := isoNew(t)
	root := v.Deps.Env.Get("TRANSACTION_PHOTO_LOCAL_DIR")
	if w := v.Do("jia", "GET", "/api/transactions/attachments/storage", nil); strings.Contains(w.Body.String(), root) {
		t.Errorf("一般使用者看到伺服器路徑：%s", w.Body)
	}
}

// 推播端點可以從別人名下改綁過來，這是刻意的設計（同一台裝置換人登入）。
// 這裡只記錄行為：知道完整端點的人，可以讓乙收不到通知。端點不會出現在任何回應裡。
func TestPushEndpointTakeover(t *testing.T) {
	t.Parallel()
	v := isoNew(t)
	const endpoint = "https://fcm.googleapis.com/fcm/send/yi-device"
	testdb.Exec(t, v.s, "UPDATE web_push_subscriptions SET endpoint = $1 WHERE user_id = 'yi'", endpoint)
	w := v.Do("jia", "POST", "/api/push/subscriptions", []byte(fmt.Sprintf(`{"endpoint":%q,"keys":{"p256dh":%q,"auth":%q}}`, endpoint, strings.Repeat("A", 87), strings.Repeat("A", 22))))
	owner := testdb.One[string](t, v.s, "SELECT user_id FROM web_push_subscriptions WHERE endpoint = $1", endpoint)
	t.Logf("甲登記乙的端點得到 %d %s，端點現在屬於 %s", w.Code, w.Body, owner)
	if list := v.Do("yi", "GET", "/api/push/subscriptions", nil).Body.String(); strings.Contains(list, "yi-device") {
		t.Errorf("清單不應出現完整端點：%s", list)
	}
}
