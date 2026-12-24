package invoices

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"sync"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const goodToken = "inv_fixture_token"

type obj = map[string]any

// invos 模擬發票存摺的 MCP 服務，內容取自 Node 的 invoiceIntegration.test.ts。
type invos struct {
	mu        sync.Mutex
	pages     [][]obj
	paging    obj            // 蓋掉每一頁的分頁資訊
	fail      int            // 這一頁回 503
	status    int            // 有值時所有請求都回這個狀態碼
	toolError bool           // 工具回報執行失敗
	text      bool           // 結果放在說明文字之後的文字區塊
	hold      func()         // 查詢發票時先執行，用來在同步途中做別的事
	verify    func()         // 查詢目前期別時先執行
	calls     map[string]int // 每個工具被呼叫的次數
}

func (f *invos) RoundTrip(r *http.Request) (*http.Response, error) {
	reply := func(status int, v any) (*http.Response, error) {
		out, header := []byte{}, http.Header{"Location": {"https://other.example.test/"}}
		if v != nil {
			out, _ = json.Marshal(v)
			header.Set("Content-Type", "application/json")
		}
		return &http.Response{
			StatusCode: status, Status: fmt.Sprint(status), ProtoMajor: 1, ProtoMinor: 1,
			Header: header, Body: io.NopCloser(bytes.NewReader(out)), Request: r,
		}, nil
	}
	if r.URL.String() != providerEndpoint {
		return nil, errors.New("不應連到 " + r.URL.String())
	}
	if f.status != 0 {
		return reply(f.status, nil)
	}
	if r.Header.Get("Authorization") != "Bearer "+goodToken {
		return reply(http.StatusUnauthorized, nil)
	}
	if r.Method != http.MethodPost {
		return reply(http.StatusMethodNotAllowed, nil)
	}
	var m struct {
		ID     any    `json:"id"`
		Method string `json:"method"`
		Params struct {
			ProtocolVersion string `json:"protocolVersion"`
			Name            string `json:"name"`
			Arguments       struct {
				Period string `json:"period"`
				Page   int    `json:"page"`
			} `json:"arguments"`
		} `json:"params"`
	}
	if err := json.NewDecoder(r.Body).Decode(&m); err != nil {
		return nil, err
	}
	if m.ID == nil {
		return reply(http.StatusAccepted, nil)
	}
	var result any
	switch {
	case m.Method == "initialize":
		result = obj{"protocolVersion": m.Params.ProtocolVersion, "capabilities": obj{"tools": obj{}}, "serverInfo": obj{"name": "fixture", "version": "1.0"}}
	case m.Params.Name == "get_current_invoice_period":
		if f.verify != nil {
			f.verify()
		}
		result = f.result(obj{"period": "11512"})
	case m.Params.Name == "list_invoices" && m.Params.Arguments.Period == "11512":
		if hold := f.hold; hold != nil {
			hold()
		}
		page := m.Params.Arguments.Page
		if page == f.fail {
			return reply(http.StatusServiceUnavailable, nil)
		}
		total := 0
		for _, p := range f.pages {
			total += len(p)
		}
		paging := obj{"current_page": page, "total_pages": len(f.pages), "total_count": total}
		for k, v := range f.paging {
			paging[k] = v
		}
		rows := []obj{}
		if page <= len(f.pages) {
			rows = f.pages[page-1]
		}
		result = f.result(obj{"invoices": rows, "paging": paging})
	default:
		return nil, fmt.Errorf("沒有模擬 %s %s", m.Method, m.Params.Name)
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.calls == nil {
		f.calls = map[string]int{}
	}
	f.calls[m.Params.Name]++
	return reply(http.StatusOK, obj{"jsonrpc": "2.0", "id": m.ID, "result": result})
}

func (f *invos) result(data obj) obj {
	if f.toolError {
		return obj{"content": []any{}, "structuredContent": data, "isError": true}
	}
	if !f.text {
		return obj{"content": []any{}, "structuredContent": data}
	}
	b, _ := json.Marshal(data)
	return obj{"content": []obj{{"type": "text", "text": "以下是查詢結果"}, {"type": "text", "text": string(b)}}}
}

// item 與 receipt 產生發票存摺格式的品項與發票。subtotal 是空字串代表沒有小計。
func item(name, subtotal string) obj {
	out := obj{"name": name}
	if subtotal != "" {
		out["total_price"] = subtotal
	}
	return out
}

func number(n int) string { return fmt.Sprintf("AB%08d", n) }

func receipt(n int, date string, total int, items ...obj) obj {
	return obj{
		"invoice_number": number(n), "invoice_datetime": date + " 14:00:00 +0800", "price": fmt.Sprintf("%d.00", total),
		"currency": "TWD", "seller": obj{"name": "測試店家"}, "items": items,
	}
}

const key32 = "BwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwc=" // 32 個位元組都是 7

type site struct {
	*testapi.API
	t  *testing.T
	db *store.Store
	d  *core.Deps
	// provider 是發票存摺的替身。
	provider *invos
}

// open 建立一個只有發票 API 的伺服器。env 蓋掉預設的設定。
func open(t *testing.T, db *store.Store, env map[string]string) *site {
	t.Helper()
	s := &site{t: t, db: db, provider: &invos{}}
	vars := map[string]string{"NODE_ENV": "test", "INVOS_CONNECTION_ENCRYPTION_KEY": key32}
	for k, v := range env {
		vars[k] = v
	}
	s.API = testapi.New(t, db, func(rt *httpapi.Router, d *core.Deps) {
		d.Env, d.HTTP = config.FromMap(vars), &http.Client{Transport: s.provider}
		s.d = d
		Register(rt, d)
	})
	return s
}

func newSite(t *testing.T) *site {
	t.Helper()
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	testdb.User(t, db, "u2")
	return open(t, db, nil)
}

// call 送出請求並解析回應，狀態碼不同就中止。
func (s *site) call(user, method, path string, body any, status int) obj {
	s.t.Helper()
	text := ""
	if body != nil {
		b, err := json.Marshal(body)
		if err != nil {
			s.t.Fatal(err)
		}
		text = string(b)
	}
	w := s.Do(user, method, path, text)
	var out obj
	if err := json.Unmarshal(w.Body.Bytes(), &out); err != nil || w.Code != status {
		s.t.Fatalf("%s %s %s\n得到 %d %s，應為 %d", method, path, text, w.Code, w.Body, status)
	}
	if w.Header().Get("Cache-Control") != "no-store" {
		s.t.Errorf("%s %s 的回應可以被快取", method, path)
	}
	return out
}

func (s *site) connect(user string) {
	s.t.Helper()
	s.call(user, "PUT", "/api/invoices/settings", obj{"allocationMethod": "proportional", "token": goodToken}, 200)
}

func (s *site) sync(user string) obj {
	s.t.Helper()
	return s.call(user, "POST", "/api/invoices/sync", obj{}, 200)
}

func (s *site) detail(id string) obj {
	s.t.Helper()
	return s.call("u1", "GET", "/api/invoices/"+id, nil, 200)
}

// invoice 用發票號碼找出 ID。
func (s *site) invoice(n int) string {
	s.t.Helper()
	return testdb.One[string](s.t, s.db, "SELECT id FROM expense_invoices WHERE invoice_number = $1 AND user_id = 'u1'", number(n))
}

func (s *site) expense(user, id, date string, amount any) {
	s.t.Helper()
	testdb.Exec(s.t, s.db, `INSERT INTO transactions (id, user_id, type, date, currency, amount, twd_amount, original_amount, category_id, note)
		VALUES ($1, $2, 'expense', $3, 'TWD', $4::numeric, $4::numeric, $4::numeric, '', '測試支出')`, id, user, date, fmt.Sprint(amount))
}

func (s *site) category(user, id, name, kind string) {
	s.t.Helper()
	testdb.Exec(s.t, s.db, "INSERT INTO categories (id, user_id, name, type) VALUES ($1, $2, $3, $4)", id, user, name, kind)
}

// column 取出每個品項的同一個欄位。
func column(d obj, name string) string {
	var out []any
	items, _ := d["items"].([]any)
	for _, v := range items {
		out = append(out, v.(obj)[name])
	}
	return fmt.Sprint(out)
}
