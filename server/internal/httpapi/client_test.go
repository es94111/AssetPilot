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
	h.Set("User-Agent", strings.Repeat("中", 500))
	if got := UserAgent(h); got != strings.Repeat("中", 400) {
		t.Errorf("應以 UTF-16 字數截斷，得到 %d 位元組", len(got))
	}
}
