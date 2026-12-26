package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"fmt"
	"io"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"net/textproto"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"

	"github.com/modelcontextprotocol/go-sdk/mcp"
	"github.com/pb33f/libopenapi"
	validator "github.com/pb33f/libopenapi-validator"
	"github.com/pb33f/libopenapi-validator/config"

	"github.com/es94111/AssetPilot/server/internal/apitoken"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 發布前審查（v8.1.0，範圍 B）的測試工具：真的伺服器、真的工具清單、拋棄式資料庫，對外連線全部是假的回應。
// 每次呼叫都記下伺服器實際收到與回應的內容，並用 asset_openapi.yaml 核對回應。

type obj = map[string]any

type exchange struct {
	method, target, body string
	status               int
	reply                string
	contract             []string // 回應不符合 OpenAPI 的地方
}

type toolUse struct {
	ok, refused int
	problems    []string
}

type rig struct {
	t      *testing.T
	s      *store.Store
	site   *httptest.Server
	cs     *mcp.ClientSession
	token  string
	tokens int
	ledger string // 有值時每次呼叫都帶上這個帳本
	check  validator.Validator
	mu     sync.Mutex
	last   exchange
	used   map[string]*toolUse
	out    *outside
}

func allScopes() string {
	var out []string
	for _, s := range apitoken.Scopes() {
		out = append(out, string(s))
	}
	return strings.Join(out, " ")
}

// contract 是照 asset_openapi.yaml 建立的驗證器。內容不變，而建立一次要好幾秒，所以整批測試共用。
var contract = sync.OnceValues(func() (validator.Validator, error) {
	source, err := os.ReadFile(filepath.Join("..", "..", "..", "asset_openapi.yaml"))
	if err != nil {
		return nil, err
	}
	doc, err := libopenapi.NewDocument(source)
	if err != nil {
		return nil, err
	}
	check, issues := validator.NewValidator(doc, config.WithStandardBodyDecoders())
	if len(issues) != 0 || check == nil {
		return nil, fmt.Errorf("無法建立 OpenAPI 驗證器：%v", issues)
	}
	return check, nil
})

func newRig(t *testing.T) *rig {
	t.Helper()
	check, err := contract()
	if err != nil {
		t.Fatal(err)
	}
	r := &rig{t: t, s: testdb.New(t), check: check, used: map[string]*toolUse{}, out: &outside{}}
	testdb.User(t, r.s, "evan")
	app := testapp.New(t, r.s, testapp.Options{HTTP: r.out, Env: map[string]string{
		"INVOS_CONNECTION_ENCRYPTION_KEY": "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
	}})
	r.site = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) { r.record(app.Handler, w, req) }))
	t.Cleanup(r.site.Close)
	r.login(allScopes())
	return r
}

func (r *rig) record(next http.Handler, w http.ResponseWriter, req *http.Request) {
	body, _ := io.ReadAll(req.Body)
	req.Body = io.NopCloser(bytes.NewReader(body))
	req.Header.Del("Accept-Encoding") // 不壓縮才能核對內容
	rec := httptest.NewRecorder()
	next.ServeHTTP(rec, req)
	x := exchange{method: req.Method, target: req.URL.String(), body: string(body), status: rec.Code, reply: rec.Body.String()}
	if strings.HasPrefix(rec.Header().Get("Content-Type"), "application/json") {
		copied := httptest.NewRequest(req.Method, req.URL.String(), bytes.NewReader(body))
		copied.Header = req.Header.Clone()
		ok, failures := r.check.ValidateHttpResponse(copied, &http.Response{
			StatusCode: rec.Code, Header: http.Header{"Content-Type": {"application/json"}}, Body: io.NopCloser(strings.NewReader(x.reply)),
		})
		if !ok {
			for _, f := range failures {
				text := f.Reason
				for _, s := range f.SchemaValidationErrors {
					text += " | " + s.FieldPath + " " + s.Reason
				}
				x.contract = append(x.contract, text)
			}
		}
	}
	r.mu.Lock()
	r.last = x
	r.mu.Unlock()
	for k, v := range rec.Header() {
		w.Header()[k] = v
	}
	w.WriteHeader(rec.Code)
	_, _ = w.Write(rec.Body.Bytes())
}

