package main

import (
	"context"
	"encoding/json/v2"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/modelcontextprotocol/go-sdk/mcp"
)

const testToken = "unit-test-credential"

// 刻意不設定 additionalProperties，轉接器還是要拒絕不在清單上的欄位。
const testCatalog = `[
  {"name":"list","method":"GET","path":"/api/v1/ledgers","scopes":[],
   "inputSchema":{"type":"object","properties":{}}},
  {"name":"get","method":"GET","path":"/api/v1/ledger/goals/{id}","scopes":["planning:read"],
   "inputSchema":{"type":"object","properties":{"id":{"type":"string"},"ledgerId":{"type":"string"},
     "query":{"type":"object","properties":{"q":{},"limit":{},"include":{},"ids":{}}}},"required":["id"]}},
  {"name":"put","method":"PATCH","path":"/api/v1/ledger/goals/{id}","scopes":["planning:write"],
   "inputSchema":{"type":"object","properties":{"id":{"type":"string"},"ledgerId":{"type":"string"},
     "body":{"type":"object","properties":{"amount":{"type":"number","minimum":1}},"required":["amount"]},
     "confirm":{"type":"boolean","default":true}},"required":["id","body"]}},
  {"name":"extra","method":"GET","path":"/api/v1/invoices/{id}/candidates","scopes":["planning:read","invoices:read"],
   "inputSchema":{"type":"object","properties":{"id":{"type":"string"}},"required":["id"]}}
]`

func TestConfiguration(t *testing.T) {
	for _, base := range []string{"https://example.test", "http://localhost:4040/", "http://127.0.0.1", "http://[::1]"} {
		if _, err := newAPI(base, testToken, false); err != nil {
			t.Errorf("拒絕合法站點 %s", base)
		}
	}
	for _, base := range []string{"", "http://other.test", "http://localhost.other.test", "http://127.0.0.1@other.test",
		"https://", "https://:8080", "https://user@example.test", "https://example.test/api", "https://example.test?key=value",
		"https://example.test#fragment", "file:///tmp/file", "http://[::]"} {
		if _, err := newAPI(base, testToken, false); err == nil {
			t.Errorf("接受不合規站點 %s", base)
		}
	}
	for _, token := range []string{"", " ", "a b", "a\r\nb"} {
		if _, err := newAPI("https://example.test", token, false); err == nil {
			t.Error("接受空白或不合規憑證")
		}
	}
}

func session(t *testing.T, allowWrites bool, next http.HandlerFunc) *mcp.ClientSession {
	t.Helper()
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer "+testToken {
			t.Error("憑證未正確帶入")
		}
		w.Header().Set("Content-Type", "application/json")
		if r.URL.Path == "/api/v1/me" {
			if r.Method != "GET" || r.URL.RawQuery != "" || r.Header.Get("X-Ledger-Id") != "" {
				t.Error("啟動查詢不應附加帳本或其他參數")
			}
			_, _ = io.WriteString(w, `{"token":{"scopes":["planning:read","planning:write"]}}`)
			return
		}
		next(w, r)
	}))
	t.Cleanup(upstream.Close)
	api, err := newAPI(upstream.URL, testToken, allowWrites)
	if err != nil {
		t.Fatal(err)
	}
	server, err := api.server(t.Context(), []byte(testCatalog))
	if err != nil {
		t.Fatal(err)
	}
	return connect(t, server)
}

func connect(t *testing.T, server *mcp.Server) *mcp.ClientSession {
	t.Helper()
	a, b := mcp.NewInMemoryTransports()
	ss, err := server.Connect(t.Context(), a, nil)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = ss.Close() })
	client := mcp.NewClient(&mcp.Implementation{Name: "test", Version: "1"}, nil)
	cs, err := client.Connect(t.Context(), b, nil)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = cs.Close() })
	return cs
}

func call(t *testing.T, cs *mcp.ClientSession, name, args string, wantError bool) string {
	t.Helper()
	var input map[string]any
	if err := json.Unmarshal([]byte(args), &input); err != nil {
		t.Fatal(err)
	}
	res, err := cs.CallTool(t.Context(), &mcp.CallToolParams{Name: name, Arguments: input})
	if err != nil || len(res.Content) != 1 || res.IsError != wantError {
		t.Fatalf("%s 工具回傳非預期結果 %+v (%v)", name, res, err)
	}
	return res.Content[0].(*mcp.TextContent).Text
}

