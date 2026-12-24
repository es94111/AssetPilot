package httpapi

import (
	"net/http"
	"testing"
)

func TestHeader(t *testing.T) {
	h := http.Header{}
	if got := Header(h, "Origin"); got != "" {
		t.Errorf("沒有標頭時得到 %q", got)
	}
	for _, name := range []string{"Origin", "User-Agent", "X-Ledger-Id"} {
		h.Add(name, "a")
		h.Add(name, "b")
	}
	h.Set("X-Name", "caf\xc3\xa9 \xff")
	for name, want := range map[string]string{
		"origin": "a, b", "x-ledger-id": "a, b", "user-agent": "a",
		"x-name": "cafÃ© ÿ", // Node 不會把 UTF-8 還原成文字
	} {
		if got := Header(h, name); got != want {
			t.Errorf("%s 得到 %q，應為 %q", name, got, want)
		}
	}
}