// login 換一組新的權杖再連線。每組權杖 5 分鐘只能寫入 120 次，而測試的時鐘是固定的。
func (r *rig) login(scopes string) {
	r.t.Helper()
	r.tokens++
	r.token = fmt.Sprintf("ap_api_review_%d", r.tokens)
	testdb.Exec(r.t, r.s, `INSERT INTO api_tokens (id, user_id, name, token_hash, token_prefix, scopes, created_at, last_used_at, expires_at, revoked_at)
		VALUES ($1, 'evan', 'review', $2, 'review', $3, 1, 0, 0, 0)`, fmt.Sprintf("review-%d", r.tokens), fmt.Sprintf("%x", sha256.Sum256([]byte(r.token))), scopes)
	api, err := newAPI(r.site.URL, r.token, true)
	if err != nil {
		r.t.Fatal(err)
	}
	server, err := api.server(r.t.Context(), catalog)
	if err != nil {
		r.t.Fatal(err)
	}
	r.cs = connect(r.t, server)
}

// try 呼叫工具，回傳解析後的內容、給 AI 看的文字，以及是否成功。
func (r *rig) try(name string, args obj) (any, string, bool) {
	r.t.Helper()
	r.mu.Lock()
	r.last = exchange{}
	r.mu.Unlock()
	sent := obj{}
	if r.ledger != "" && toolByName(r.t, name).InputSchema.Properties["ledgerId"] != nil {
		sent["ledgerId"] = r.ledger
	}
	for k, v := range args {
		sent[k] = v
	}
	res, err := r.cs.CallTool(r.t.Context(), &mcp.CallToolParams{Name: name, Arguments: sent})
	if err != nil {
		r.t.Fatalf("%s：%v", name, err)
	}
	text := res.Content[0].(*mcp.TextContent).Text
	var out any
	if !res.IsError {
		if err := json.Unmarshal([]byte(text), &out); err != nil {
			r.t.Fatalf("%s 的回應不是 JSON：%s", name, text)
		}
	}
	return out, text, !res.IsError
}

func (r *rig) use(name string) *toolUse {
	if r.used[name] == nil {
		r.used[name] = &toolUse{}
	}
	return r.used[name]
}

// must 是照文件應該成功的呼叫。write 會自動加上 confirm。
func (r *rig) must(name string, args obj) any {
	r.t.Helper()
	out, text, ok := r.try(name, args)
	u := r.use(name)
	if !ok {
		u.problems = append(u.problems, fmt.Sprintf("失敗：%s ← %s %s %s → %d %s", text, r.last.method, r.last.target, r.last.body, r.last.status, clip(r.last.reply)))
		r.t.Errorf("%s 應該成功，%s", name, u.problems[len(u.problems)-1])
		return nil
	}
	u.ok++
	for _, c := range r.last.contract {
		p := "回應不符合 OpenAPI：" + clip(c)
		if !slices.Contains(u.problems, p) {
			u.problems = append(u.problems, p)
			r.t.Errorf("%s %s\n內容 %s", name, p, clip(r.last.reply))
		}
	}
	return out
}

func (r *rig) write(name string, args obj) any {
	r.t.Helper()
	return r.must(name, confirmed(args))
}

func confirmed(args obj) obj {
	out := obj{"confirm": true}
	for k, v := range args {
		out[k] = v
	}
	return out
}

// refused 是應該被伺服器拒絕的呼叫，回傳伺服器實際說的原因。
func (r *rig) refused(name string, args obj, status int) string {
	r.t.Helper()
	_, text, ok := r.try(name, args)
	r.use(name).refused++
	if ok || r.last.status != status {
		r.t.Errorf("%s 應該得到 %d，得到 %d %s（%s）", name, status, r.last.status, clip(r.last.reply), text)
	}
	return r.last.reply
}

func clip(s string) string {
	if r := []rune(s); len(r) > 700 {
		return string(r[:700]) + "…"
	}
	return s
}

