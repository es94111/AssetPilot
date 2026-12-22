package parity

import (
	"fmt"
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
		if _, err := fmt.Fprintf(w, `{"id":%q,"createdAt":%d}`, id, len(id)); err != nil {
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
		{Name: "新增", Method: "POST", Path: "/api/a", Body: []byte(`{"n":1}`), Save: map[string]string{"a": "/id"}, Ignore: []string{"/createdAt"}},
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
	const same, good = `{"items":[{"x":null,"n":1}],"id":%q}`, "authToken=xyz; HttpOnly; Path=/"
	if d := run(same, good); d != "" {
		t.Errorf("相同內容不該有差異：%s", d)
	}
	for _, c := range []struct{ list, cookie, want string }{
		{`{"id":%q,"items":[{"n":1}]}`, good, "/items/0/x"},
		{`{"id":%q,"items":[{"n":"1","x":null}]}`, good, "/items/0/n"},
		{`{"id":%q,"items":[]}`, good, "/items"},
		{`{"id":%q,"items":null}`, good, "/items"},
		{same, "authToken=xyz; Path=/", "Set-Cookie"},
	} {
		if d := run(c.list, c.cookie); !strings.Contains(d, c.want) {
			t.Errorf("沒抓到 %s 的差異：%q", c.want, d)
		}
	}
}
