package routes_test

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"encoding/pem"
	"go/ast"
	"go/parser"
	"go/token"
	"io/fs"
	"maps"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"testing"
)

// signInOperations 是全部會建立登入的操作。只能用 Apple、Google 或 Passkey 登入，是維護者的決定，
// 要增加時先取得同意，再加進這裡和 tests/lib/loginSecurity.test.ts。
var signInOperations = []string{
	"POST /api/app/auth-ticket/exchange", // 網頁登入後，交回給 App
	"POST /api/auth/apple",
	"POST /api/auth/apple/callback",
	"POST /api/auth/google",
	"POST /api/auth/passkey/login",
	"POST /api/auth/recovery/complete", // 用復原碼登記新的 Passkey
	"POST /api/setup/passkey/register", // 首次設定的管理員
}

// 從原始碼找出會走到「新增登入」的每一個操作。新增登入方式而沒有列在上面時，這個測試會失敗。
func TestSignInOperations(t *testing.T) {
	t.Parallel()
	// 原生 Apple 綁定共用憑證驗證程式。已登入的分支只更新綁定，不會發出登入。
	got := slices.DeleteFunc(sessionCreators(t, ".."), func(op string) bool {
		return op == "POST /api/account/link-apple"
	})
	if !slices.Equal(got, signInOperations) {
		t.Errorf("會建立登入的操作：\n%s\n應為\n%s", strings.Join(got, "\n"), strings.Join(signInOperations, "\n"))
	}
	// 登入只能由一個查詢寫入，其他查詢不能繞過上面的檢查。
	files, err := filepath.Glob(filepath.Join("..", "..", "db", "queries", "*.sql"))
	if err != nil || len(files) == 0 {
		t.Fatal(err)
	}
	inserts := 0
	for _, file := range files {
		b, err := os.ReadFile(file)
		if err != nil {
			t.Fatal(err)
		}
		inserts += strings.Count(string(b), "INSERT INTO login_sessions")
	}
	if inserts != 1 {
		t.Errorf("有 %d 個查詢會寫入 login_sessions，應只有 1 個", inserts)
	}
}

// 每一個會送出登入 Cookie 的操作都要檢查來源，見 config.SignInOrigin。別的網站可以把攻擊者自己帳號的
// 登入內容做成表單，讓訪客登入攻擊者的帳號。清單的完整性由 TestSignInOperations 保證。
func TestSignInChecksOrigin(t *testing.T) {
	t.Parallel()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	der, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		t.Fatal(err)
	}
	v := isoNewWithEnv(t, map[string]string{
		"APPLE_CLIENT_ID": "test-native", "APPLE_TEAM_ID": "team", "APPLE_KEY_ID": "key",
		"APPLE_PRIVATE_KEY": string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der})), "APPLE_GRANT_ENCRYPTION_KEY": strings.Repeat("a1", 32),
	})
	for _, op := range signInOperations {
		// 跨站表單回呼用一次性 state、交易 Cookie 與 nonce 驗證，見 oauthlogin 的 Apple 回呼測試。
		if op == "POST /api/auth/apple/callback" {
			continue
		}
		method, path, _ := strings.Cut(op, " ")
		for _, c := range []struct {
			name, origin string
			ok           bool
		}{
			{"本站", "https://app.example.test", true}, {"沒有 Origin", "", true},
			{"別的網站", "https://evil.example", false}, {"沙箱頁面", "null", false}, {"看起來像本站", "https://app.example.test.evil.example", false},
		} {
			body := []byte(`{"code":"x","redirect_uri":"https://app.example.test/"}`)
			w := v.Do("", method, path, body, "Origin", c.origin, "Content-Type", "application/json")
			refused := w.Code == http.StatusForbidden && strings.Contains(w.Body.String(), "請求來源")
			if refused == c.ok || len(w.Header().Values("Set-Cookie")) > 0 {
				t.Errorf("%s %s：得到 %d %s", op, c.name, w.Code, w.Body)
			}
		}
	}
}

