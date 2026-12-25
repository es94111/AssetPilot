package mcpserver

import (
	"bytes"
	"cmp"
	"encoding/json/v2"
	"io"
	"net/http"
	"regexp"
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/mcpauth"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	maxBody  = 4 << 20 // DEFAULT_MAX_REQUEST_BODY_SIZE
	maxBatch = 100     // MAX_BATCH_SIZE
)

// 這裡用到的 JSON-RPC 錯誤代碼。
const (
	codeTransport      = -32000
	codeInvalidRequest = -32600
	codeMethodNotFound = -32601
	codeInvalidParams  = -32602
	codeInternal       = -32603
	codeParse          = -32700
)

// endpoint 處理一個 POST 請求，用完就丟。
type endpoint struct {
	d   *core.Deps
	who *mcpauth.Credential
	// run 執行通過參數檢查的工具。測試通訊協定時換成替身，不需要資料庫。
	run     func(*http.Request, *tool, arguments) (text string, failed bool)
	version string // AI 工具看到的版號，和 AssetPilot 相同
}

func newEndpoint(d *core.Deps, who *mcpauth.Credential, version string) *endpoint {
	return &endpoint{d: d, who: who, run: (&caller{d, who}).run, version: version}
}

type rpcError struct {
	Code    int    `json:"code"`
	Message string `json:"message"`
}

// failure 對應 createJsonErrorResponse，用於還沒開始處理訊息就能判斷的錯誤。
func failure(status, code int, text string) *httpapi.Response {
	b, err := json.Marshal(struct {
		Version string   `json:"jsonrpc"`
		Error   rpcError `json:"error"`
		ID      any      `json:"id"`
	}{"2.0", rpcError{code, text}, nil})
	if err != nil {
		status, b = http.StatusInternalServerError, nil
	}
	return httpapi.Bytes(status, "application/json", b)
}

// respond 對應 WebStandardStreamableHTTPServerTransport 的 handlePostRequest，檢查的順序不能改。
func (e *endpoint) respond(r *http.Request) *httpapi.Response {
	if accept := httpapi.Header(r.Header, "Accept"); !strings.Contains(accept, "application/json") || !strings.Contains(accept, "text/event-stream") {
		return failure(http.StatusNotAcceptable, codeTransport, "Not Acceptable: Client must accept both application/json and text/event-stream")
	}
	if !isJSON(httpapi.Header(r.Header, "Content-Type")) {
		return failure(http.StatusUnsupportedMediaType, codeTransport, "Unsupported Media Type: Content-Type must be application/json")
	}
	body, err := io.ReadAll(io.LimitReader(r.Body, maxBody+1))
	if len(body) > maxBody {
		return failure(http.StatusRequestEntityTooLarge, codeTransport, "Payload Too Large: Request body must not exceed 4194304 bytes")
	}
	var parsed any
	if err == nil {
		parsed, err = parseJSON(body)
	}
	if err != nil {
		return failure(http.StatusBadRequest, codeParse, "Parse error: Invalid JSON")
	}
	batch, isBatch := parsed.([]any)
	if !isBatch {
		batch = []any{parsed}
	}
	if len(batch) > maxBatch {
		return failure(http.StatusBadRequest, codeInvalidRequest, "Invalid Request: Batch must not exceed 100 messages")
	}
	messages := make([]message, len(batch))
	for i, v := range batch {
		var ok bool
		if messages[i], ok = parseMessage(v); !ok {
			return failure(http.StatusBadRequest, codeParse, "Parse error: Invalid JSON-RPC message")
		}
	}
	if slices.ContainsFunc(messages, message.isInitialize) {
		if len(messages) > 1 {
			return failure(http.StatusBadRequest, codeInvalidRequest, "Invalid Request: Only one initialization request is allowed")
		}
	} else if sent := r.Header.Values("Mcp-Protocol-Version"); len(sent) > 0 {
		if version := httpapi.Header(r.Header, "Mcp-Protocol-Version"); !slices.Contains(supportedVersions, version) {
			return failure(http.StatusBadRequest, codeTransport, unsupportedVersion(version))
		}
	}
	messages = slices.DeleteFunc(messages, func(m message) bool { return !m.request })
	if len(messages) == 0 {
		return httpapi.Empty(http.StatusAccepted)
	}
	return stream(e.answer(r, messages))
}

