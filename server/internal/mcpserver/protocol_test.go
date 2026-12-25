package mcpserver

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/mcpauth"
	"github.com/es94111/AssetPilot/server/internal/parity"
)

// exchange 是一次完整的請求與 Node 的回應。
type exchange struct {
	Create  bool
	Note    bool
	Headers map[string]string
	Body    string
	Status  int
	Type    *string
	Out     string
}

// send 不經過憑證檢查，直接交給端點。真的開始查詢的工具以 DB 代替結果，和產生標準答案時相同。
func (x exchange) send(t *testing.T) *httptest.ResponseRecorder {
	t.Helper()
	r := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/api/mcp", strings.NewReader(x.Body))
	for name, value := range x.Headers {
		// 標頭在網路上是 Latin-1，前後的空白會先被去掉。
		raw := make([]byte, 0, len(value))
		for _, c := range strings.TrimSpace(value) {
			raw = append(raw, byte(c))
		}
		r.Header.Set(name, string(raw))
	}
	e := newEndpoint(&core.Deps{Log: quiet(t)}, &mcpauth.Credential{AllowCreate: x.Create, AllowUpdateNote: x.Note}, parity.NodeMCPVersion)
	e.run = func(*http.Request, *tool, arguments) (string, bool) { return "DB", true }
	w := httptest.NewRecorder()
	httpapi.Serve(quiet(t), func(r *http.Request) (*httpapi.Response, error) { return e.respond(r), nil })(w, r)
	return w
}

// AI 工具會記住工具的說明與參數，所以每個位元組都要和 Node 相同。INT-03、INT-04。
func TestProtocolMatchesNode(t *testing.T) {
	for _, name := range []string{"mcp-protocol", "mcp-arguments"} {
		wrong := 0
		for i, x := range golden.Load[exchange](t, name) {
			res := x.send(t)
			out := res.Body.String()
			kind := ""
			if x.Type != nil {
				kind = *x.Type
			}
			want := parity.MCPToolStream(x.Out)
			if res.Code == x.Status && res.Header().Get("Content-Type") == kind && out == want {
				continue
			}
			if wrong++; wrong <= 5 {
				t.Errorf("%s 第 %d 筆 %v\n%.600s\n得到 %d %s %.1500s\n應為 %d %s %.1500s", name, i, x.Headers, x.Body, res.Code, res.Header().Get("Content-Type"), out, x.Status, kind, want)
			}
		}
		if wrong > 0 {
			t.Errorf("%s 共有 %d 筆不同", name, wrong)
		}
	}
}
