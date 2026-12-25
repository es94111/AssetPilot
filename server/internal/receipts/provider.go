package receipts

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"mime/multipart"
	"net/http"
	"net/textproto"
	"net/url"
	"regexp"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	defaultMaxBytes = 10 << 20
	limitMaxBytes   = 20 << 20
	defaultTimeout  = 15 * time.Second
	maxReply        = 4 << 20 // 供應商回覆的上限，Node 沒有限制
	ocrSpace        = "https://api.ocr.space/parse/image"
)

// provider 是環境變數設定的辨識服務。name 是 http、ocrspace，其他一律當成 none。
type provider struct {
	name, configured        string // configured 是設定裡寫的名稱，拒絕圖片時直接回報
	endpoint, key, language string
	timeout                 time.Duration
	maxBytes                int
}

// load 對應 getReceiptOcrConfig 與 resolveReceiptOcrProvider。
func load(env config.Env) provider {
	p := provider{
		configured: strings.ToLower(textx.Trim(env.Get("RECEIPT_OCR_PROVIDER"))), endpoint: textx.Trim(env.Get("RECEIPT_OCR_ENDPOINT")),
		key: env.Get("RECEIPT_OCR_API_KEY"), language: textx.Trim(env.Get("RECEIPT_OCR_LANGUAGE")),
		timeout: defaultTimeout, maxBytes: defaultMaxBytes,
	}
	if n := jsin.Number(env.Get("RECEIPT_OCR_MAX_BYTES")); n >= 1 && !math.IsInf(n, 0) {
		p.maxBytes = int(min(n, limitMaxBytes))
	}
	if ms := jsin.Number(env.Get("RECEIPT_OCR_TIMEOUT_MS")); ms > 0 && !math.IsInf(ms, 0) {
		p.timeout = time.Duration(min(ms, math.MaxInt32) * float64(time.Millisecond)) // Node 的計時器上限也是 32 位元
	}
	switch p.configured {
	case "http":
		p.name = "http"
	case "ocrspace":
		p.name, p.key = "ocrspace", textx.Trim(p.key)
		if p.endpoint == "" {
			p.endpoint = ocrSpace
		}
		if p.language == "" {
			p.language = "cht"
		}
	default:
		p.name = "none"
	}
	return p
}

// ready 對應 isConfigured。有 API Key 時端點一定要是 HTTPS，金鑰才不會以明文送出。
func (p provider) ready() bool {
	u, err := url.Parse(p.endpoint)
	if p.name == "none" || err != nil || u.Host == "" {
		return false
	}
	secure := p.name == "ocrspace" || p.key != ""
	scheme := strings.ToLower(u.Scheme)
	return scheme == "https" && (p.name == "http" || p.key != "") || scheme == "http" && !secure
}

// recognize 送出一張圖片。錯誤訊息會顯示給使用者，不可以帶有金鑰或端點。
func (p provider) recognize(ctx context.Context, client *http.Client, image []byte, mimeType string) (raw, error) {
	ctx, cancel := context.WithTimeout(ctx, p.timeout) // 包含讀完回應的時間
	defer cancel()
	body, header, err := p.payload(image, mimeType)
	if err != nil {
		return raw{}, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, p.endpoint, bytes.NewReader(body))
	if err != nil {
		return raw{}, errFetch
	}
	req.Header = header
	// 轉址可能將收據和供應商金鑰重送到未設定的位址。保留共用連線與逾時設定。
	direct := *client
	direct.CheckRedirect = func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }
	res, err := direct.Do(req)
	if err != nil {
		return raw{}, unreachable(ctx)
	}
	defer func() { _ = res.Body.Close() }()
	if res.StatusCode < 200 || res.StatusCode > 299 {
		return raw{}, fmt.Errorf("OCR 供應商回應 %d", res.StatusCode)
	}
	reply, err := io.ReadAll(io.LimitReader(res.Body, maxReply+1))
	if err != nil {
		return raw{}, unreachable(ctx)
	}
	if len(reply) > maxReply {
		return raw{}, errors.New("OCR 供應商回應過大")
	}
	reply = bytes.TrimPrefix(reply, []byte("\ufeff"))
	if p.name == "ocrspace" {
		return p.fromOCRSpace(reply)
	}
	if strings.Contains(strings.Join(res.Header.Values("Content-Type"), ", "), "application/json") {
		return fromJSON(reply)
	}
	return raw{text: plainText(string(reply))}, nil
}

// Node 的 fetch 連線失敗與逾時時的訊息。
var errFetch = errors.New("fetch failed")

func unreachable(ctx context.Context) error {
	if ctx.Err() != nil {
		return errors.New("This operation was aborted") //nolint:staticcheck // 文字和 Node 相同
	}
	return errFetch
}

