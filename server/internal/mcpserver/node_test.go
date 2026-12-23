package mcpserver

import (
	"bytes"
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// step 是一個請求，或是兩邊都要執行的一段 SQL。
type step struct {
	At      int64             `json:"at"`
	SQL     string            `json:"sql,omitempty"`
	Method  string            `json:"method,omitempty"`
	Headers map[string]string `json:"headers,omitempty"`
	Body    *string           `json:"body,omitempty"`
}

type nodeAnswers struct {
	Responses []*struct {
		Status  int               `json:"status"`
		Headers map[string]string `json:"headers"`
		Body    string            `json:"body"`
	} `json:"responses"`
	Rows [][]string `json:"rows"`
}

func runNode(t *testing.T, db *store.Store, steps []step, tables []string) nodeAnswers {
	t.Helper()
	payload, err := json.Marshal(obj{"steps": steps, "tables": tables})
	if err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	out := filepath.Join(dir, "out.json")
	cmd := exec.CommandContext(t.Context(), "node", "--experimental-transform-types", "--import", "./tests/setup/register.mjs", "server/testdata/mcpserver-node.mjs", out)
	cmd.Dir = "../../.." // Node 的資料庫執行緒從專案根目錄載入
	cmd.Stdin = bytes.NewReader(payload)
	cmd.Env = []string{"PATH=" + os.Getenv("PATH"), "TZ=UTC", "NODE_ENV=production", "APP_URL=" + appURL, "ENV_PATH=" + filepath.Join(dir, ".env"),
		"DATABASE_URL=" + db.Pool.Config().ConnString(), "JWT_SECRET=synthetic-only", "API_TOKEN_ENCRYPTION_KEY=" + strings.Repeat("0", 64)}
	if output, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("Node 執行失敗：%v\n%s", err, output)
	}
	var v nodeAnswers
	b, err := os.ReadFile(out)
	if err != nil || json.Unmarshal(b, &v) != nil || len(v.Responses) != len(steps) || len(v.Rows) != len(tables) {
		t.Fatalf("Node 的結果讀不出來：%v", err)
	}
	return v
}

// aliases 把隨機的識別碼換成出現的順序，兩邊才能比較。
type aliases map[string]string

var randomID = regexp.MustCompile(`[0-9a-f]{8}-?[0-9a-f]{4}-?4[0-9a-f]{3}-?[89ab][0-9a-f]{3}-?[0-9a-f]{12}`)

func (a aliases) hide(text string) string {
	return randomID.ReplaceAllStringFunc(text, func(id string) string {
		id = strings.ReplaceAll(id, "-", "")
		if a[id] == "" {
			a[id] = fmt.Sprintf("<%d>", len(a)+1)
		}
		return a[id]
	})
}

var comparedHeaders = []string{
	"Content-Type", "Cache-Control", "X-Accel-Buffering", "Vary", "WWW-Authenticate", "Access-Control-Allow-Origin",
	"Access-Control-Allow-Headers", "Access-Control-Allow-Methods", "Access-Control-Expose-Headers", "Mcp-Session-Id", "Connection",
}

// feeRow 找出手續費的建立時間。Go 固定晚一毫秒，清單的順序才不會隨機，見 transactions.InsertIncomeExpense。
var feeRow = regexp.MustCompile(`"(created_at|updated_at)": (\d+)`)

func sameTime(row string) string {
	if !strings.Contains(row, `"is_fx_fee": 1`) {
		return row
	}
	return feeRow.ReplaceAllStringFunc(row, func(s string) string { return s[:len(s)-1] + "0" })
}

// arrange 依內容排序，識別碼不列入。資料列在磁碟上的順序會因為更新與清理而改變。
func arrange(rows []string) {
	for i, row := range rows {
		rows[i] = sameTime(row)
	}
	slices.SortFunc(rows, func(a, b string) int {
		return strings.Compare(randomID.ReplaceAllString(a, "*"), randomID.ReplaceAllString(b, "*"))
	})
}

// story 是一連串的請求，順序會影響結果。
type story struct {
	at    int64
	steps []step
}

