package parity

import (
	"encoding/json/v2"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func responseSide(t *testing.T, headers http.Header, body string) *Side {
	t.Helper()
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		for k, values := range headers {
			for _, v := range values {
				w.Header().Add(k, v)
			}
		}
		if _, err := io.WriteString(w, body); err != nil {
			t.Error(err)
		}
	}))
	t.Cleanup(s.Close)
	return &Side{Base: s.URL, HTTP: s.Client()}
}

func TestRepeatedResponseHeaders(t *testing.T) {
	for _, name := range compared {
		t.Run(name, func(t *testing.T) {
			left := responseSide(t, http.Header{name: {"first", "second"}}, "{}")
			for _, values := range [][]string{{"first"}, {"first", "other"}} {
				right := responseSide(t, http.Header{name: values}, "{}")
				d, err := Run(left, right, []Case{{Name: "header", Method: "GET", Path: "/"}})
				if err != nil || len(d) != 1 || !strings.Contains(d[0], name) {
					t.Fatalf("missed repeated %s: %v, %v", name, d, err)
				}
			}
		})
	}
}

func TestResponseCookies(t *testing.T) {
	const expiry = "Tue, 22 Dec 2026 00:00:00 GMT"
	const cookie = "authToken=synthetic-left; Path=/Account; HttpOnly; SameSite=Strict; Expires=" + expiry
	const other = "authToken=synthetic-right; samesite=strict; httponly; path=/Account; expires=" + expiry
	left := responseSide(t, http.Header{"Set-Cookie": {cookie, "language=en; Path=/"}}, "{}")
	for _, tc := range []struct {
		name, replacement string
		equal             bool
	}{
		{"attribute order and nonempty values", other, true},
		{"case sensitive path", strings.Replace(other, "/Account", "/account", 1), false},
		{"missing expiry", strings.TrimSuffix(other, "; expires="+expiry), false},
		{"different expiry", strings.Replace(other, "00:00:00", "00:01:00", 1), false},
		{"empty value", strings.Replace(other, "synthetic-right", "", 1), false},
		{"quoted empty value", strings.Replace(other, "synthetic-right", `""`, 1), false},
		{"missing flag", strings.Replace(other, "; httponly", "", 1), false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			right := responseSide(t, http.Header{"Set-Cookie": {"language=fr; Path=/", tc.replacement}}, "{}")
			d, err := Run(left, right, []Case{{Name: "cookie", Method: "GET", Path: "/"}})
			if err != nil || (len(d) == 0) != tc.equal || strings.Contains(strings.Join(d, " "), "synthetic-") {
				t.Fatalf("unexpected cookie comparison, differences=%d err=%v", len(d), err)
			}
		})
	}
}

func TestFixedClockTimestamps(t *testing.T) {
	c := Case{Name: "clock", Method: "GET", Path: "/", Timestamps: []string{"/updatedAt"}}
	const body = `{"updatedAt":1700000000000}`
	left := responseSide(t, nil, body)
	right := responseSide(t, nil, `{"updatedAt":1700000000001}`)
	d, err := Run(left, right, []Case{c})
	if err != nil || len(d) != 1 || !strings.Contains(d[0], "/updatedAt") {
		t.Fatalf("different timestamps passed: %v %v", d, err)
	}
	for _, invalid := range []string{`{}`, `{"updatedAt":null}`, `{"updatedAt":42}`, `{"updatedAt":"invalid"}`} {
		side := responseSide(t, nil, invalid)
		if _, err := Run(side, side, []Case{c}); err == nil {
			t.Error("matching invalid timestamps passed")
		}
	}
}

func TestMalformedCookies(t *testing.T) {
	for _, line := range []string{"invalid", "auth=synthetic; Expires=invalid"} {
		side := responseSide(t, http.Header{"Set-Cookie": {line}}, "{}")
		_, err := Run(side, side, []Case{{Name: "cookie", Method: "GET", Path: "/"}})
		if err == nil || !strings.Contains(err.Error(), "Set-Cookie") || strings.Contains(err.Error(), "synthetic") {
			t.Fatalf("invalid cookie must fail without printing its value: %v", err)
		}
	}
}

func TestExactResponseNumbers(t *testing.T) {
	for _, tc := range []struct {
		left, right string
		equal       bool
	}{
		{"9007199254740992", "9007199254740993", false},
		{"1", "1.00000000000000001", false},
		{"0", "1e-400", false},
		{"-0", "0", true},
		{"1.00", "1e0", true},
		{"1", `"1"`, false},
	} {
		t.Run(tc.left+" vs "+tc.right, func(t *testing.T) {
			left := responseSide(t, nil, `{"items":[{"amount":`+tc.left+`}]}`)
			right := responseSide(t, nil, `{"items":[{"amount":`+tc.right+`}]}`)
			d, err := Run(left, right, []Case{{Name: "amount", Method: "GET", Path: "/"}})
			if err != nil || (len(d) == 0) != tc.equal || (!tc.equal && !strings.Contains(d[0], "/items/0/amount")) {
				t.Fatalf("unexpected amount comparison: %v %v", d, err)
			}
		})
	}
}

func TestMaskingKeepsExactNumbers(t *testing.T) {
	const amount = "9007199254740993"
	filtered, _, valid := identityResponse(&http.Response{}, []byte(`{"nonce":"BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB","amount":`+amount+`}`), "nonce")
	if !valid || !strings.Contains(string(filtered), amount) {
		t.Error("masking rounded an unrelated number")
	}
}

func TestExactNumericExpectation(t *testing.T) {
	var c Case
	if err := json.Unmarshal([]byte(`{"method":"GET","path":"/","expect":{"/amount":9007199254740993}}`), &c, ExactNumbers); err != nil {
		t.Fatal(err)
	}
	if _, err := responseSide(t, nil, `{"amount":9007199254740992}`).send(c); err == nil {
		t.Error("an adjacent integer passed the expectation")
	}
	if _, err := responseSide(t, nil, `{"amount":9007199254740993.0}`).send(c); err != nil {
		t.Fatal(err)
	}
}
