package apitoken

import (
	"encoding/json"
	"errors"
	"net/http/httptest"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

func TestScopesMatchNode(t *testing.T) {
	for _, c := range golden.Load[struct {
		Raw         any
		Out, Column []Scope
		Error, Code string
		Status      int
		Stored      string
	}](t, "api-token-scopes") {
		got, err := ParseScopes(c.Raw)
		var e *Error
		if errors.As(err, &e) {
			if e.Message != c.Error || e.Code != c.Code || e.Status != c.Status {
				t.Errorf("%#v 得到 %+v，應為 %s %s", c.Raw, e, c.Code, c.Error)
			}
		} else if err != nil || c.Error != "" || !slices.Equal(got, c.Out) || got == nil {
			t.Errorf("%#v 得到 %q %v，應為 %q %s", c.Raw, got, err, c.Out, c.Error)
		}
		if got := storedScopes(c.Stored); !slices.Equal(got, c.Column) {
			t.Errorf("資料庫的 %q 讀成 %q，應為 %q", c.Stored, got, c.Column)
		}
	}
}

func TestHashMatchesNode(t *testing.T) {
	// tests/lib/apiTokenCore.test.ts 的公開測試向量。
	if hashToken("ap_api_AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8") != "40f88603d975b6540aa4de1b6074e9b2baa6626f20e2ff4e8a6b3c1a1996973f" {
		t.Error("雜湊方式改變，現有權杖會全部失效")
	}
	for _, c := range golden.Load[struct{ Token, Hash, Prefix, Header, Bearer string }](t, "api-token-hash") {
		if got := hashToken(c.Token); got != c.Hash {
			t.Errorf("%q 的雜湊是 %s，應為 %s", c.Token, got, c.Hash)
		}
		if c.Prefix != "" && displayPrefix(c.Token) != c.Prefix {
			t.Errorf("%q 的前綴是 %q，應為 %q", c.Token, displayPrefix(c.Token), c.Prefix)
		}
		r := httptest.NewRequest("GET", "/", nil)
		r.Header.Set("Authorization", c.Header)
		if got := bearer(r); got != c.Bearer {
			t.Errorf("%q 取出 %q，應為 %q", c.Header, got, c.Bearer)
		}
	}
}

func TestExpiryMatchesNode(t *testing.T) {
	for _, c := range golden.Load[struct {
		Value any
		MS    *float64
		ISO   string
	}](t, "api-token-expiry") {
		got, ok := parseDate(c.Value)
		if ok != (c.MS != nil) || ok && float64(got) != *c.MS {
			t.Errorf("%#v 得到 %d %v，應為 %v", c.Value, got, ok, c.MS)
			continue
		}
		if ok && c.ISO != "" && isoTime(got) != c.ISO {
			t.Errorf("%d 寫成 %s，應為 %s", got, isoTime(got), c.ISO)
		}
	}
}

// 有時間但沒有時區時，JavaScript 用伺服器當地時間。
func TestExpiryLocalTime(t *testing.T) {
	want := time.Date(2027, 3, 4, 5, 6, 0, 0, time.Local).UnixMilli()
	for _, text := range []string{"2027-03-04T05:06", "2027-03-04 05:06:00"} {
		if got, ok := parseDate(text); !ok || got != want {
			t.Errorf("%q 得到 %d %v，應為 %d", text, got, ok, want)
		}
	}
	for _, text := range []string{"2027/03/04", "Apr 29 2027", " 2027-03-04", ""} {
		if _, ok := parseDate(text); ok {
			t.Errorf("%q 應視為無效", text)
		}
	}
}

func TestReadBodyMatchesNode(t *testing.T) {
	for _, c := range golden.Load[struct {
		Text   string
		Size   int
		Unit   string
		Fill   int
		Body   map[string]any
		Status int
		Error  string
	}](t, "api-json-body") {
		if c.Size > 0 {
			units := (c.Size - 8) / len(c.Unit)
			c.Text = `{"a":"` + strings.Repeat(c.Unit, units) + strings.Repeat("b", c.Size-8-units*len(c.Unit)) + `"}`
		}
		got, err := ReadBody(httptest.NewRequest("POST", "/", strings.NewReader(c.Text)))
		var reject *httpapi.RejectError
		switch {
		case errors.As(err, &reject):
			if reject.Response.Status != c.Status || string(reject.Response.Body) != c.Error || reject.Response.Header.Get("Cache-Control") != "no-store" {
				t.Errorf("%.80q 得到 %d %s，應為 %d %s", c.Text, reject.Response.Status, reject.Response.Body, c.Status, c.Error)
			}
		case err != nil || c.Status != 0:
			t.Errorf("%.80q（%d 位元組）得到 %v，應為 %d", c.Text, len(c.Text), err, c.Status)
		case c.Size == 0 && !(len(got) == 0 && len(c.Body) == 0) && !reflect.DeepEqual(map[string]any(got), c.Body):
			t.Errorf("%.80q 得到 %v，應為 %v", c.Text, got, c.Body)
		}
	}
}

// 看不懂的位元組會先換成 3 個位元組的 U+FFFD，再計算大小。
func TestReadBodyCountsDecodedText(t *testing.T) {
	body := func(n int) error {
		_, err := ReadBody(httptest.NewRequest("POST", "/", strings.NewReader(`{"a":"`+strings.Repeat("\xff", n)+`"}`)))
		return err
	}
	if err := body((maxBody - 8) / 3); err != nil {
		t.Error(err)
	}
	if body((maxBody-8)/3+1) == nil {
		t.Error("解碼後超過 64 KiB 應拒絕")
	}
}

func TestLedgerIDMatchesNode(t *testing.T) {
	for _, c := range golden.Load[struct {
		Header, Query string
		Body          json.RawMessage
		All           []string
		Out           string
	}](t, "api-ledger-id") {
		r := httptest.NewRequest("GET", "/api/v1/accounts", nil)
		r.URL.RawQuery = strings.TrimPrefix(c.Query, "?")
		r.Header.Set("X-Ledger-Id", c.Header)
		var body jsin.Body
		if len(c.Body) > 0 {
			if err := json.Unmarshal(c.Body, &body); err != nil {
				t.Fatal(err)
			}
		}
		if got := RequestedLedgerID(r, body); got != c.Out {
			t.Errorf("標頭 %q 網址 %q 本文 %s 得到 %q，應為 %q", c.Header, c.Query, c.Body, got, c.Out)
		}
		if got := QueryValues(r, "ledgerId"); !slices.Equal(got, c.All) {
			t.Errorf("%q 得到 %q，應為 %q", c.Query, got, c.All)
		}
	}
}
