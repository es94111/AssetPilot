package config

import "testing"

func TestMailLinkOrigin(t *testing.T) {
	for _, c := range []struct{ appURL, mode, want string }{
		{"https://example.test", "production", "https://example.test"},
		{"https://Example.test:443/app/?x=1#y", "production", "https://example.test"},
		{"https://example.test:8443", "", "https://example.test:8443"},
		{"http://example.test", "production", ""},
		{"http://example.test", "", ""}, // 沒有設定 NODE_ENV 時視為正式環境
		{"http://192.168.1.2:3000/", "development", "http://192.168.1.2:3000"},
		{"https://user@example.test", "production", ""},
		{"https://:pw@example.test", "development", ""},
		{"file:///untrusted", "test", ""},
		{"javascript:alert(1)", "test", ""},
		{"不是網址", "test", ""},
		{"", "production", ""},
		{"", "development", "http://localhost:3000"},
	} {
		if got := MailLinkOrigin(FromMap(map[string]string{"APP_URL": c.appURL, "NODE_ENV": c.mode})); got != c.want {
			t.Errorf("APP_URL=%q NODE_ENV=%q：%q，應為 %q", c.appURL, c.mode, got, c.want)
		}
	}
}