func TestReadOnlyScopesAndQuery(t *testing.T) {
	var calls atomic.Int32
	cs := session(t, false, func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		if r.Method != "GET" || r.URL.Path != "/api/v1/ledger/goals/goal-1" || r.Header.Get("X-Ledger-Id") != "personal:me" ||
			r.URL.RawQuery != "ids=a&ids=b&include=true&limit=2&q=a%26ledgerId%3Dignored" {
			t.Errorf("站點收到非預期的 %s %s", r.Method, r.URL)
		}
		_, _ = io.WriteString(w, `{"amount":35}`)
	})
	list, err := cs.ListTools(t.Context(), nil)
	if err != nil || len(list.Tools) != 2 || list.Tools[0].Name != "get" || list.Tools[1].Name != "list" || !list.Tools[0].Annotations.ReadOnlyHint {
		t.Fatalf("唯讀工具清單 %+v (%v)", list, err)
	}
	for _, name := range []string{"extra", "put"} {
		if res, err := cs.CallTool(t.Context(), &mcp.CallToolParams{Name: name, Arguments: map[string]any{
			"id": "goal-1", "confirm": true, "body": map[string]any{"amount": 30},
		}}); err == nil && !res.IsError {
			t.Errorf("可以直接呼叫未授權工具 %s", name)
		}
	}
	for _, bad := range []string{
		`{}`, `{"id":""}`, `{"id":"."}`, `{"id":".."}`, `{"id":"a/b"}`, `{"id":"a\\b"}`, `{"id":"a?b"}`,
		`{"id":"a%2fb"}`, `{"id":"a#fragment"}`, `{"id":"a","url":"http://localhost"}`, `{"id":"a","headers":{}}`,
		`{"id":"a","query":{"extra":true}}`, `{"id":"a","query":{"q":{}}}`, `{"id":"a","query":{"ids":[["a"]]}}`,
		`{"id":"a","query":{"ledgerId":"b"}}`, `{"id":"a","ledgerId":"b\r\nc"}`, `{"id":"a","ledgerId":""}`,
	} {
		call(t, cs, "get", bad, true)
	}
	body := call(t, cs, "get", `{"id":"goal-1","ledgerId":"personal:me","query":{"q":"a&ledgerId=ignored","limit":2,"include":true,"ids":["a","b"]}}`, false)
	if body != `{"amount":35}` || calls.Load() != 1 {
		t.Errorf("回應 %s，送出 %d 次", body, calls.Load())
	}
}

func TestWritesRequireExplicitConfirmation(t *testing.T) {
	var calls atomic.Int32
	cs := session(t, true, func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		got, _ := io.ReadAll(r.Body)
		if r.Method != "PATCH" || r.URL.Path != "/api/v1/ledger/goals/g" || r.Header.Get("X-Ledger-Id") != "team" ||
			r.Header.Get("Content-Type") != "application/json" || string(got) != `{"amount":19.9}` {
			t.Errorf("收到非預期的請求 %s %s %s", r.Method, r.URL, got)
		}
		_, _ = io.WriteString(w, `{"ok":true}`)
	})
	for _, bad := range []string{
		`{"id":"g","body":{"amount":1}}`, `{"id":"g","body":{"amount":1},"confirm":false}`,
		`{"id":"g","body":{"amount":1},"confirm":"true"}`, `{"id":"g","body":{"amount":-1},"confirm":true}`,
		`{"id":"g","body":{"amount":1,"ledgerId":"other"},"confirm":true}`,
		`{"id":"g","body":{"amount":1,"note":"` + strings.Repeat("x", 65<<10) + `"},"confirm":true}`,
	} {
		call(t, cs, "put", bad, true)
	}
	call(t, cs, "put", `{"id":"g","ledgerId":"team","body":{"amount":19.9},"confirm":true}`, false)
	if calls.Load() != 1 {
		t.Errorf("送出 %d 次寫入", calls.Load())
	}
}

