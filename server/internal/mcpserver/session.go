package mcpserver

import (
	"context"
	"encoding/json"
	"encoding/json/jsontext"
	jsonv2 "encoding/json/v2"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"slices"
	"sync"

	"github.com/modelcontextprotocol/go-sdk/jsonrpc"
	"github.com/modelcontextprotocol/go-sdk/mcp"
)

const serverName, serverVersion = "assetpilot-mcp", "1.0.0"

// answer 依序處理每則訊息。不合規則的在這裡就回應，文字和 Node 相同；其餘交給 SDK。
//
// 一則做完才做下一則，同一批裡先新增、後查詢時一定查得到剛新增的資料。
func (e *endpoint) answer(r *http.Request, messages []message) []answer {
	out := make([]answer, len(messages))
	var s *session
	defer func() {
		if s != nil {
			s.close()
		}
	}()
	for i, m := range messages {
		// nosemgrep: trailofbits.go.invalid-usage-of-modified-variable.invalid-usage-of-modified-variable -- connect 失敗時 s 是 nil，下面會先檢查
		a, call := e.prepare(m)
		if call != nil {
			if s == nil {
				var err error
				if s, err = e.connect(r); err != nil {
					e.d.Log.Error("無法建立 MCP 工作階段", "err", err)
					a.err = &rpcError{codeInternal, "Internal error"}
				}
			}
			if s != nil {
				a.result, a.err = s.do(m.method, call)
			}
		}
		out[i] = a
	}
	return out
}

// prepare 檢查一則訊息。第二個值是要交給 SDK 的參數，nil 代表已經有結果。
func (e *endpoint) prepare(m message) (answer, any) {
	a := answer{id: m.id}
	reject := func(step, code int, text string) (answer, any) {
		a.step, a.err = step, &rpcError{code, text}
		return a, nil
	}
	schema, known := requestSchemas[m.method]
	if !known {
		return reject(stepUnknown, codeMethodNotFound, "Method not found")
	}
	if m.asksForTask() {
		return reject(stepRejected, codeInternal, "Server does not support task creation (required for "+m.method+")")
	}
	if issues := schema(m.fields, nil); issues != nil {
		return reject(stepRejected, codeInternal, zodMessage(issues))
	}
	a.step = stepImmediate
	switch m.method {
	case methodInitialize:
		return a, &mcp.InitializeParams{ProtocolVersion: m.protocolVersion()}
	case methodCallTool:
		return e.prepareTool(a, m.params.(map[string]any))
	}
	return a, struct{}{}
}

// prepareTool 找出工具並檢查參數。這裡的錯誤屬於工具的結果，AI 看得到，可以自己修正。
func (e *endpoint) prepareTool(a answer, params map[string]any) (answer, any) {
	name := params["name"].(string)
	tools := visible(e.who)
	i := slices.IndexFunc(tools, func(t *tool) bool { return t.name == name })
	if i < 0 {
		a.result = toolError("MCP error -32602: Tool " + name + " not found")
		return a, nil
	}
	args, issues := tools[i].check(params["arguments"])
	if issues != nil {
		a.step = stepArguments
		a.result = toolError("MCP error -32602: Input validation error: Invalid arguments for tool " + name + ": " + toolMessage(issues))
		return a, nil
	}
	a.step = stepTool
	return a, &mcp.CallToolParams{Name: name, Arguments: args}
}

// toolResult 對應 createToolError 與 toolResult。
type toolResult struct {
	Content []textContent `json:"content"`
	IsError bool          `json:"isError,omitzero"`
}

type textContent struct {
	Type string `json:"type"`
	Text string `json:"text"`
}

func toolError(text string) toolResult { return toolResult{[]textContent{{"text", text}}, true} }

// session 是一個請求專用的 SDK 工作階段。請求結束就關閉，不保留任何狀態。
type session struct {
	*mcp.ServerSession
	wire *wire
	log  *slog.Logger
	next float64
}

