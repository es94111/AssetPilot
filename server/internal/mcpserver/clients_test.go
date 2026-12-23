package mcpserver

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os/exec"
	"strings"
	"testing"

	"github.com/modelcontextprotocol/go-sdk/mcp"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type withToken struct{ token string }

func (c withToken) RoundTrip(r *http.Request) (*http.Response, error) {
	r = r.Clone(r.Context())
	r.Header.Set("Authorization", "Bearer "+c.token)
	return http.DefaultTransport.RoundTrip(r)
}

func serve(t *testing.T) (*site, string) {
	t.Helper()
	s := setup(t, testdb.New(t))
	seed(s)
	server := httptest.NewServer(s)
	t.Cleanup(server.Close)
	return s, server.URL + "/api/mcp"
}

// INT-04：Node 支援的每一個版本都能連線、列出工具並新增交易。
// 官方 Go 用戶端不認得 2024-10-07，另外直接送出請求。
func TestEveryVersionConnects(t *testing.T) {
	s, url := serve(t)
	for _, version := range supportedVersions {
		before := s.count("transactions")
		if version == "2024-10-07" {
			h := headers("u")
			body := fmt.Sprintf(`{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":%q,"capabilities":{},"clientInfo":{"name":"old","version":"1"}}}`, version)
			w := httptest.NewRecorder()
			s.ServeHTTP(w, request(http.MethodPost, body, h))
			if !strings.Contains(w.Body.String(), `"protocolVersion":"2024-10-07"`) {
				t.Errorf("%s 協商得到 %s", version, w.Body)
			}
			h["MCP-Protocol-Version"] = version
			w = httptest.NewRecorder()
			s.ServeHTTP(w, request(http.MethodPost, callBody("create_transaction", obj{"type": "income", "amount": 5, "accountId": "bank"}), h))
			if text, failed := result(t, w); failed {
				t.Errorf("%s 新增失敗：%s", version, text)
			}
		} else {
			transport := &mcp.StreamableClientTransport{Endpoint: url, HTTPClient: &http.Client{Transport: withToken{"ap_mcp_u"}}, MaxRetries: -1}
			session, err := mcp.NewClient(&mcp.Implementation{Name: "test", Version: "1"}, nil).Connect(t.Context(), transport, &mcp.ClientSessionOptions{ProtocolVersion: version})
			if err != nil {
				t.Errorf("%s 無法連線：%v", version, err)
				continue
			}
			if got := session.InitializeResult().ProtocolVersion; got != version {
				t.Errorf("要求 %s，協商得到 %s", version, got)
			}
			list, err := session.ListTools(t.Context(), nil)
			if err != nil || len(list.Tools) != len(catalog) {
				t.Errorf("%s 的工具清單 %v %v", version, list, err)
			}
			created, err := session.CallTool(t.Context(), &mcp.CallToolParams{Name: "create_transaction", Arguments: obj{"type": "income", "amount": 5, "accountId": "bank"}})
			if err != nil || created.IsError {
				t.Errorf("%s 新增失敗：%v %v", version, created, err)
			}
			if err := session.Close(); err != nil {
				t.Errorf("%s 結束連線：%v", version, err)
			}
		}
		if n := s.count("transactions"); n != before+1 {
			t.Errorf("%s 新增了 %d 筆", version, n-before)
		}
	}
}

// 大部分 AI 工具用的是官方 Node 用戶端，直接拿它來連。
func TestNodeClientConnects(t *testing.T) {
	_, url := serve(t)
	cmd := exec.CommandContext(t.Context(), "node", "server/testdata/mcpserver-client.mjs", url, "ap_mcp_u")
	cmd.Dir = "../../.."
	out, err := cmd.Output()
	if err != nil {
		t.Fatalf("%v\n%s", err, out)
	}
	var v struct {
		Server       implementation `json:"server"`
		Capabilities obj            `json:"capabilities"`
		Version      string         `json:"version"`
		Tools        []string       `json:"tools"`
		Created      toolResult     `json:"created"`
	}
	if err := json.Unmarshal(out, &v); err != nil {
		t.Fatal(err)
	}
	if v.Server != (implementation{serverName, serverVersion}) || v.Version != supportedVersions[0] || len(v.Tools) != len(catalog) || len(v.Capabilities) != 1 || v.Created.IsError || len(v.Created.Content) != 1 {
		t.Errorf("得到 %s", out)
	}
}

// 內容剛好 4 MiB 可以處理，多一個位元組就拒絕。
func TestBodyLimit(t *testing.T) {
	s := setup(t, testdb.New(t))
	ping := `{"jsonrpc":"2.0","id":1,"method":"ping"}`
	for extra, want := range []int{http.StatusOK, http.StatusRequestEntityTooLarge} {
		w := httptest.NewRecorder()
		s.ServeHTTP(w, request(http.MethodPost, ping+strings.Repeat(" ", maxBody-len(ping)+extra), headers("u")))
		if w.Code != want {
			t.Errorf("多 %d 個位元組時得到 %d，應為 %d", extra, w.Code, want)
		}
	}
	w := httptest.NewRecorder()
	s.ServeHTTP(w, request(http.MethodPost, "\ufeff"+strings.Replace(ping, "ping", "p\xff", 1), headers("u"))) // 壞字元換成 U+FFFD，不是格式錯誤
	if !strings.Contains(w.Body.String(), "Method not found") {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
}