func TestNoRedirectOrSensitiveErrors(t *testing.T) {
	trap := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) { t.Error("不應跟隨轉址") }))
	defer trap.Close()
	cs := session(t, false, func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/api/v1/ledger/goals/redirect":
			http.Redirect(w, r, trap.URL, http.StatusTemporaryRedirect)
		case "/api/v1/ledger/goals/large":
			_, _ = io.WriteString(w, `{"notes":"`+strings.Repeat("x", maxResponse)+`"}`)
		case "/api/v1/ledger/goals/echo":
			_, _ = fmt.Fprintf(w, `{"echo":%q}`, r.Header.Get("Authorization"))
		case "/api/v1/ledger/goals/escaped":
			_, _ = io.WriteString(w, `{"echo":"\u0075nit-test-credential"}`)
		case "/api/v1/ledger/goals/error":
			w.WriteHeader(500)
			_, _ = io.WriteString(w, `{"error":"upstream detail"}`)
		default:
			_, _ = io.WriteString(w, "upstream detail")
		}
	})
	for _, id := range []string{"redirect", "large", "echo", "escaped", "error", "html"} {
		got := call(t, cs, "get", fmt.Sprintf(`{"id":%q}`, id), true)
		if strings.Contains(got, testToken) || strings.Contains(got, "upstream detail") || strings.Contains(got, trap.URL) {
			t.Errorf("錯誤回應洩漏內容 %s", id)
		}
	}
}

// 4xx 的原因要轉給 AI，但不能帶出憑證。其他錯誤不知道有沒有寫入，要提醒先查詢。
func TestRefusalReason(t *testing.T) {
	cs := session(t, true, func(w http.ResponseWriter, r *http.Request) {
		id := strings.TrimPrefix(r.URL.Path, "/api/v1/ledger/goals/")
		status, body := map[string]int{"broken": 502}[id], map[string]string{
			"reason": `{"error":"目標\n日期無效","message":"請改用 YYYY-MM-DD","code":"ValidationError","field":"targetDate","detail":"內部細節"}`,
			"echo":   `{"error":"` + testToken + `"}`,
			"long":   `{"error":"` + strings.Repeat("長", 5000) + `"}`,
			"text":   `內部細節`,
			"broken": `{"error":"內部細節"}`,
		}[id]
		if id == "text" {
			w.Header().Set("Content-Type", "text/plain")
		}
		w.WriteHeader(max(status, 422))
		_, _ = io.WriteString(w, body)
	})
	for id, want := range map[string]string{
		"reason": "AssetPilot 回應 HTTP 422：目標 日期無效｜請改用 YYYY-MM-DD｜ValidationError｜targetDate",
		"echo":   "AssetPilot 回應 HTTP 422", "text": "AssetPilot 回應 HTTP 422",
		"broken": "AssetPilot 回應 HTTP 502。請先查詢結果，避免重複寫入",
		"long":   "AssetPilot 回應 HTTP 422：" + strings.Repeat("長", maxReason) + "…",
	} {
		if got := call(t, cs, "put", fmt.Sprintf(`{"id":%q,"body":{"amount":1},"confirm":true}`, id), true); got != want {
			t.Errorf("%s 得到 %.200s", id, got)
		}
	}
	if got := call(t, cs, "put", `{"id":"g","body":{},"confirm":true}`, true); !strings.Contains(got, `missing properties: ["amount"]`) || strings.Contains(got, "root") {
		t.Errorf("少填欄位時要說明是哪一個：%s", got)
	}
}

// 同步股利這類寫入會超過讀取的期限。
func TestWritesMayTakeLonger(t *testing.T) {
	old := readTimeout
	readTimeout = 50 * time.Millisecond
	t.Cleanup(func() { readTimeout = old })
	cs := session(t, true, func(w http.ResponseWriter, _ *http.Request) {
		time.Sleep(300 * time.Millisecond)
		_, _ = io.WriteString(w, `{"ok":true}`)
	})
	call(t, cs, "get", `{"id":"g"}`, true)
	call(t, cs, "put", `{"id":"g","body":{"amount":1},"confirm":true}`, false)
}

func TestStartupFailsClosed(t *testing.T) {
	for _, body := range []string{`{}`, `{"token":{"scopes":null}}`, `{"token":{"scopes":"planning:read"}}`, "bad response"} {
		s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			w.Header().Set("Content-Type", "application/json")
			_, _ = io.WriteString(w, body)
		}))
		api, _ := newAPI(s.URL, testToken, true)
		ctx, cancel := context.WithTimeout(t.Context(), time.Second)
		_, err := api.server(ctx, []byte(testCatalog))
		cancel()
		s.Close()
		if err == nil || strings.Contains(err.Error(), body) {
			t.Fatal("啟動檢查未擋下格式錯誤的權限清單")
		}
	}
}

