package adminsystem_test

import (
	"encoding/json"
	"io"
	"net/http"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 對應 tests/lib/lineRetirement.test.ts 的「admin email status and test delivery use supported providers」。
func TestEmailProvidersAndTestMail(t *testing.T) {
	s := open(t, testdb.New(t), map[string]string{"EMAIL_PROVIDER_PRIMARY": "resend", "RESEND_API_KEY": "test-key", "RESEND_FROM_EMAIL": "reports@example.test"})
	s.want("root", "GET", "/api/admin/email-providers", "", 200, `{"primary":"resend","fallback":"","configured":{"smtp":false,"resend":true}}`)

	var sent struct {
		To      []string `json:"to"`
		Subject string   `json:"subject"`
		HTML    string   `json:"html"`
		Text    string   `json:"text"`
		Images  []any    `json:"attachments"`
	}
	s.mail = func(r *http.Request) (*http.Response, error) {
		b, err := io.ReadAll(r.Body)
		if err != nil || json.Unmarshal(b, &sent) != nil {
			t.Errorf("寄信請求不是 JSON：%s", b)
		}
		return reply(200, `{"id":"m1"}`), nil
	}
	s.want("root", "POST", "/api/admin/test-email", "", 200, `{"success":true,"provider":"resend","to":"root@example.test"}`)
	if len(sent.To) != 1 || sent.To[0] != "root@example.test" || sent.Subject != "寄信設定成功了｜AssetPilot 測試信" ||
		!strings.Contains(sent.HTML, "root@example.test") || !strings.Contains(sent.Text, "APP_URL") || len(sent.Images) != 1 {
		t.Errorf("寄出 %+v", sent)
	}

	s.mail = func(*http.Request) (*http.Response, error) {
		return reply(403, `{"message":"API key is invalid"}`), nil
	}
	s.want("root", "POST", "/api/admin/test-email", "", 500, fail("API key is invalid"))

	testdb.Exec(t, s.db, "UPDATE users SET email = '' WHERE id = 'root'")
	before := s.sent.Load()
	s.want("root", "POST", "/api/admin/test-email", "", 400, fail("目前管理員未設定 Email，無法寄送測試信"))
	if s.sent.Load() != before {
		t.Error("沒有 Email 時不應連線到寄信服務")
	}
}

func TestMailNotConfigured(t *testing.T) {
	s := open(t, testdb.New(t), map[string]string{"EMAIL_PROVIDER_PRIMARY": "resend", "RESEND_API_KEY": "test-key"})
	s.want("root", "GET", "/api/admin/email-providers", "", 200, `{"primary":"","fallback":"","configured":{"smtp":false,"resend":false}}`)
	s.want("root", "POST", "/api/admin/test-email", "", 503, fail("寄信服務未設定（請設定 EMAIL_PROVIDER_PRIMARY 環境變數）"))
	if strings.Contains(s.log.String(), "test-key") {
		t.Error("紀錄裡不應出現金鑰")
	}
}
