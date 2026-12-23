package mcpserver

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"math"
	"slices"
	"strconv"
	"strings"
)

// supportedVersions 對應 SUPPORTED_PROTOCOL_VERSIONS，第一個是最新的。
// 用戶端要求其他版本時回覆最新的，由用戶端決定要不要繼續。
var supportedVersions = []string{"2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05", "2024-10-07"}

const (
	methodInitialize = "initialize"
	methodPing       = "ping"
	methodListTools  = "tools/list"
	methodCallTool   = "tools/call"
)

// message 是一則 JSON-RPC 訊息。只有 request 才需要回應，通知與回應收下就好。
type message struct {
	fields  map[string]any
	request bool
	id      any // 文字或整數，原樣放回回應
	method  string
	params  any // 沒有這個欄位時是 undefined
}

// parseJSON 對應 JSON.parse(new TextDecoder().decode(body))。
//
// 用第 1 版 encoding/json：重複的欄位以最後一個為準，壞字元換成 U+FFFD，和 JavaScript 相同。
func parseJSON(body []byte) (any, error) {
	dec := json.NewDecoder(bytes.NewReader(bytes.TrimPrefix(body, []byte("\ufeff"))))
	dec.UseNumber() // 超出範圍的數字在 JavaScript 是 Infinity，直接解碼會變成錯誤
	var v any
	if err := dec.Decode(&v); err != nil {
		return nil, err
	}
	if _, err := dec.Token(); !errors.Is(err, io.EOF) {
		return nil, strconv.ErrSyntax
	}
	return floats(v), nil
}

func floats(v any) any {
	switch x := v.(type) {
	case json.Number:
		f, _ := strconv.ParseFloat(string(x), 64)
		return f
	case []any:
		for i := range x {
			x[i] = floats(x[i])
		}
	case map[string]any:
		for k := range x {
			x[k] = floats(x[k])
		}
	}
	return v
}

func anID(v any) bool {
	switch x := v.(type) {
	case string:
		return true
	case float64:
		return x == math.Trunc(x) && math.Abs(x) <= maxSafeInteger
	}
	return false
}

const relatedTask = "io.modelcontextprotocol/related-task"

// requestMeta 對應 RequestMetaSchema。
var requestMeta = object(
	member{"progressToken", optional(func(v any, path []any) []issue {
		if anID(v) {
			return nil
		}
		return []issue{{Code: "invalid_union", Path: path, Message: "Invalid input"}}
	})},
	member{relatedTask, optional(object(member{"taskId", aString}))},
)

var withMeta = object(member{"_meta", optional(requestMeta)})

// parseMessage 對應 JSONRPCMessageSchema，看不懂時回傳 false。多了不認得的欄位也算看不懂。
func parseMessage(v any) (message, bool) {
	fields, ok := v.(map[string]any)
	if !ok || fields["jsonrpc"] != "2.0" {
		return message{}, false
	}
	only := func(names ...string) bool {
		for name := range fields {
			if name != "jsonrpc" && !slices.Contains(names, name) {
				return false
			}
		}
		return true
	}
	id, hasID := fields["id"]
	if hasID && !anID(id) {
		return message{}, false
	}
	if method, ok := fields["method"].(string); ok && only("id", "method", "params") {
		params := at(fields, "params")
		return message{fields, hasID, id, method, params}, optional(withMeta)(params, nil) == nil
	}
	if result, ok := fields["result"]; ok && hasID && only("id", "result") {
		return message{fields: fields}, withMeta(result, nil) == nil
	}
	failure, ok := fields["error"].(map[string]any)
	if !ok || !only("id", "error") {
		return message{}, false
	}
	code, _ := failure["code"].(float64)
	_, numeric := failure["code"].(float64)
	_, text := failure["message"].(string)
	return message{fields: fields}, numeric && text && anID(code)
}

// clientCapabilities 對應 ClientCapabilitiesSchema。
var clientCapabilities = object(
	member{"experimental", optional(record(anyObject))},
	member{"sampling", optional(object(member{"context", optional(anyObject)}, member{"tools", optional(anyObject)}))},
	member{"elicitation", optional(both(
		object(
			member{"form", optional(both(object(member{"applyDefaults", optional(aBoolean)}), record(nil)))},
			member{"url", optional(anyObject)},
		), record(nil)))},
	member{"roots", optional(object(member{"listChanged", optional(aBoolean)}))},
	member{"tasks", optional(object(
		member{"list", optional(anyObject)}, member{"cancel", optional(anyObject)},
		member{"requests", optional(object(
			member{"sampling", optional(object(member{"createMessage", optional(anyObject)}))},
			member{"elicitation", optional(object(member{"create", optional(anyObject)}))},
		))},
	))},
	member{"extensions", optional(record(anyObject))},
)

// requestSchemas 是各方法的完整規則。訊息本身已經通過 parseMessage，這裡檢查 params 的內容。
var requestSchemas = map[string]check{
	methodInitialize: object(member{"params", object(
		member{"_meta", optional(requestMeta)}, member{"protocolVersion", aString}, member{"capabilities", clientCapabilities},
		member{"clientInfo", object(
			member{"name", aString}, member{"title", optional(aString)},
			member{"icons", optional(list(object(
				member{"src", aString}, member{"mimeType", optional(aString)}, member{"sizes", optional(list(aString))},
				member{"theme", optional(oneOf("light", "dark"))},
			)))},
			member{"version", aString}, member{"websiteUrl", optional(aString)}, member{"description", optional(aString)},
		)},
	)}),
	methodPing:      object(member{"params", optional(withMeta)}),
	methodListTools: object(member{"params", optional(object(member{"_meta", optional(requestMeta)}, member{"cursor", optional(aString)}))}),
	methodCallTool: object(member{"params", object(
		member{"_meta", optional(requestMeta)}, member{"task", optional(taskMetadata)}, member{"name", aString}, member{"arguments", optional(record(nil))},
	)}),
}

var taskMetadata = object(member{"ttl", optional(aNumber)})

// isInitialize 對應 isInitializeRequest。內容不完整的 initialize 當成一般請求處理。
func (m message) isInitialize() bool {
	return m.method == methodInitialize && requestSchemas[methodInitialize](m.fields, nil) == nil
}

// asksForTask 對應 isTaskAugmentedRequestParams。Node 與這裡都不提供背景任務。
func (m message) asksForTask() bool {
	params, ok := m.params.(map[string]any)
	if !ok {
		return false
	}
	task, ok := params["task"]
	return ok && taskMetadata(task, nil) == nil
}

// protocolVersion 是 initialize 之後使用的版本。
func (m message) protocolVersion() string {
	params, _ := m.params.(map[string]any)
	if asked, _ := params["protocolVersion"].(string); slices.Contains(supportedVersions, asked) {
		return asked
	}
	return supportedVersions[0]
}

func unsupportedVersion(asked string) string {
	return "Bad Request: Unsupported protocol version: " + asked + " (supported versions: " + strings.Join(supportedVersions, ", ") + ")"
}