func (e *endpoint) connect(r *http.Request) (*session, error) {
	server := mcp.NewServer(&mcp.Implementation{Name: serverName, Version: serverVersion}, &mcp.ServerOptions{
		Capabilities: &mcp.ServerCapabilities{Tools: &mcp.ToolCapabilities{ListChanged: true}}, // 沒有指定時 SDK 會多宣告 logging
	})
	tools := visible(e.who)
	for _, t := range tools {
		server.AddTool(&mcp.Tool{Name: t.name, InputSchema: json.RawMessage(`{"type":"object"}`)}, func(_ context.Context, req *mcp.CallToolRequest) (*mcp.CallToolResult, error) {
			given := map[string]any{}
			if len(req.Params.Arguments) > 0 { // 沒有任何參數時 SDK 會省略整個欄位
				args, err := parseJSON(req.Params.Arguments)
				if err != nil {
					return nil, err
				}
				given, _ = args.(map[string]any)
			}
			text, failed := e.run(r, t, given)
			return &mcp.CallToolResult{Content: []mcp.Content{&mcp.TextContent{Text: text}}, IsError: failed}, nil
		})
	}
	server.AddReceivingMiddleware(likeNode(tools))
	// 用戶端在其他請求已經完成 initialize，所以直接從完成的狀態開始。
	state := &mcp.ServerSessionState{InitializeParams: &mcp.InitializeParams{ProtocolVersion: supportedVersions[0]}, InitializedParams: &mcp.InitializedParams{}}
	w := &wire{in: make(chan jsonrpc.Message), out: make(chan *jsonrpc.Response), done: make(chan struct{})}
	// 使用者離開時由工具自己依 r.Context() 中止，工作階段等它結束才關閉。
	ss, err := server.Connect(context.WithoutCancel(r.Context()), w, &mcp.ServerSessionOptions{State: state})
	if err != nil {
		return nil, err
	}
	return &session{ServerSession: ss, wire: w, log: e.d.Log}, nil
}

func (s *session) close() { _ = s.Close() }

// do 送出一個請求並等待結果。編號由這裡產生，用戶端的編號可能重複。
func (s *session) do(method string, params any) (any, *rpcError) {
	internal := &rpcError{codeInternal, "Internal error"}
	s.next++
	id, idErr := jsonrpc.MakeID(s.next)
	raw, err := jsonv2.Marshal(params)
	if err = errors.Join(idErr, err); err != nil {
		s.log.Error("無法產生 MCP 請求", "method", method, "err", err)
		return nil, internal
	}
	select {
	case s.wire.in <- &jsonrpc.Request{ID: id, Method: method, Params: raw}:
	case <-s.wire.done:
		return nil, internal
	}
	select {
	case resp := <-s.wire.out:
		if resp.Error != nil {
			s.log.Error("MCP 套件無法處理請求", "method", method, "err", resp.Error)
			return nil, internal
		}
		return jsontext.Value(resp.Result), nil
	case <-s.wire.done:
		return nil, internal
	}
}

// likeNode 把 SDK 的 initialize 與 tools/list 換成和 Node 相同的內容，差異見套件註解。
func likeNode(tools []*tool) mcp.Middleware {
	return func(next mcp.MethodHandler) mcp.MethodHandler {
		return func(ctx context.Context, method string, req mcp.Request) (mcp.Result, error) {
			switch method {
			case methodInitialize:
				params, _ := req.GetParams().(*mcp.InitializeParams)
				return &rawResult{value: initialized{
					params.ProtocolVersion, capabilities{toolCapabilities{true}}, implementation{serverName, serverVersion},
				}}, nil
			case methodListTools:
				list := struct {
					Tools []descriptor `json:"tools"`
				}{}
				for _, t := range tools {
					list.Tools = append(list.Tools, t.descriptor())
				}
				return &rawResult{value: list}, nil
			}
			return next(ctx, method, req)
		}
	}
}

type toolCapabilities struct {
	ListChanged bool `json:"listChanged"`
}

type capabilities struct {
	Tools toolCapabilities `json:"tools"`
}

type implementation struct {
	Name    string `json:"name"`
	Version string `json:"version"`
}

type initialized struct {
	ProtocolVersion string         `json:"protocolVersion"`
	Capabilities    capabilities   `json:"capabilities"`
	ServerInfo      implementation `json:"serverInfo"`
}

// rawResult 讓 SDK 原樣送出 value。
type rawResult struct {
	mcp.ResultBase
	value any
}

func (r *rawResult) MarshalJSON() ([]byte, error) { return jsonv2.Marshal(r.value) }

// wire 是 SDK 與這個端點之間的連線，只存在於一個請求裡。
type wire struct {
	in   chan jsonrpc.Message
	out  chan *jsonrpc.Response
	done chan struct{}
	once sync.Once
}

func (w *wire) Connect(context.Context) (mcp.Connection, error) { return w, nil }

func (w *wire) Read(ctx context.Context) (jsonrpc.Message, error) {
	select {
	case m := <-w.in:
		return m, nil
	case <-w.done:
		return nil, io.EOF
	case <-ctx.Done():
		return nil, ctx.Err()
	}
}

// Write 只轉交回應。伺服器主動送出的通知沒有對應的請求，Node 也不會送到用戶端。
func (w *wire) Write(_ context.Context, m jsonrpc.Message) error {
	resp, ok := m.(*jsonrpc.Response)
	if !ok {
		return nil
	}
	select {
	case w.out <- resp:
		return nil
	case <-w.done:
		return io.ErrClosedPipe
	}
}

func (w *wire) Close() error {
	w.once.Do(func() { close(w.done) })
	return nil
}

func (w *wire) SessionID() string { return "" }
