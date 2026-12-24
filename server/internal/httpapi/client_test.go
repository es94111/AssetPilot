package httpapi

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/config"
)

func TestClientIPFunc(t *testing.T) {
	r := httptest.NewRequest("GET", "/", nil)
	r.Header.Set("X-Forwarded-For", "198.51.100.1, 203.0.113.7")
	for value, want := range map[string]string{"": "203.0.113.7", "false": "203.0.113.7", " TRUE ": "198.51.100.1", "1": "198.51.100.1", "on": "198.51.100.1", "yes": "198.51.100.1"} {
		if got := ClientIPFunc(config.FromMap(map[string]string{"TRUST_PROXY": value}))(r); got != want {
			t.Errorf("TRUST_PROXY=%q 得到 %s，應為 %s", value, got, want)
		}
	}
}

// Cloudflare 後面還有自己的代理時，X-Forwarded-For 的兩端都不能用：最後一段是內部位址，第一段可以造假。
func TestClientIPBehindCloudflare(t *testing.T) {
	clientIP := ClientIPFunc(config.FromMap(map[string]string{"TRUST_PROXY": " Cloudflare "}))
	for _, c := range []struct {
		name, connecting, want string
	}{
		{"IPv4", "198.51.100.9", "198.51.100.9"},
		{"IPv6 寫法統一", " 2001:DB8:0::1 ", "2001:db8::1"},
		{"IPv4 對應的 IPv6", "::ffff:198.51.100.9", "198.51.100.9"},
		{"沒有經過 Cloudflare", "", "10.42.0.7"},
		{"不是位址", "198.51.100.9, 203.0.113.7", "10.42.0.7"},
	} {
		r := httptest.NewRequest("GET", "/", nil)
		r.Header.Set("X-Forwarded-For", "203.0.113.66, 10.42.0.7")
		if c.connecting != "" {
			r.Header.Set("CF-Connecting-IP", c.connecting)
		}
		if got := clientIP(r); got != c.want {
			t.Errorf("%s：得到 %s，應為 %s", c.name, got, c.want)
		}
	}
	// 其他設定不看這個標頭，否則沒有使用 Cloudflare 的網站，訪客可以自己填。
	r := httptest.NewRequest("GET", "/", nil)
	r.Header.Set("X-Forwarded-For", "10.42.0.7")
	r.Header.Set("CF-Connecting-IP", "198.51.100.9")
	for _, value := range []string{"", "true"} {
		if got := ClientIPFunc(config.FromMap(map[string]string{"TRUST_PROXY": value}))(r); got != "10.42.0.7" {
			t.Errorf("TRUST_PROXY=%q 不應使用 CF-Connecting-IP，得到 %s", value, got)
		}
	}
}

func TestUserAgent(t *testing.T) {
	h := http.Header{}
	h.Set("User-Agent", "  Dart/3.9 (dart:io) ")
	if got := UserAgent(h); got != "Dart/3.9 (dart:io)" {
		t.Errorf("得到 %q", got)
	}
	h.Set("X-AssetPilot-Device-Id", " abc-123_<x>"+strings.Repeat("z", 80))
	if got := AppDeviceID(h); got != "abc-123_x"+strings.Repeat("z", 55) {
		t.Errorf("裝置識別碼 %q", got)
	}
	if got := UserAgent(h); got != "Dart/3.9 (dart:io) AssetPilotDeviceId/abc-123_x"+strings.Repeat("z", 55) {
		t.Errorf("得到 %q", got)
	}
	h.Set("User-Agent", strings.Repeat("\xe9", 500))
	if got := UserAgent(h); got != strings.Repeat("é", 400) {
		t.Errorf("應以字數截斷，得到 %d 位元組", len(got))
	}
}