func (p provider) payload(image []byte, mimeType string) ([]byte, http.Header, error) {
	if p.name == "http" {
		h := http.Header{"Content-Type": {"application/octet-stream"}, "X-Image-Mime-Type": {mimeType}}
		if p.key != "" {
			h.Set("Authorization", "Bearer "+p.key)
		}
		return image, h, nil
	}
	var b bytes.Buffer
	form := multipart.NewWriter(&b)
	part, err := form.CreatePart(textproto.MIMEHeader{
		"Content-Disposition": {`form-data; name="file"; filename="receipt"`}, "Content-Type": {mimeType},
	})
	if err == nil {
		_, err = part.Write(image)
	}
	for _, field := range [][2]string{{"language", p.language}, {"OCREngine", "2"}, {"scale", "true"}, {"detectOrientation", "true"}} {
		err = errors.Join(err, form.WriteField(field[0], field[1]))
	}
	err = errors.Join(err, form.Close()) // 關閉時才會寫入結尾，所以要先關再取內容
	return b.Bytes(), http.Header{"Content-Type": {form.FormDataContentType()}, "Apikey": {p.key}}, err
}

// object 解析 JSON。不是物件也不是陣列時和 Node 一樣當成沒有內容。
func object(reply []byte) (map[string]any, error) {
	var v any
	if err := json.Unmarshal(reply, &v); err != nil {
		return nil, errors.New("回應不是有效的 JSON")
	}
	m, _ := v.(map[string]any)
	return m, nil
}

func (p provider) fromOCRSpace(reply []byte) (raw, error) {
	payload, err := object(reply)
	if err != nil {
		return raw{}, err
	}
	if jsin.Truthy(payload["IsErroredOnProcessing"]) {
		message := ""
		if list, ok := payload["ErrorMessage"].([]any); ok {
			parts := make([]string, len(list))
			for i, v := range list {
				if v != nil {
					parts[i] = jsin.Text(v)
				}
			}
			message = strings.Join(parts, " ")
		} else if jsin.Truthy(payload["ErrorMessage"]) {
			message = jsin.Text(payload["ErrorMessage"])
		}
		// 先檢查再截短，避免把供應商複述的金鑰或端點露出一部分。
		if message == "" || p.key != "" && strings.Contains(message, p.key) || p.endpoint != "" && strings.Contains(message, p.endpoint) {
			message = "OCR.space 處理失敗"
		}
		return raw{}, errors.New(textx.Slice(message, 120))
	}
	results, _ := payload["ParsedResults"].([]any)
	var texts []string
	for _, r := range results {
		fields, _ := r.(map[string]any)
		if text, _ := fields["ParsedText"].(string); text != "" {
			texts = append(texts, text)
		}
	}
	return raw{text: strings.Join(texts, "\n")}, nil
}

// fromJSON 只取用已知的欄位，供應商回應的其他內容不會帶進後面的流程。
func fromJSON(reply []byte) (raw, error) {
	payload, err := object(reply)
	if err != nil {
		return raw{}, err
	}
	out := raw{fields: map[string]any{}}
	for name, alias := range map[string]string{"amount": "total", "date": "", "merchant": "store", "currency": ""} {
		v, sent := payload[name]
		if v == nil && alias != "" {
			v, sent = payload[alias]
		}
		if sent {
			out.fields[name] = v
		}
	}
	if text, ok := payload["text"].(string); ok {
		out.text = text
		return out, nil
	}
	var parts []string
	for _, name := range []string{"amount", "date", "merchant"} {
		if v := out.fields[name]; v != nil && v != "" {
			parts = append(parts, jsin.Text(v))
		}
	}
	out.text = strings.Join(parts, "\n")
	return out, nil
}

// plainText 對應 safeJsonText：沒有標明是 JSON，但內容其實是 { "text": … } 時取出文字。
func plainText(reply string) string {
	if trimmed := textx.Trim(reply); strings.HasPrefix(trimmed, "{") {
		if m, err := object([]byte(trimmed)); err == nil {
			if text, ok := m["text"].(string); ok {
				return text
			}
		}
	}
	return reply
}

type uploadError struct {
	status  int
	message string
}

var strictBase64 = regexp.MustCompile(`^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$`)

// decodeUpload 對應 decodeReceiptOcrUpload。longest 是 Base64 文字的上限，most 是圖片位元組的上限。
func decodeUpload(data, mimeType any, longest, most int) ([]byte, string, *uploadError) {
	fail := func(status int, message string) ([]byte, string, *uploadError) {
		return nil, "", &uploadError{status, message}
	}
	kind, _ := mimeType.(string)
	kind = strings.ToLower(textx.Trim(kind))
	text, _ := data.(string)
	switch {
	case kind == "":
		return fail(http.StatusBadRequest, "直接上傳影像時必須提供 mimeType")
	case text == "":
		return fail(http.StatusBadRequest, "請提供收據影像")
	case textx.Len(text) > longest:
		return fail(http.StatusRequestEntityTooLarge, "影像超過 OCR 上限")
	case !strictBase64.MatchString(text):
		return fail(http.StatusBadRequest, "影像內容格式無效")
	}
	image, err := base64.StdEncoding.DecodeString(text)
	switch {
	case err != nil:
		return fail(http.StatusBadRequest, "影像內容格式無效")
	case len(image) > most:
		return fail(http.StatusRequestEntityTooLarge, "影像超過 OCR 上限")
	}
	return image, kind, nil
}
