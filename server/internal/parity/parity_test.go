package parity

import (
	"bytes"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func fake(t *testing.T, id, list, cookie string) *httptest.Server {
	mux := http.NewServeMux()
	mux.HandleFunc("POST /api/a", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("Set-Cookie", cookie)
		w.WriteHeader(201)
		if _, err := fmt.Fprintf(w, `{"id":%q,"createdAt":1700000000000}`, id); err != nil {
			t.Error(err)
		}
	})
	mux.HandleFunc("GET /api/a/{id}", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		if r.PathValue("id") != id {
			w.WriteHeader(404)
			return
		}
		if _, err := fmt.Fprintf(w, list, id); err != nil {
			t.Error(err)
		}
	})
	return httptest.NewServer(mux)
}

func TestRun(t *testing.T) {
	cases := []Case{
		{Name: "新增", Method: "POST", Path: "/api/a", Body: []byte(`{"n":1}`), Save: map[string]string{"a": "/id"}, Timestamps: []string{"/createdAt"}},
		{Name: "讀取", Method: "GET", Path: "/api/a/{{a}}"},
	}
	run := func(list, cookie string) string {
		n := fake(t, "node-id-0001", `{"id":%q,"items":[{"n":1,"x":null}]}`, "authToken=abc; Path=/; HttpOnly; Expires=Tue, 22 Dec 2026 00:00:00 GMT")
		g := fake(t, "go-id-00000002", list, cookie)
		defer n.Close()
		defer g.Close()
		d, err := Run(&Side{Base: n.URL, HTTP: http.DefaultClient}, &Side{Base: g.URL, HTTP: http.DefaultClient}, cases)
		if err != nil {
			t.Fatal(err)
		}
		return strings.Join(d, "\n")
	}
	const same, good = `{"items":[{"x":null,"n":1}],"id":%q}`, "authToken=xyz; HttpOnly; Path=/; Expires=Tue, 22 Dec 2026 00:00:00 GMT"
	if d := run(same, good); d != "" {
		t.Errorf("相同內容不該有差異：%s", d)
	}
	for _, c := range []struct{ list, cookie, want string }{
		{`{"id":%q,"items":[{"n":1}]}`, good, "/items/0/x"},
		{`{"id":%q,"items":[{"n":"1","x":null}]}`, good, "/items/0/n"},
		{`{"id":%q,"items":[]}`, good, "/items"},
		{`{"id":%q,"items":null}`, good, "/items"},
		{same, "authToken=xyz; Path=/; Expires=Tue, 22 Dec 2026 00:00:00 GMT", "Set-Cookie"},
	} {
		if d := run(c.list, c.cookie); !strings.Contains(d, c.want) {
			t.Errorf("沒抓到 %s 的差異：%q", c.want, d)
		}
	}
}

// 只放行手續費晚一毫秒和版本多前進幾毫秒，其他時間差、其他欄位和一般交易都要算差異。
func TestAllowedDelays(t *testing.T) {
	const node = `{"isFxFee":true,"createdAt":1000,"updatedAt":1000,"amount":5}`
	for body, want := range map[string]string{
		`{"isFxFee":true,"createdAt":1000,"updatedAt":1050,"amount":5}`:   "",
		`{"isFxFee":true,"createdAt":1000,"updatedAt":1051,"amount":5}`:   "/updatedAt",
		`{"isFxFee":true,"createdAt":1000,"updatedAt":1000,"amount":7}`:   "/amount",
		`{"isFxFee":true,"createdAt":1000,"updatedAt":1000.5,"amount":5}`: "/updatedAt",
		`{"isFxFee":true,"createdAt":1001,"updatedAt":1001,"amount":5}`:   "",
		`{"isFxFee":true,"createdAt":1002,"updatedAt":1000,"amount":5}`:   "/createdAt",
		`{"isFxFee":true,"createdAt":1000,"updatedAt":999,"amount":5}`:    "/updatedAt",
		`{"isFxFee":true,"createdAt":"1001","updatedAt":1000,"amount":5}`: "/createdAt",
		`{"isFxFee":true,"createdAt":1000,"updatedAt":1000,"amount":6}`:   "/amount",
		`{"isFxFee":false,"createdAt":1001,"updatedAt":1000,"amount":5}`:  "/createdAt /isFxFee",
	} {
		var a, b any
		if err := errors.Join(json.Unmarshal([]byte(node), &a, ExactNumbers), json.Unmarshal([]byte(body), &b, ExactNumbers)); err != nil {
			t.Fatal(err)
		}
		var got []string
		walk("", a, b, func(field string, _, _ any) { got = append(got, field) })
		if strings.Join(got, " ") != want {
			t.Errorf("%s\n得到 %v，應為 %s", body, got, want)
		}
	}
}

