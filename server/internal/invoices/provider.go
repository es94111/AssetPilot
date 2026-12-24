package invoices

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"sync/atomic"
	"time"

	"github.com/modelcontextprotocol/go-sdk/mcp"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

const (
	providerEndpoint = "https://mdata-mcp.invos.com.tw/invoice/mcp"
	toolTimeout      = 15 * time.Second
	syncTimeout      = 90 * time.Second
	// protocolVersion 和 Node 使用的 MCP 套件相同。
	protocolVersion = "2025-11-25"
)

// providerClient 替每個請求加上金鑰，並記下被拒絕的狀態碼。
// 金鑰只能送到固定的網址，SDK 給出其他網址時一律拒絕。
type providerClient struct {
	next   http.RoundTripper
	token  string
	status atomic.Int64
}

func (c *providerClient) RoundTrip(r *http.Request) (*http.Response, error) {
	if r.URL.String() != providerEndpoint {
		return nil, errors.New("unexpected Invos endpoint")
	}
	r = r.Clone(r.Context())
	r.Header.Set("Authorization", "Bearer "+c.token)
	res, err := c.next.RoundTrip(r)
	if err == nil && r.Method == http.MethodPost && res.StatusCode >= http.StatusBadRequest {
		c.status.Store(int64(res.StatusCode))
	}
	return res, err
}

// withProvider 對應 withInvos。整段最多 90 秒，必須在資料庫交易外呼叫。
func (s *Service) withProvider(ctx context.Context, token string, work func(context.Context, *mcp.ClientSession) error) error {
	ctx, cancel := context.WithTimeout(ctx, syncTimeout)
	defer cancel()
	client := &providerClient{next: s.d.HTTP.Transport, token: token}
	if client.next == nil {
		client.next = http.DefaultTransport
	}
	transport := &mcp.StreamableClientTransport{
		Endpoint: providerEndpoint, MaxRetries: -1, DisableStandaloneSSE: true,
		HTTPClient: &http.Client{Transport: client, CheckRedirect: func(*http.Request, []*http.Request) error {
			return errors.New("發票存摺不應轉址")
		}},
	}
	err := func() error {
		// 沒有指定時 SDK 會宣告支援 roots，Node 沒有宣告任何能力。
		options := &mcp.ClientOptions{Capabilities: &mcp.ClientCapabilities{}}
		session, err := mcp.NewClient(&mcp.Implementation{Name: "AssetPilot", Version: "1.0.0"}, options).
			Connect(ctx, transport, &mcp.ClientSessionOptions{ProtocolVersion: protocolVersion})
		if err != nil {
			return err
		}
		defer func() { _ = session.Close() }()
		return work(ctx, session)
	}()
	var reject *httpapi.RejectError
	if err == nil || errors.As(err, &reject) {
		return err
	}
	// 只記原因的類別，不記錯誤內容，避免把金鑰或發票資料寫進紀錄。
	switch client.status.Load() {
	case http.StatusUnauthorized, http.StatusForbidden:
		return Error(http.StatusUnprocessableEntity, "InvoiceProviderAuthorization", "發票存摺金鑰無效或已到期，請重新設定")
	case http.StatusTooManyRequests:
		return Error(http.StatusServiceUnavailable, "InvoiceProviderRateLimit", "發票存摺目前限制查詢頻率，請稍後再試")
	}
	return Error(http.StatusBadGateway, "InvoiceProviderUnavailable", "目前無法連線到發票存摺，請稍後再試")
}

// callTool 對應 callInvos。結果可能放在 structuredContent，也可能是文字區塊裡的 JSON。
func callTool(ctx context.Context, session *mcp.ClientSession, name string, args map[string]any) (any, error) {
	ctx, cancel := context.WithTimeout(ctx, toolTimeout)
	defer cancel()
	result, err := session.CallTool(ctx, &mcp.CallToolParams{Name: name, Arguments: args})
	if err != nil {
		return nil, err
	}
	if result.IsError {
		return nil, formatError()
	}
	if result.StructuredContent != nil {
		// SDK 把數字解成 json.Number。重新解碼成 float64，才和文字區塊、標準答案走同一條路。
		var value any
		b, err := json.Marshal(result.StructuredContent)
		if err != nil || json.Unmarshal(b, &value) != nil {
			return nil, formatError()
		}
		return value, nil
	}
	for _, block := range result.Content {
		// 第一塊可能是說明文字，解析不了就看下一塊。
		if text, ok := block.(*mcp.TextContent); ok {
			var value any
			if json.Unmarshal([]byte(text.Text), &value) == nil {
				return value, nil
			}
		}
	}
	return nil, formatError()
}

func currentPeriod(ctx context.Context, session *mcp.ClientSession) (string, error) {
	value, err := callTool(ctx, session, "get_current_invoice_period", map[string]any{})
	if err != nil {
		return "", err
	}
	root := object(value)
	if inner := root["data"]; inner != nil {
		root = object(inner)
	}
	period, _ := root["period"].(string)
	if !validPeriod(period) {
		return "", formatError()
	}
	return period, nil
}

// verifyToken 對應 verifyInvosToken。
func (s *Service) verifyToken(ctx context.Context, token string) error {
	return s.withProvider(ctx, token, func(ctx context.Context, session *mcp.ClientSession) error {
		_, err := currentPeriod(ctx, session)
		return err
	})
}

// fetchInvoices 對應 fetchInvosInvoices，回傳實際使用的期別。
// 每頁的總數必須一致，而且全部頁面都取得才算成功，不會只匯入一部分。
func (s *Service) fetchInvoices(ctx context.Context, token, requested string) (period string, invoices []providerInvoice, err error) {
	err = s.withProvider(ctx, token, func(ctx context.Context, session *mcp.ClientSession) error {
		active, err := currentPeriod(ctx, session)
		if err != nil {
			return err
		}
		if period = requested; period == "" {
			period = active
		}
		var expected providerPage
		seen, raw := map[string]bool{}, 0
		for page := 1; page == 1 || page <= expected.pages; page++ {
			value, err := callTool(ctx, session, "list_invoices", map[string]any{"period": period, "page": page})
			if err != nil {
				return err
			}
			got, err := normalizePage(value, page)
			if err != nil {
				return err
			}
			if page == 1 {
				expected = got
			}
			raw += got.raw
			if got.totalCount != expected.totalCount || got.pages != expected.pages || raw > expected.totalCount {
				return formatError()
			}
			for _, invoice := range got.invoices {
				key := invoice.InvoiceNumber + "/" + invoice.IssueDate
				if seen[key] {
					return formatError()
				}
				seen[key] = true
				invoices = append(invoices, invoice)
			}
		}
		if raw != expected.totalCount {
			return formatError()
		}
		return nil
	})
	return period, invoices, err
}