// isJSON 對應 isJsonContentType：只看分號前面的類型，後面的參數寫錯也接受。
// 參數以外的地方有逗號，代表兩個標頭被接在一起，無法判斷是哪一種。
func isJSON(header string) bool {
	kind, params, _ := strings.Cut(header, ";")
	if !strings.EqualFold(textx.Trim(kind), "application/json") {
		return false
	}
	return !strings.Contains(params, ",") || parameters.MatchString(params)
}

// parameters 是 Content-Type 分號後面的參數，逗號只能出現在引號裡。
var parameters = regexp.MustCompile(`^[ \t]*` + parameter + `(?:;[ \t]*` + parameter + `)*$`)

const parameter = `[-!#$%&'*+.^_|~\w\x60]+=(?:[-!#$%&'*+.^_|~\w\x60]+|"(?:[^"\\]|\\.)*")[ \t]*`

// answer 是一則訊息的回應。
type answer struct {
	id     any
	result any // 和 err 只會有一個
	err    *rpcError
	// step 是完成的先後。Node 同時開始處理整批訊息，不用讀資料的先完成。
	step int
}

const (
	stepUnknown   = iota // 沒有這個方法
	stepRejected         // 方法的參數不合規則
	stepImmediate        // 不需要讀資料
	stepArguments        // 工具的參數不合規則
	stepTool             // 執行工具
)

// stream 把回應寫成事件串流，每個回應一個事件。
//
// 依完成的先後排列，用戶端要用 id 配對。同一個 id 只回第一個，全部的 id 都回應後就結束。
func stream(answers []answer) *httpapi.Response {
	slices.SortStableFunc(answers, func(a, b answer) int { return cmp.Compare(a.step, b.step) })
	waiting := map[any]bool{}
	for _, a := range answers {
		waiting[a.id] = true
	}
	var body bytes.Buffer
	for _, a := range answers {
		if len(waiting) == 0 {
			break
		}
		delete(waiting, a.id)
		body.WriteString("event: message\ndata: ")
		body.Write(a.encode())
		body.WriteString("\n\n")
	}
	resp := httpapi.Bytes(http.StatusOK, "text/event-stream", nil)
	resp.Header.Set("Cache-Control", "no-cache, no-transform")
	resp.Header.Set("Connection", "keep-alive")
	resp.Header.Set("X-Accel-Buffering", "no")
	// 用 Stream 送出，外層才不會壓縮。no-transform 就是要求中間不要改動內容。
	resp.Stream = func(w http.ResponseWriter) error {
		_, err := w.Write(body.Bytes()) // nosemgrep: go.lang.security.audit.xss.no-direct-write-to-responsewriter.no-direct-write-to-responsewriter -- 內容類型固定是事件串流
		return err
	}
	return resp
}

// encode 的欄位順序和 Node 相同，成功與失敗的順序不一樣。
func (a answer) encode() []byte {
	id := a.id
	if n, ok := id.(float64); ok {
		id = store.JSNumber(n)
	}
	var v any = struct {
		Result  any    `json:"result"`
		Version string `json:"jsonrpc"`
		ID      any    `json:"id"`
	}{a.result, "2.0", id}
	if a.err != nil {
		v = struct {
			Version string    `json:"jsonrpc"`
			ID      any       `json:"id"`
			Error   *rpcError `json:"error"`
		}{"2.0", id, a.err}
	}
	b, err := json.Marshal(v)
	if err != nil {
		return []byte(`{"jsonrpc":"2.0","id":null,"error":{"code":-32603,"message":"Internal error"}}`)
	}
	return b
}
