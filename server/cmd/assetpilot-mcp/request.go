package main

import (
	"bytes"
	"context"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"mime"
	"net/http"
	"net/netip"
	"net/url"
	"regexp"
	"slices"
	"strings"
	"time"

	"github.com/google/jsonschema-go/jsonschema"
)

const (
	maxBody     = 64 << 10 // 與 apitoken.ReadBody 一致
	maxQuery    = 16 << 10
	maxResponse = 4 << 20
)

type api struct {
	origin, token string
	allowWrites   bool
	client        *http.Client
}

func newAPI(base, token string, writes bool) (*api, error) {
	u, err := url.Parse(base)
	if err != nil || u.Hostname() == "" || u.User != nil || u.Opaque != "" ||
		(u.EscapedPath() != "" && u.EscapedPath() != "/") || strings.ContainsAny(base, "?#") {
		return nil, errors.New("ASSETPILOT_URL 須為站點根網址，不可含帳密、路徑、查詢或片段")
	}
	host := u.Hostname()
	ip, _ := netip.ParseAddr(host)
	local := strings.EqualFold(host, "localhost") || ip.IsLoopback()
	if u.Scheme != "https" && (!local || u.Scheme != "http") {
		return nil, errors.New("ASSETPILOT_URL 須用 HTTPS，只有本機回環位址可用 HTTP")
	}
	if token == "" || strings.ContainsFunc(token, func(c rune) bool { return c < 33 || c > 126 }) {
		return nil, errors.New("請設定有效的 ASSETPILOT_API_TOKEN")
	}
	return &api{
		origin: u.Scheme + "://" + u.Host, token: token, allowWrites: writes,
		client: &http.Client{
			Timeout:       20 * time.Second,
			CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
			Transport: &http.Transport{
				MaxResponseHeaderBytes: 64 << 10,
				MaxConnsPerHost:        8,
				IdleConnTimeout:        60 * time.Second,
			},
		},
	}, nil
}

type request struct {
	path, ledger string
	body         jsontext.Value
}

var (
	// 允許 personal:<userID> 帳本與一般 ID，禁止任何路徑分隔或百分比編碼。
	validID  = regexp.MustCompile(`^[a-zA-Z0-9_~-][a-zA-Z0-9_~.:-]{0,255}$`)
	errInput = errors.New("工具參數不符合規格，請檢查欄位、型別與必填項目")
)

func (op operation) prepare(raw []byte) (request, error) {
	if len(raw) == 0 {
		raw = []byte("{}")
	}
	var args map[string]any
	if len(raw) > 128<<10 || json.Unmarshal(raw, &args) != nil || args == nil {
		return request{}, errInput
	}
	if op.Method != http.MethodGet && args["confirm"] != true {
		return request{}, errors.New("寫入前須先取得使用者同意，並明確提供 confirm=true")
	}
	if op.validator.Validate(args) != nil {
		return request{}, errInput
	}
	call := request{path: op.Path}
	for k, v := range args {
		if op.InputSchema.Properties[k] == nil {
			return request{}, errInput
		}
		switch k {
		case "query", "body", "confirm":
		case "ledgerId":
			call.ledger, _ = v.(string)
			if !validID.MatchString(call.ledger) {
				return request{}, errInput
			}
		default:
			id, _ := v.(string)
			placeholder := "{" + k + "}"
			if !validID.MatchString(id) || !strings.Contains(call.path, placeholder) {
				return request{}, errInput
			}
			call.path = strings.ReplaceAll(call.path, placeholder, id)
		}
	}
	if strings.Contains(call.path, "{") || call.path != op.Path && op.fixedPaths[call.path] {
		return request{}, errInput
	}
	// 原樣傳遞通過驗證的 JSON，避免金額、整數 ID 先轉成浮點數再寫回。
	var values map[string]jsontext.Value
	if err := json.Unmarshal(raw, &values); err != nil {
		return request{}, errInput
	}
	if body, ok := values["body"]; ok {
		if op.Method == http.MethodGet || body.Kind() != '{' || len(body) > maxBody {
			return request{}, errInput
		}
		for k := range args["body"].(map[string]any) {
			if strings.EqualFold(k, "ledgerId") {
				return request{}, errInput
			}
		}
		call.body = body
	}
	if q, ok := values["query"]; ok {
		encoded, err := encodeQuery(q, op.InputSchema.Properties["query"], op.CommaSeparated)
		if err != nil {
			return request{}, err
		}
		if encoded != "" {
			call.path += "?" + encoded
		}
	}
	return call, nil
}