func TestRejectInvalidCatalogAndAmbiguousArguments(t *testing.T) {
	for _, altered := range []string{
		"[]",
		strings.Replace(testCatalog, "/api/v1/ledgers", "/api/ledgers", 1),
		strings.Replace(testCatalog, "/api/v1/ledgers", "/api/v1/../admin", 1),
		strings.Replace(testCatalog, "/api/v1/ledgers", "https://example.test/api/v1/ledgers", 1),
		strings.Replace(testCatalog, `"planning:write"`, "", 1),
		strings.Replace(testCatalog, `"get"`, `"list"`, 1),
		strings.Replace(testCatalog, `"PATCH"`, `"CONNECT"`, 1),
	} {
		if _, err := parseCatalog([]byte(altered)); err == nil {
			t.Error("接受不合規的工具清單")
		}
	}
	ops, err := parseCatalog([]byte(testCatalog))
	if err != nil {
		t.Fatal(err)
	}
	for _, raw := range []string{
		`{"id":"g","confirm":false,"confirm":true,"body":{"amount":2}}`,
		`{"id":"g","confirm":true,"body":{"amount":1,"amount":2}}`,
		`{"id":"g","confirm":true,"body":{"amount":2,"LedgerID":"other"}}`,
		`{"id":"g","confirm":true,"body":{"amount":2}} {}`,
	} {
		if _, err := ops[2].prepare([]byte(raw)); err == nil {
			t.Error("不應轉送有歧義的參數")
		}
	}
	raw := `{"id":"g","confirm":true,"body":{"amount":9007199254740993}}`
	req, err := ops[2].prepare([]byte(raw))
	if err != nil || string(req.body) != `{"amount":9007199254740993}` {
		t.Error("轉送時改動了數字")
	}
	invoices, err := parseCatalog([]byte(strings.Replace(testCatalog, "/api/v1/ledger/goals/{id}", "/api/v1/invoices/{id}", 1)))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := invoices[1].prepare([]byte(`{"id":"settings"}`)); err == nil {
		t.Error("不可透過動態 ID 選取其他固定路徑")
	}
}

// 使用真正的標準輸入輸出與 MCP SDK，且只傳入測試站點及假憑證。
func TestStdio(t *testing.T) {
	if os.Getenv("ASSETPILOT_MCP_TEST_CHILD") == "1" {
		if !strings.HasPrefix(os.Getenv("ASSETPILOT_URL"), "http://127.0.0.1:") || os.Getenv("ASSETPILOT_API_TOKEN") != testToken {
			t.Fatal("只允許本機測試站及假憑證")
		}
		main()
		os.Exit(0)
	}
	site := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		switch r.URL.Path {
		case "/api/v1/me":
			_, _ = io.WriteString(w, `{"token":{"scopes":["planning:write"]}}`)
		case "/api/v1/ledgers":
			_, _ = io.WriteString(w, `{"ledgers":[]}`)
		default:
			t.Errorf("非預期的呼叫 %s", r.URL.Path)
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	t.Cleanup(site.Close)
	cs := stdioSession(t, site.URL, false)
	list, err := cs.ListTools(t.Context(), nil)
	if err != nil || len(list.Tools) != 2 || list.Tools[0].Name != "getV1Ledgers" || list.Tools[1].Name != "getV1Me" {
		t.Fatalf("未啟用寫入時不應提供 planning:write 工具 %v", err)
	}
	result, err := cs.CallTool(t.Context(), &mcp.CallToolParams{Name: "getV1Ledgers"})
	if err != nil || result.IsError || result.Content[0].(*mcp.TextContent).Text != `{"ledgers":[]}` {
		t.Fatalf("標準輸入輸出工具呼叫失敗 %v", err)
	}
}

func stdioSession(t *testing.T, siteURL string, writes bool) *mcp.ClientSession {
	t.Helper()
	ctx, cancel := context.WithTimeout(t.Context(), 15*time.Second)
	t.Cleanup(cancel)
	exe, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	cmd := exec.CommandContext(ctx, exe, "-test.run=^TestStdio$")
	cmd.Env = []string{"ASSETPILOT_MCP_TEST_CHILD=1", "ASSETPILOT_URL=" + siteURL, "ASSETPILOT_API_TOKEN=" + testToken}
	if writes {
		cmd.Env = append(cmd.Env, "ASSETPILOT_ALLOW_WRITES=1")
	}
	client := mcp.NewClient(&mcp.Implementation{Name: "test", Version: "1"}, nil)
	cs, err := client.Connect(ctx, &mcp.CommandTransport{Command: cmd}, nil)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = cs.Close() })
	return cs
}