// at 依序取出巢狀欄位，數字代表陣列的位置。
func at(v any, path ...any) any {
	for _, p := range path {
		switch k := p.(type) {
		case string:
			m, _ := v.(obj)
			v = m[k]
		case int:
			list, _ := v.([]any)
			if k >= len(list) {
				return nil
			}
			v = list[k]
		}
	}
	return v
}

func (r *rig) id(v any, path ...any) string {
	r.t.Helper()
	s, _ := at(v, path...).(string)
	if s == "" {
		r.t.Fatalf("回應裡沒有 %v：%v", path, v)
	}
	return s
}

// find 從清單找出 key 是 value 的那一筆。
func find(list any, key string, value any) obj {
	rows, _ := list.([]any)
	for _, row := range rows {
		if m, _ := row.(obj); m[key] == value {
			return m
		}
	}
	return nil
}

func (r *rig) report() {
	ops, err := parseCatalog(catalog)
	if err != nil {
		r.t.Fatal(err)
	}
	good, bad, never := 0, 0, 0
	for _, op := range ops {
		u := r.used[op.Name]
		switch {
		case u == nil || u.ok == 0:
			never++
			r.t.Errorf("沒有成功過：%s", op.Name)
		case len(u.problems) > 0:
			bad++
		default:
			good++
		}
	}
	r.t.Logf("共 %d 個工具：成功且符合契約 %d，有問題 %d，沒有成功過 %d", len(ops), good, bad, never)
}

// upload 用公開 API 上傳照片，本機 MCP 沒有提供這個操作。
func (r *rig) upload(txID string) any {
	r.t.Helper()
	var body bytes.Buffer
	form := multipart.NewWriter(&body)
	part, _ := form.CreatePart(textproto.MIMEHeader{"Content-Disposition": {`form-data; name="photos"; filename="a.png"`}, "Content-Type": {"image/png"}})
	_, _ = part.Write([]byte("\x89PNG\r\n\x1a\nreview"))
	_ = form.Close()
	status, reply := r.http("POST", "/api/v1/ledger/transactions/"+txID+"/attachments", body.String(), "Content-Type", form.FormDataContentType())
	if status != 201 {
		r.t.Fatalf("上傳照片得到 %d %s", status, reply)
	}
	var out any
	_ = json.Unmarshal([]byte(reply), &out)
	return out
}

func (r *rig) http(method, path, body string, headers ...string) (int, string) {
	r.t.Helper()
	req, err := http.NewRequestWithContext(r.t.Context(), method, r.site.URL+path, strings.NewReader(body))
	if err != nil {
		r.t.Fatal(err)
	}
	req.Header.Set("Authorization", "Bearer "+r.token)
	if body != "" {
		req.Header.Set("Content-Type", "application/json")
	}
	if r.ledger != "" {
		req.Header.Set("X-Ledger-Id", r.ledger)
	}
	for i := 0; i+1 < len(headers); i += 2 {
		req.Header.Set(headers[i], headers[i+1])
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		r.t.Fatal(err)
	}
	defer func() { _ = resp.Body.Close() }()
	b, _ := io.ReadAll(resp.Body)
	return resp.StatusCode, string(b)
}

// outside 是假的證交所、櫃買、Yahoo、匯率服務與發票存摺。沒有模擬的網址會記下來並回 404。
type outside struct {
	mu      sync.Mutex
	calls   []string
	unknown []string
}

func (o *outside) take() []string {
	o.mu.Lock()
	defer o.mu.Unlock()
	calls := o.calls
	o.calls = nil
	return calls
}