func (s *story) add(x step) {
	s.at += 1000
	x.At = s.at
	s.steps = append(s.steps, x)
}

func (s *story) sql(text string) { s.add(step{SQL: text}) }

func (s *story) send(method, body string, headers map[string]string) {
	x := step{Method: method, Headers: headers}
	if method == "POST" {
		x.Body = &body
	}
	s.add(x)
}

func (s *story) call(token, name string, args obj) {
	s.send("POST", callBody(name, args), headers(token))
}

// 同一份資料、同一批請求，Node 與 Go 的狀態碼、標頭、每個位元組，以及最後的資料表內容都要相同。
func TestSameAsNode(t *testing.T) {
	left, right := testdb.New(t), testdb.New(t)
	s := setup(t, right)
	setup(t, left)
	seed(s)
	seed(&site{t: t, db: left})
	tale := &story{at: start.UnixMilli()}
	reads(tale)
	writes(tale)
	access(tale)
	tables := []string{"transactions", "mcp_transaction_idempotency", "credit_card_repayment_summaries", "data_operation_audit_log", "mcp_credentials",
		"(SELECT id, ledger_id, actor_user_id, actor_email, actor_role, action, resource_type, resource_id, result, metadata, created_at FROM ledger_audit_log)", // 來源位址與程式只有 Go 會記

		// Node 會立刻嘗試送出，這裡沒有啟動投遞，所以不比較投遞進度。
		"(SELECT id, subscription_id, user_id, event_type, payload, created_at FROM webhook_deliveries)"}
	want := runNode(t, left, tale.steps, tables)

	node, mine := aliases{}, aliases{}
	succeeded := map[string]int{}
	for i, x := range tale.steps {
		s.clock.Store(x.At)
		if x.SQL != "" {
			s.exec(x.SQL)
			continue
		}
		body := ""
		if x.Body != nil {
			body = *x.Body
		}
		w := httptest.NewRecorder()
		s.ServeHTTP(w, request(x.Method, body, x.Headers))
		expected := want.Responses[i]
		got, wanted := mine.hide(w.Body.String()), node.hide(expected.Body)
		if w.Code != expected.Status || got != wanted {
			t.Errorf("第 %d 步 %s %s\n得到 %d %s\n應為 %d %s", i, x.Method, body, w.Code, got, expected.Status, wanted)
		}
		var sent struct {
			Params struct {
				Name string `json:"name"`
			} `json:"params"`
		}
		if json.Unmarshal([]byte(body), &sent) == nil && strings.Contains(got, `"result":{"content"`) && !strings.Contains(got, `"isError":true`) {
			succeeded[sent.Params.Name]++
		}
		for _, name := range comparedHeaders {
			if got := w.Header().Get(name); got != expected.Headers[strings.ToLower(name)] {
				t.Errorf("第 %d 步 %s %s 的 %s 得到 %q，應為 %q", i, x.Method, body, name, got, expected.Headers[strings.ToLower(name)])
			}
		}
	}
	for i, table := range tables {
		rows := testdb.One[[]string](t, right, `SELECT COALESCE(array_agg(to_jsonb(t)::text), '{}') FROM `+table+" t")
		if len(rows) != len(want.Rows[i]) {
			t.Errorf("%s 有 %d 列，應為 %d 列", table, len(rows), len(want.Rows[i]))
			continue
		}
		t.Logf("%s：%d 列", table, len(rows))
		arrange(rows)
		arrange(want.Rows[i])
		for j, row := range rows {
			if got, wanted := mine.hide(row), node.hide(want.Rows[i][j]); got != wanted {
				t.Errorf("%s 第 %d 列\n得到 %s\n應為 %s", table, j, got, wanted)
			}
		}
	}
	for _, tool := range catalog { // 只比到錯誤訊息的話，看不出內容有沒有不同
		if succeeded[tool.name] == 0 {
			t.Errorf("%s 沒有任何成功的請求", tool.name)
		}
	}
	t.Logf("比對 %d 步，各工具成功 %v", len(tale.steps), succeeded)
}