// sessionCreators 從呼叫 CreateSession、ContinueSession 或直接寫入資料列的函式開始，往上找到登記路由的地方。
// 同一個套件裡以名稱比對，寧可多列也不漏掉。
func sessionCreators(t *testing.T, root string) []string {
	t.Helper()
	type function struct {
		body  ast.Node
		names map[string]bool
	}
	packages := map[string]map[string]*function{}
	set := token.NewFileSet()
	err := filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") {
			return err
		}
		dir := filepath.Dir(path)
		if name := filepath.Base(dir); name == "dbq" || name == "testapp" { // 產生的查詢，以及測試用的替身
			return nil
		}
		file, err := parser.ParseFile(set, path, nil, 0)
		if err != nil {
			return err
		}
		if packages[dir] == nil {
			packages[dir] = map[string]*function{}
		}
		for _, decl := range file.Decls {
			f, ok := decl.(*ast.FuncDecl)
			if !ok || f.Body == nil {
				continue
			}
			key := path + strconv.Itoa(int(f.Pos())) // 不同型別可以有同名的方法
			packages[dir][key] = &function{f, identifiers(f.Body)}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	found := map[string]bool{}
	for _, functions := range packages {
		creates := map[string]bool{"CreateSession": true, "ContinueSession": true, "AuthInsertSession": true}
		for grown := true; grown; {
			grown = false
			for _, f := range functions {
				name := f.body.(*ast.FuncDecl).Name.Name
				if creates[name] || strings.HasPrefix(name, "Register") || !shares(f.names, creates) {
					continue
				}
				creates[name], grown = true, true
			}
		}
		for _, f := range functions {
			ast.Inspect(f.body, func(n ast.Node) bool {
				call, ok := n.(*ast.CallExpr)
				if !ok {
					return true
				}
				for i, arg := range call.Args {
					pattern, ok := arg.(*ast.BasicLit)
					if !ok || pattern.Kind != token.STRING || !strings.Contains(pattern.Value, " /") {
						continue
					}
					for _, handler := range call.Args[i+1:] {
						if shares(identifiers(handler), creates) {
							op, _ := strconv.Unquote(pattern.Value)
							found[op] = true
						}
					}
				}
				return true
			})
		}
	}
	return slices.Sorted(maps.Keys(found))
}

func identifiers(n ast.Node) map[string]bool {
	out := map[string]bool{}
	ast.Inspect(n, func(n ast.Node) bool {
		if id, ok := n.(*ast.Ident); ok {
			out[id.Name] = true
		}
		return true
	})
	return out
}

func shares(a, b map[string]bool) bool {
	for name := range a {
		if b[name] {
			return true
		}
	}
	return false
}

// 停用的登入方式固定回 410，也不能留下 Cookie 或登入。
func TestRetiredSignIn(t *testing.T) {
	t.Parallel()
	v := isoNew(t)
	for op, code := range map[string]string{
		"POST /api/auth/login": "password_auth_disabled", "POST /api/auth/register": "password_auth_disabled",
		"POST /api/auth/line": "line_integration_retired", "GET /api/auth/line/authorize": "line_integration_retired", "GET /api/auth/line/state": "line_integration_retired",
		"POST /api/auth/apple": "apple_login_retired", "GET /api/auth/apple/state": "apple_login_retired",
		"POST /api/account/link-line": "line_integration_retired", "POST /api/account/link-apple": "apple_login_retired",
	} {
		method, path, _ := strings.Cut(op, " ")
		w := v.Do("", method, path, []byte(`{"email":"jia@example.test","password":"x"}`))
		if w.Code != http.StatusGone || !strings.Contains(w.Body.String(), `"code":"`+code+`"`) || len(w.Header().Values("Set-Cookie")) > 0 {
			t.Errorf("%s 得到 %d %s", op, w.Code, w.Body)
		}
	}
}