func (o *outside) RoundTrip(req *http.Request) (*http.Response, error) {
	address := req.URL.String()
	o.mu.Lock()
	o.calls = append(o.calls, address)
	o.mu.Unlock()
	reply := func(status int, v any) (*http.Response, error) {
		b, err := json.Marshal(v)
		if err != nil {
			return nil, err
		}
		return &http.Response{StatusCode: status, Status: fmt.Sprint(status), ProtoMajor: 1, ProtoMinor: 1,
			Header: http.Header{"Content-Type": {"application/json"}}, Body: io.NopCloser(bytes.NewReader(b)), Request: req}, nil
	}
	month := func() string { // 20261201 → 115/12/
		d := req.URL.Query().Get("date")
		var y, m int
		_, _ = fmt.Sscanf(d, "%4d%2d", &y, &m)
		return fmt.Sprintf("%d/%02d/", y-1911, m)
	}
	switch {
	case strings.Contains(address, "getStockInfo.jsp"):
		code := strings.TrimSuffix(strings.SplitN(req.URL.Query().Get("ex_ch"), "_", 2)[1], ".tw")
		return reply(200, obj{"msgArray": []obj{{"c": code, "n": "假的" + code, "z": "1000", "y": "990", "d": "20261223", "t": "11:00:00"}}})
	case strings.Contains(address, "FMTQIK"), strings.Contains(address, "/STOCK_DAY?"):
		return reply(200, obj{"stat": "OK", "data": [][]string{{month() + "01", "1,000", "1,000,000", "990", "1,010", "980", "1,000", "+1", "10"}}})
	case strings.Contains(address, "holidaySchedule"), strings.Contains(address, "STOCK_DAY_ALL"), strings.Contains(address, "tpex_mainboard"):
		return reply(200, []obj{})
	case strings.Contains(address, "TWT49U?"):
		return reply(200, obj{"stat": "OK", "data": [][]any{{"115年12月10日", "2330", "台積電", "1000", "995", "5", "息"}}})
	case strings.Contains(address, "/v8/finance/chart/"):
		return reply(200, obj{"chart": obj{"result": []obj{{
			"meta":      obj{"symbol": "AAPL", "longName": "Apple", "currency": "USD", "regularMarketPrice": 200, "regularMarketTime": 1797000000},
			"timestamp": []int64{1797000000}, "indicators": obj{"quote": []obj{{"close": []float64{200}}}},
		}}}})
	case strings.Contains(address, "/v1/finance/search"):
		return reply(200, obj{"quotes": []obj{{"symbol": "AAPL", "longname": "Apple Inc.", "quoteType": "EQUITY"}}})
	case strings.Contains(address, "exchangerate-api.com"):
		return reply(200, obj{"result": "success", "conversion_rates": obj{"TWD": 1, "USD": 0.03125, "JPY": 5}})
	case strings.Contains(address, "mdata-mcp.invos.com.tw"):
		return o.invoices(req, reply)
	}
	o.mu.Lock()
	o.unknown = append(o.unknown, address)
	o.mu.Unlock()
	return reply(404, obj{})
}

func (o *outside) invoices(req *http.Request, reply func(int, any) (*http.Response, error)) (*http.Response, error) {
	if req.Method != http.MethodPost {
		return reply(405, obj{})
	}
	var m struct {
		ID     jsontext.Value `json:"id"`
		Method string         `json:"method"`
		Params struct {
			ProtocolVersion string `json:"protocolVersion"`
			Name            string `json:"name"`
		} `json:"params"`
	}
	b, _ := io.ReadAll(req.Body)
	if err := json.Unmarshal(b, &m); err != nil {
		return nil, err
	}
	if len(m.ID) == 0 {
		return reply(202, nil)
	}
	var result any
	switch {
	case m.Method == "initialize":
		result = obj{"protocolVersion": m.Params.ProtocolVersion, "capabilities": obj{"tools": obj{}}, "serverInfo": obj{"name": "fixture", "version": "1"}}
	case m.Params.Name == "get_current_invoice_period":
		result = obj{"content": []any{}, "structuredContent": obj{"period": "11512"}}
	default:
		result = obj{"content": []any{}, "structuredContent": obj{
			"paging": obj{"current_page": 1, "total_pages": 1, "total_count": 1},
			"invoices": []obj{{"invoice_number": "AB00000001", "invoice_datetime": "2026-12-05 14:00:00 +0800", "price": "300.00", "currency": "TWD",
				"seller": obj{"name": "測試店家"}, "items": []obj{{"name": "便當", "total_price": "300"}}}},
		}}
	}
	return reply(200, obj{"jsonrpc": "2.0", "id": m.ID, "result": result})
}
