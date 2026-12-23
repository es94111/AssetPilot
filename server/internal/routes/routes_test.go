package routes

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// 不在 asset_openapi.yaml 內的端點，見計畫書第 3 節。
var undocumented = map[string]bool{
	"GET /.well-known/oauth-authorization-server":           true,
	"OPTIONS /.well-known/oauth-authorization-server":       true,
	"GET /.well-known/oauth-protected-resource":             true,
	"OPTIONS /.well-known/oauth-protected-resource":         true,
	"GET /.well-known/oauth-protected-resource/api/mcp":     true,
	"OPTIONS /.well-known/oauth-protected-resource/api/mcp": true,
	"POST /monitoring": true,
}

// 所有登記的路由必須彼此不衝突，而且是現有 API 的一部分。改寫期間不加新 API。
func TestRegisteredOperationsExist(t *testing.T) {
	rt := httpapi.NewRouter("all", http.NotFoundHandler())
	Register(rt, &core.Deps{}) // 同一個操作登記兩次，或樣式互相衝突時，標準庫會直接 panic
	known := documented(t)
	for _, op := range rt.Owned() {
		if !known[shape(op)] && !undocumented[op] {
			t.Errorf("%s 不在 asset_openapi.yaml，也不是已知的例外", op)
		}
	}
}

// 還在 Next.js 的操作不能被 Go 的樣式接走，例如 /api/accounts/export 不是編號叫 export 的帳戶。
func TestNodeOperationsAreNotShadowed(t *testing.T) {
	rt := httpapi.NewRouter("all", http.NotFoundHandler())
	Register(rt, &core.Deps{})
	for op := range documented(t) {
		method, path, _ := strings.Cut(op, " ")
		r := httptest.NewRequest(method, strings.ReplaceAll(path, "{}", "x"), nil)
		if pattern := rt.Match(r); pattern != "" && shape(pattern) != op {
			t.Errorf("%s 會被 Go 的 %s 接走，請加進 pending", op, pattern)
		}
	}
	for _, pattern := range pending {
		if !documented(t)[shape(pattern)] {
			t.Errorf("pending 的 %s 不在 asset_openapi.yaml", pattern)
		}
	}
}

var parameter = regexp.MustCompile(`\{[^}]*\}`)

// 參數名稱可以不同，例如 {id} 與 {accountId}。
func shape(op string) string { return parameter.ReplaceAllString(op, "{}") }

func documented(t *testing.T) map[string]bool {
	t.Helper()
	b, err := os.ReadFile(filepath.Join("..", "..", "..", "asset_openapi.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	methods := map[string]bool{"get": true, "post": true, "put": true, "patch": true, "delete": true, "options": true, "head": true}
	ops, path, inPaths := map[string]bool{}, "", false
	for line := range strings.Lines(string(b)) {
		line = strings.TrimRight(line, "\r\n")
		key := strings.TrimSuffix(strings.TrimSpace(line), ":")
		indent := len(line) - len(strings.TrimLeft(line, " "))
		switch {
		case line == "paths:":
			inPaths = true
		case line == "" || strings.HasPrefix(key, "#"):
		case indent == 0:
			inPaths = false
		case inPaths && indent == 2:
			path = strings.Trim(key, `"'`)
		case inPaths && indent == 4 && methods[key]:
			ops[shape(strings.ToUpper(key)+" "+path)] = true
		}
	}
	if len(ops) != 353 {
		t.Fatalf("OpenAPI 應有 353 個操作，讀到 %d 個", len(ops))
	}
	return ops
}