// 只有列出的欄位可以換成別的訊息，而且兩邊都要有文字。
func TestReplacedMessages(t *testing.T) {
	const node = `{"error":"invalid byte sequence","code":"WriteFailed"}`
	for body, want := range map[string]int{
		`{"error":"資料含有無法儲存的內容","code":"WriteFailed"}`: 0, `{"error":"","code":"WriteFailed"}`: 1, `{"error":null,"code":"WriteFailed"}`: 1,
		`{"code":"WriteFailed"}`: 1, `{"error":"x","code":"Other"}`: 1,
	} {
		got, err := Run(responseSide(t, nil, node), responseSide(t, nil, body), []Case{{Name: "m", Method: "GET", Path: "/", Messages: []string{"/error"}}})
		if err != nil || len(got) != want {
			t.Errorf("%s 得到 %v %v", body, got, err)
		}
	}
}

// 只放行 Node 沒有、Go 有的指定欄位。
func TestAddedFields(t *testing.T) {
	const node = `{"list":[{"id":1},{"id":2}],"sum":{"a":1}}`
	for body, want := range map[string]int{
		`{"list":[{"id":1,"day":null},{"id":2,"day":3}],"sum":{"a":1,"b":true}}`: 0, node: 0,
		`{"list":[{"id":1,"other":1},{"id":2}],"sum":{"a":1}}`:       1,
		`{"list":[{"id":1,"day":1},{"id":3,"day":1}],"sum":{"a":2}}`: 2, `{"list":[{"day":1},{"id":2}],"sum":{"a":1}}`: 1,
		`{"list":[{"id":1},{"id":2}],"sum":{"a":1},"day":1}`: 1,
	} {
		added := []string{"/list/*/day", "/sum/b"}
		got, err := Run(responseSide(t, nil, node), responseSide(t, nil, body), []Case{{Name: "a", Method: "GET", Path: "/", Added: added}})
		if err != nil || len(got) != want {
			t.Errorf("%s 得到 %v %v", body, got, err)
		}
	}
	if got, err := Run(responseSide(t, nil, `{"day":1}`), responseSide(t, nil, `{}`), []Case{{Name: "a", Method: "GET", Path: "/", Added: []string{"/day"}}}); err != nil || len(got) != 1 {
		t.Errorf("Go 少了欄位仍是差異，得到 %v %v", got, err)
	}
	// 清單的最後可以多幾筆，前面的改了、少了或插在中間仍是差異。
	for body, want := range map[string]int{
		`{"apis":[{"n":"a"},{"n":"b"},{"n":"c"}]}`: 0, `{"apis":[{"n":"a"},{"n":"b"}]}`: 0,
		`{"apis":[{"n":"a"},{"n":"x"},{"n":"c"}]}`: 1, `{"apis":[{"n":"c"},{"n":"a"},{"n":"b"}]}`: 2, `{"apis":[{"n":"a"}]}`: 1,
	} {
		got, err := Run(responseSide(t, nil, `{"apis":[{"n":"a"},{"n":"b"}]}`), responseSide(t, nil, body), []Case{{Name: "a", Method: "GET", Path: "/", Added: []string{"/apis/+"}}})
		if err != nil || len(got) != want {
			t.Errorf("%s 得到 %v %v", body, got, err)
		}
	}
}