func encodeQuery(raw jsontext.Value, schema *jsonschema.Schema, commaSeparated []string) (string, error) {
	var query map[string]jsontext.Value
	if err := json.Unmarshal(raw, &query); err != nil || query == nil {
		return "", errInput
	}
	values := url.Values{}
	for k, v := range query {
		if schema.Properties[k] == nil || strings.EqualFold(k, "ledgerId") {
			return "", errInput
		}
		items := []jsontext.Value{v}
		if v.Kind() == '[' {
			if err := json.Unmarshal(v, &items); err != nil {
				return "", errInput
			}
		}
		csv := slices.Contains(commaSeparated, k)
		for _, item := range items {
			switch item.Kind() {
			case '"':
				var s string
				if err := json.Unmarshal(item, &s); err != nil {
					return "", errInput
				}
				if csv && (strings.TrimSpace(s) == "" || strings.Contains(s, ",")) {
					return "", errInput
				}
				values.Add(k, s)
			case '0', 't', 'f':
				values.Add(k, item.String())
			default:
				return "", errInput
			}
		}
		if csv && len(items) > 0 {
			values.Set(k, strings.Join(values[k], ","))
		}
	}
	encoded := values.Encode()
	if len(encoded) > maxQuery {
		return "", errInput
	}
	return encoded, nil
}

func (a *api) send(ctx context.Context, method string, call request) ([]byte, error) {
	if method != http.MethodGet && !a.allowWrites {
		return nil, errors.New("本機轉接器目前只允許讀取")
	}
	req, err := http.NewRequestWithContext(ctx, method, a.origin+call.path, bytes.NewReader(call.body))
	if err != nil {
		return nil, errInput
	}
	req.Header.Set("Authorization", "Bearer "+a.token)
	req.Header.Set("Accept", "application/json")
	if call.ledger != "" {
		req.Header.Set("X-Ledger-Id", call.ledger)
	}
	if call.body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	resp, err := a.client.Do(req)
	if err != nil {
		return nil, errors.New("AssetPilot 連線失敗或逾時")
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("AssetPilot 回應 HTTP %d", resp.StatusCode)
	}
	if resp.StatusCode == http.StatusNoContent {
		return []byte("null"), nil
	}
	contentType, _, _ := mime.ParseMediaType(resp.Header.Get("Content-Type"))
	raw, err := io.ReadAll(io.LimitReader(resp.Body, maxResponse+1))
	if err != nil || len(raw) > maxResponse {
		return nil, errors.New("AssetPilot 回應未完整讀取或超過 4 MiB，請縮小查詢範圍")
	}
	if contentType != "application/json" || !jsontext.Value(raw).IsValid() || a.containsToken(raw) {
		return nil, errors.New("AssetPilot 回應內容無法安全顯示")
	}
	return raw, nil
}

// 即使錯誤設定的站點在成功回應中反射驗證標頭，也不可把權杖交給模型。
func (a *api) containsToken(raw []byte) bool {
	dec := jsontext.NewDecoder(bytes.NewReader(raw))
	for {
		token, err := dec.ReadToken()
		if err != nil {
			return !errors.Is(err, io.EOF)
		}
		if token.Kind() == '"' && strings.Contains(token.String(), a.token) {
			return true
		}
	}
}
