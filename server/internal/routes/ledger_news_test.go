package routes_test

import (
	"encoding/json"
	"io"
	"net/http"
	"strings"
	"sync"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// postbox 是寄信服務的替身，記下寄給誰。
type postbox struct {
	mu sync.Mutex
	to []string
}

func (p *postbox) RoundTrip(r *http.Request) (*http.Response, error) {
	var mail struct {
		To []string `json:"to"`
	}
	if err := json.NewDecoder(r.Body).Decode(&mail); err != nil {
		return nil, err
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	p.to = append(p.to, mail.To...)
	return &http.Response{StatusCode: 200, Header: http.Header{"Content-Type": {"application/json"}}, Body: io.NopCloser(strings.NewReader(`{"id":"1"}`)), Request: r}, nil
}

// take 回傳到目前為止寄給誰，並清空。
func (p *postbox) take() string {
	p.mu.Lock()
	defer p.mu.Unlock()
	out := strings.Join(p.to, " ")
	p.to = nil
	return out
}

// 帳本套件只認得幾個函式，真正的推播、寄信與註冊規則在這裡接上。接錯時，帳本自己的測試看不出來。
func TestLedgerNews(t *testing.T) {
	t.Parallel()
	s, mails := testdb.New(t), &postbox{}
	public, private, err := config.NewVAPIDKeys()
	if err != nil {
		t.Fatal(err)
	}
	a := testapp.New(t, s, testapp.Options{HTTP: mails, Env: map[string]string{
		"VAPID_PUBLIC_KEY": public, "VAPID_PRIVATE_KEY": private, "ASSETPILOT_GO_JOBS": config.JobPush,
		"EMAIL_PROVIDER_PRIMARY": "resend", "RESEND_API_KEY": "key", "RESEND_FROM_EMAIL": "AssetPilot <no-reply@example.test>", "APP_URL": "https://example.test",
	}})
	for _, id := range []string{"owner", "friend", "aunt"} {
		testapp.User(t, s, id, "")
		testdb.Exec(t, s, "UPDATE users SET email_verified_at = 1 WHERE id = $1", id)
	}
	var ledger struct {
		ID string `json:"id"`
	}
	if w := a.Do("owner", "POST", "/api/ledgers", map[string]string{"name": "我們家"}); w.Code >= 300 || json.Unmarshal(w.Body.Bytes(), &ledger) != nil {
		t.Fatalf("%d %s", w.Code, w.Body)
	}
	invite := func(user string) (id string) {
		t.Helper()
		w := a.Do("owner", "POST", "/api/ledgers/"+ledger.ID+"/members", map[string]string{"email": user + "@example.test", "role": "viewer"})
		a.Deps.Tasks.Wait()
		if w.Code != 201 || mails.take() != user+"@example.test" {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
		return testdb.One[string](t, s, "SELECT id FROM ledger_invitations WHERE email = $1", user+"@example.test")
	}
	join := func(user, id string) {
		t.Helper()
		if w := a.Do(user, "POST", "/api/ledgers/invitations/accept", map[string]string{"invitationId": id}); w.Code != 200 {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
		a.Deps.Tasks.Wait()
	}

	// 對方打開了通知：邀請一建立就登記要送。這個位址是內部網路，會被擋下，不會真的連線。
	testdb.Exec(t, s, `INSERT INTO web_push_subscriptions (id, user_id, endpoint, p256dh, auth, created_at, updated_at) VALUES ('p', 'friend', 'https://127.0.0.1/push', 'x', 'x', 1, 1)`)
	friend := invite("friend")
	if testdb.One[int](t, s, "SELECT count(*) FROM ledger_invitations WHERE notified_at > 0") != 1 {
		t.Error("邀請之後沒有馬上通知")
	}
	join("friend", friend)
	if got := mails.take(); got != "owner@example.test" {
		t.Errorf("擁有者沒有打開通知，要寄信告訴他。寄給 %q", got)
	}
	testdb.Exec(t, s, `INSERT INTO user_settings (user_id, push_ledger) VALUES ('owner', 0) ON CONFLICT (user_id) DO UPDATE SET push_ledger = 0`)
	join("aunt", invite("aunt"))
	if got := mails.take(); got != "" {
		t.Errorf("擁有者關掉了這種通知，仍寄給 %q", got)
	}

	// 登入頁說的「能不能建立帳號」要照站台真正的規則。
	testdb.Exec(t, s, "INSERT INTO system_bootstrap (id, token_hash, expires_at, completed_at) VALUES (1, 'h', 9999999999999, 1) ON CONFLICT (id) DO UPDATE SET completed_at = 1")
	testdb.Exec(t, s, "INSERT INTO ledger_invitations (id, ledger_id, email, role, token_hash, invited_by, created_at, expires_at) VALUES ('new', $1, 'new@example.test', 'viewer', encode(sha256(convert_to($2, 'UTF8')), 'hex'), 'owner', 1, 9999999999999)", ledger.ID, strings.Repeat("a", 64))
	for rule, want := range map[string]string{
		"public_registration = 1, allowed_registration_emails = ''":           `"canRegister":true`,
		"public_registration = 0, allowed_registration_emails = ''":           `"canRegister":false`,
		"public_registration = 1, allowed_registration_emails = 'vip@x.test'": `"canRegister":false`,
	} {
		testdb.Exec(t, s, "UPDATE system_settings SET "+rule)
		if w := a.Do("", "POST", "/api/ledgers/invitations/preview", map[string]string{"token": strings.Repeat("a", 64)}); w.Code != 200 || !strings.Contains(w.Body.String(), want) {
			t.Errorf("%s：%d %s", rule, w.Code, w.Body)
		}
	}
}