// 刻意改變的金額只放行指定的位置，而且兩邊都要是數字。
func TestChangedNumbers(t *testing.T) {
	const node = `{"sections":[{"values":[1,2]},{"values":[3]}]}`
	for body, want := range map[string]int{
		`{"sections":[{"values":[9,2.5]},{"values":[3]}]}`: 0, `{"sections":[{"values":[1,2]},{"values":[4]}]}`: 1,
		`{"sections":[{"values":[null,2]},{"values":[3]}]}`: 1, `{"sections":[{"values":["1",2]},{"values":[3]}]}`: 1, `{"sections":[{"values":[1]},{"values":[3]}]}`: 1,
	} {
		got, err := Run(responseSide(t, nil, node), responseSide(t, nil, body), []Case{{Name: "c", Method: "GET", Path: "/", Changed: []string{"/sections/0/values/*"}}})
		if err != nil || len(got) != want {
			t.Errorf("%s 得到 %v %v", body, got, err)
		}
	}
}

func TestExpectedStatusAndInputs(t *testing.T) {
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Cookie") != "authToken=fixture" {
			t.Error("test session missing")
		}
		w.WriteHeader(401)
	}))
	defer s.Close()
	side := func() *Side {
		return &Side{Base: s.URL, HTTP: s.Client(), Inputs: map[string]string{"ownerToken": "fixture"}}
	}
	c := Case{Name: "both denied", Method: "GET", Path: "/api/accounts", Headers: map[string]string{"Cookie": "authToken={{ownerToken}}"}, ExpectStatus: 200}
	if _, err := Run(side(), side(), []Case{c}); err == nil || !strings.Contains(err.Error(), "401") {
		t.Fatalf("matching wrong responses passed: %v", err)
	}
	c.ExpectStatus = 401
	if d, err := Run(side(), side(), []Case{c}); err != nil || len(d) > 0 {
		t.Fatalf("valid denial did not match: %v %v", d, err)
	}
	c.Headers["Cookie"] = "authToken={{unknownToken}}"
	if _, err := Run(side(), side(), []Case{c}); err == nil {
		t.Fatal("missing input accepted")
	}
}

func TestTimestampFormats(t *testing.T) {
	for _, v := range []any{nil, "bad", true, jsontext.Value("1.5"), jsontext.Value("1700000000"), jsontext.Value("1700000000000.00001")} {
		if validTime(v) {
			t.Errorf("invalid timestamp %v", v)
		}
	}
	for _, v := range []any{jsontext.Value("1700000000000"), "2026-01-01T01:30:00+08:00"} {
		if !validTime(v) {
			t.Errorf("valid timestamp %v", v)
		}
	}
}

func TestPointerAndFileResponse(t *testing.T) {
	obj := map[string]any{"a/b": []any{map[string]any{"~x": "value"}}}
	if got, ok := lookup(obj, "/a~1b/0/~0x"); !ok || got != "value" {
		t.Fatalf("array pointer: %v %v", got, ok)
	}
	for _, bad := range []string{"a~1b", "/a~1b/-1", "/a~1b/1", "/a~1b/00", "/a~1b/+0", "/a~1b/-"} {
		if _, ok := lookup(obj, bad); ok {
			t.Errorf("accepted invalid pointer %q", bad)
		}
	}
}

