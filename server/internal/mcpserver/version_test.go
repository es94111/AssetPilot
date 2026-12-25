package mcpserver

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// ChatGPT 等工具會顯示這個版號，發布新版後要跟著變。以前一直寫死 1.0.0。
func TestVersionFollowsRelease(t *testing.T) {
	db := testdb.New(t)
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "changelog.json"), []byte(`{"currentVersion":"8.1.0","releases":[]}`), 0o600); err != nil {
		t.Fatal(err)
	}
	t.Chdir(dir)
	s := setup(t, db)
	w := httptest.NewRecorder()
	const hello = `{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"c","version":"1"}}}`
	s.ServeHTTP(w, request(http.MethodPost, hello, headers("u")))
	if w.Code != 200 || !strings.Contains(w.Body.String(), `"serverInfo":{"name":"assetpilot-mcp","version":"8.1.0"}`) {
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
}
