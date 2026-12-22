package main

import (
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestRejectUnsafeTargetAndIncompleteSuite(t *testing.T) {
	const valid = `{"name":"status","method":"GET","path":"/api/health","expectStatus":200}`
	for _, data := range []string{
		`{"left":9999,"right":9999,"cases":[` + valid + `]}`,
		`{"left":9999,"right":80,"cases":[` + valid + `]}`,
		`{"left":9999,"right":8888,"cases":[]}`,
		`{"left":9999,"right":8888,"cases":[{"name":"bad","method":"GET","path":"/api/health"}]}`,
		`{"left":9999,"right":8888,"cases":[` + strings.Replace(valid, "/api/health", "//host", 1) + `]}`,
		`{"left":9999,"right":8888,"cases":[` + strings.Replace(valid, "expectStatus", "status", 1) + `]}`,
	} {
		if err := run(strings.NewReader(data)); err == nil || strings.Contains(err.Error(), "dial tcp") {
			t.Errorf("should stop before sending: %v", err)
		}
	}
}

func TestCompareRedirectWithoutFollowingOrPrintingCredentials(t *testing.T) {
	server := func(location string) int {
		s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/test" {
				t.Error("followed redirect")
			}
			w.Header().Set("Location", location)
			w.WriteHeader(302)
		}))
		t.Cleanup(s.Close)
		return s.Listener.Addr().(*net.TCPAddr).Port
	}
	left := server("/one?code=private")
	compare := func(right int) error {
		return run(strings.NewReader(fmt.Sprintf(`{"left":%d,"right":%d,"cases":[{"name":"test","method":"GET","path":"/api/test","expectStatus":302}]}`, left, right)))
	}
	if err := compare(server("/one?code=private")); err != nil {
		t.Fatal(err)
	}
	if err := compare(server("/two?code=private")); err == nil || !strings.Contains(err.Error(), "Location") || strings.Contains(err.Error(), "private") {
		t.Fatalf("unsafe difference: %v", err)
	}
}