func TestRawAndExpectedValues(t *testing.T) {
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		buf, err := io.ReadAll(r.Body)
		if err != nil || !bytes.Equal(buf, []byte{0, 1, 255}) || r.Header.Get("Content-Type") != "application/octet-stream" {
			t.Error("changed upload")
		}
		if _, err := fmt.Fprint(w, `{"items":[{"count":1}]}`); err != nil {
			t.Error(err)
		}
	}))
	defer s.Close()
	side := &Side{Base: s.URL, HTTP: s.Client()}
	c := Case{Name: "upload", Method: "POST", Path: "/api/file", Raw: []byte{0, 1, 255}, Headers: map[string]string{"Content-Type": "application/octet-stream"}, Expect: map[string]any{"/items/0/count": jsontext.Value("1.00")}}
	if _, err := side.send(c); err != nil {
		t.Fatal(err)
	}
	c.Expect["/items/0/count"] = "1"
	if _, err := side.send(c); err == nil {
		t.Error("wrong type passed")
	}
	c.Body = []byte("{}")
	if _, err := side.send(c); err == nil {
		t.Error("ambiguous upload passed")
	}
}

func TestIssuedCredentials(t *testing.T) {
	for _, tc := range []struct{ kind, prefix, field, object, short string }{
		{"webhook", "whsec_", "secret", "subscription", "secretPrefix"},
		{"api", "ap_api_", "secret", "token", "prefix"},
		{"mcp", "ap_mcp_", "token", "credential", ""},
	} {
		t.Run(tc.kind, func(t *testing.T) {
			start := func(fill string, wrong bool) *Side {
				value := tc.prefix + strings.Repeat(fill, 43)
				prefix := value[:14]
				if tc.short == "" {
					prefix = ""
				}
				if wrong {
					prefix = "wrong"
				}
				srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
					if _, err := fmt.Fprintf(w, `{%q:%q,%q:{%q:%q}}`, tc.field, value, tc.object, tc.short, prefix); err != nil {
						t.Error(err)
					}
				}))
				t.Cleanup(srv.Close)
				return &Side{Base: srv.URL, HTTP: srv.Client()}
			}
			c := Case{Name: "issue", Method: "POST", Path: "/api/test", Issued: tc.kind}
			if tc.short != "" {
				c.Save = map[string]string{"prefix": "/" + tc.object + "/" + tc.short}
			}
			a, b := start("A", false), start("E", false)
			if diffs, err := Run(a, b, []Case{c}); err != nil || len(diffs) != 0 {
				t.Fatalf("valid test values: %v %d", err, len(diffs))
			}
			if _, err := Run(a, a, []Case{c}); err == nil {
				t.Fatal("same secret accepted")
			}
			if _, err := Run(a, start("!", false), []Case{c}); err == nil {
				t.Fatal("malformed secret accepted")
			}
			if tc.short != "" {
				if _, err := Run(a, start("E", true), []Case{c}); err == nil {
					t.Fatal("wrong prefix accepted")
				}
			}
		})
	}
}

func TestEmptyResponse(t *testing.T) {
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/empty" {
			w.WriteHeader(http.StatusOK)
			return
		}
		_, _ = w.Write([]byte("private"))
	}))
	defer s.Close()
	side := &Side{Base: s.URL, HTTP: s.Client()}
	c := Case{Name: "empty", Method: "POST", Path: "/empty", ExpectStatus: 200, ExpectEmpty: true}
	if _, err := side.send(c); err != nil {
		t.Fatal(err)
	}
	c.Path = "/unexpected"
	if _, err := side.send(c); err == nil || strings.Contains(err.Error(), "private") {
		t.Fatalf("unexpected response content should fail without echoing it: %v", err)
	}
}

// MCP 工具的結果是包在文字裡的 JSON，新增的識別碼要從裡面取出。
func TestLookupText(t *testing.T) {
	v := map[string]any{"text": `{"a":{"id":"x"}}`, "plain": "不是 JSON", "id": "y"}
	for ptr, want := range map[string]any{"/id": "y", "/text|/a/id": "x", "/text|/b": nil, "/text|/id": nil, "/plain|/id": nil, "/none|/id": nil} {
		if got, ok := lookupText(v, ptr); got != want || ok != (want != nil) {
			t.Errorf("%s 得到 %v %v", ptr, got, ok)
		}
	}
}