// 檢查真正編進程式的清單。不能只靠小型測試清單判定生成的 Schema 可用。
func TestEmbeddedCatalog(t *testing.T) {
	ops, err := parseCatalog(catalog)
	if err != nil {
		t.Fatal(err)
	}
	var scopes []string
	for _, op := range ops {
		if strings.TrimSpace(op.Description) == "" || strings.HasPrefix(op.Path, "/api/v1/webhooks") {
			t.Errorf("工具 %s 缺少說明或不應收錄", op.Name)
		}
		for part := range strings.SplitSeq(op.Path, "/") {
			if strings.HasPrefix(part, "{") && op.InputSchema.Properties[strings.Trim(part, "{}")] == nil {
				t.Errorf("工具 %s 缺少路徑參數 %s", op.Name, part)
			}
		}
		scopes = append(scopes, op.Scopes...)
	}
	var reads, writes atomic.Int32
	site := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		if r.Header.Get("Authorization") != "Bearer "+testToken {
			t.Error("未送出測試憑證")
		}
		switch r.Method + " " + r.URL.Path {
		case "GET /api/v1/me":
			reply, _ := json.Marshal(map[string]any{"token": map[string]any{"scopes": scopes}})
			_, _ = w.Write(reply)
			return
		case "GET /api/v1/accounts", "GET /api/v1/ledger/goals":
			reads.Add(1)
		case "POST /api/v1/ledger/goals":
			writes.Add(1)
			body, _ := io.ReadAll(r.Body)
			var fields map[string]any
			if json.Unmarshal(body, &fields) != nil || len(fields) != 4 || fields["targetAmount"] != 12000.0 || fields["name"] != "旅費" {
				t.Error("儲蓄目標本文錯誤")
			}
		default:
			t.Errorf("非預期的呼叫 %s %s", r.Method, r.URL.Path)
		}
		if r.Header.Get("X-Ledger-Id") != "team" {
			t.Error("未選擇指定的共享帳本")
		}
		_, _ = io.WriteString(w, `{"ok":true}`)
	}))
	t.Cleanup(site.Close)
	cs := stdioSession(t, site.URL, true)
	count := 0
	for tool, err := range cs.Tools(t.Context(), nil) {
		if err != nil || tool.InputSchema == nil {
			t.Fatalf("無法讀取 MCP 工具清單 %v", err)
		}
		count++
	}
	if count != len(ops) {
		t.Fatalf("登記了 %d 項，清單有 %d 項", count, len(ops))
	}
	t.Logf("MCP 用戶端透過 stdio 已讀取全部 %d 項工具", count)
	call(t, cs, "getV1Accounts", `{"ledgerId":"team"}`, false)
	call(t, cs, "ledgerGetSavingsGoals", `{"ledgerId":"team"}`, false)
	const goal = `"ledgerId":"team","body":{"name":"旅費","targetAmount":12000,"targetDate":"2030-06-01","accountId":"bank"}`
	call(t, cs, "ledgerCreateSavingsGoal", `{`+goal+`}`, true)
	call(t, cs, "ledgerCreateSavingsGoal", `{`+goal+`,"confirm":true}`, false)
	if reads.Load() != 2 || writes.Load() != 1 {
		t.Errorf("帳戶和儲蓄目標合計讀取 %d 次，寫入 %d 次", reads.Load(), writes.Load())
	}
}

func TestTagQueryUsesAllSelectedIDs(t *testing.T) {
	ops, err := parseCatalog(catalog)
	if err != nil {
		t.Fatal(err)
	}
	for _, op := range ops {
		if op.Path != "/api/v1/ledger/tags/stats" {
			continue
		}
		req, err := op.prepare([]byte(`{"query":{"tagIds":["first","second"],"tagMode":"all"}}`))
		if err != nil || req.path != op.Path+"?tagIds=first%2Csecond&tagMode=all" {
			t.Fatalf("標籤條件未完整傳遞：%s %v", req.path, err)
		}
		if _, err := op.prepare([]byte(`{"query":{"tagIds":["first,second"]}}`)); err == nil {
			t.Error("單個 ID 不可包含清單分隔符")
		}
		return
	}
	t.Fatal("工具清單缺少標籤統計")
}
