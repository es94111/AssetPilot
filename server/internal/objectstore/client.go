package objectstore

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"crypto/tls"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"regexp"
	"strings"
	"sync"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	requestTimeout  = 20 * time.Second
	maxResponse     = 1 << 30 // 照片與備份的安全上限，和 Node 相同
	maxErrorDetails = 1 << 20
)

// Uploaded 對應 S3ObjectResult 與 MegaS4UploadResult。
type Uploaded struct {
	Bucket   string `json:"bucket"`
	Key      string `json:"key"`
	Endpoint string `json:"endpoint"`
	Region   string `json:"region"`
	ETag     string `json:"etag"`
	ByteSize int64  `json:"byteSize"`
}

// Object 是讀回來的物件。
type Object struct {
	Body        []byte
	ContentType string
}

// ReadError 對應 S3ObjectReadError：儲存服務回覆讀取失敗，Status 是它的 HTTP 狀態碼。
// 連不上、逾時或端點不安全不是這個型別。
type ReadError struct {
	Status  int
	Message string
}

func (e *ReadError) Error() string { return e.Message }

// transferError 是連線層的失敗。Error 是 Node 的文字，不帶出位址；原因用 errors.Unwrap 取得。
type transferError struct {
	message string
	cause   error
}

func (e *transferError) Error() string { return e.message }
func (e *transferError) Unwrap() error { return e.cause }

// Simulator 是測試與雙站比對的替身，它自己回應請求，不會真的建立連線。
// 正式程式的 Transport 一定是 *http.Transport；其他沒有這個標記的型別會被拒絕，
// 免得日後包了一層 Transport 就默默失去位址檢查。
type Simulator interface {
	http.RoundTripper
	SimulatesNetwork()
}

// Client 送出簽章後的請求。每次操作從查網域到讀完回應最多 20 秒，和 Node 相同。
type Client struct {
	d       *core.Deps
	timeout time.Duration
	lookup  func(ctx context.Context, host string) ([]netip.Addr, error)
	dial    func(ctx context.Context, network, address string) (net.Conn, error)
	http    func() (*http.Client, error)
}

// From 回傳整個程式共用的 Client。
func From(d *core.Deps) *Client { return core.Shared(d, newClient) }

func newClient(d *core.Deps) *Client {
	c := &Client{
		d: d, timeout: requestTimeout, dial: new(net.Dialer).DialContext,
		lookup: func(ctx context.Context, host string) ([]netip.Addr, error) {
			return net.DefaultResolver.LookupNetIP(ctx, "ip", host)
		},
	}
	c.http = sync.OnceValues(c.build)
	return c
}

func (c *Client) simulated() bool {
	_, ok := c.d.HTTP.Transport.(Simulator)
	return ok
}

// build 沿用共用用戶端的憑證設定，但換掉建立連線的方式。
func (c *Client) build() (*http.Client, error) {
	// 不跟隨轉址，否則轉到的網址就沒有經過檢查。
	client := &http.Client{CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	if c.simulated() {
		client.Transport = c.d.HTTP.Transport
		return client, nil
	}
	base := c.d.HTTP.Transport
	if base == nil {
		base = http.DefaultTransport
	}
	shared, ok := base.(*http.Transport)
	if !ok {
		return nil, fmt.Errorf("無法檢查連線位址，不支援的 Transport：%T", base)
	}
	t := shared.Clone()
	// 經由 Proxy 或其他撥號函式就檢查不到真正的位址。
	t.Proxy, t.DialTLSContext = nil, nil
	t.DialContext = c.dialSafe
	// Node 的 fetch 只用 HTTP/1.1，錯誤說明的文字才會相同。
	t.ForceAttemptHTTP2, t.Protocols = false, nil
	t.TLSNextProto = map[string]func(string, *tls.Conn) http.RoundTripper{}
	if t.TLSClientConfig == nil {
		t.TLSClientConfig = &tls.Config{MinVersion: tls.VersionTLS12}
	}
	t.TLSClientConfig.NextProtos = []string{"http/1.1"} // 複製來的設定帶著 h2，對方會改用這裡不支援的 HTTP/2
	client.Transport = t
	return client, nil
}

type result struct {
	status     int
	statusText string
	header     http.Header
	body       []byte
}

func (r result) ok() bool { return r.status >= 200 && r.status < 300 }

// send 對應 safeS3Fetch 與 readBoundedResponse。
func (c *Client) send(ctx context.Context, cfg Config, method, key string, body []byte, contentType string) (result, error) {
	var none result
	host, port, err := parseEndpoint(cfg.Endpoint)
	if err != nil {
		return none, err
	}
	if _, _, err := literal(host); err != nil {
		return none, err
	}
	client, err := c.http()
	if err != nil {
		return none, err
	}
	if strings.Contains(host, ":") {
		host = "[" + host + "]"
	}
	if port != "" {
		host += ":" + port
	}
	call, cancel := context.WithTimeout(ctx, c.timeout)
	defer cancel()
	path := "/" + encodeSegment(cfg.Bucket) + "/" + encodePath(key)
	req, err := http.NewRequestWithContext(call, method, "https://"+host+path, bytes.NewReader(body))
	if err != nil {
		return none, err
	}
	sign(req, cfg, path, body, contentType, c.d.Now())
	// 這三種請求重送的結果都一樣。閒置的連線剛好被對方關閉時，讓標準庫換一條連線重送。
	req.Header["Idempotency-Key"] = nil
	res, err := client.Do(req)
	if err != nil {
		return none, c.transferError(ctx, err)
	}
	defer func() { _ = res.Body.Close() }()
	if res.StatusCode >= 300 && res.StatusCode < 400 {
		return none, fmt.Errorf("S3 請求被拒絕：不允許的重新導向（HTTP %d）", res.StatusCode)
	}
	out := result{status: res.StatusCode, header: res.Header}
	_, out.statusText, _ = strings.Cut(res.Status, " ")
	limit := int64(maxErrorDetails)
	if out.ok() {
		limit = maxResponse
		if res.ContentLength > limit {
			return none, errors.New("S3 回應內容過大，已拒絕")
		}
	}
	out.body, err = io.ReadAll(io.LimitReader(res.Body, limit+1))
	switch {
	case !out.ok():
		return out, nil // 讀不完整的錯誤說明仍然可以用
	case err != nil:
		return none, c.transferError(ctx, err)
	case int64(len(out.body)) > limit:
		return none, errors.New("S3 回應內容過大，已拒絕")
	}
	return out, nil
}

func (c *Client) transferError(ctx context.Context, err error) error {
	if e, ok := isEndpointError(err); ok {
		return e
	}
	if ctx.Err() != nil { // 呼叫端取消，不是儲存服務的問題
		return ctx.Err()
	}
	if errors.Is(err, context.DeadlineExceeded) {
		return &transferError{"The operation was aborted due to timeout", err}
	}
	return &transferError{"fetch failed", err}
}

// Put 對應 putS3Object。
func (c *Client) Put(ctx context.Context, cfg Config, key string, body []byte, contentType string) (Uploaded, error) {
	res, err := c.send(ctx, cfg, http.MethodPut, key, body, contentType)
	if err != nil {
		return Uploaded{}, err
	}
	if !res.ok() {
		return Uploaded{}, errors.New(res.describe("S3 上傳"))
	}
	return Uploaded{
		Bucket: cfg.Bucket, Key: key, Endpoint: cfg.Endpoint, Region: cfg.Region,
		ETag: res.header.Get("ETag"), ByteSize: int64(len(body)),
	}, nil
}

// Get 對應 getS3Object。儲存服務回覆錯誤時是 *ReadError。
func (c *Client) Get(ctx context.Context, cfg Config, key string) (Object, error) {
	res, err := c.send(ctx, cfg, http.MethodGet, key, nil, "")
	if err != nil {
		return Object{}, err
	}
	if !res.ok() {
		return Object{}, &ReadError{Status: res.status, Message: res.describe("S3 讀取")}
	}
	return Object{Body: res.body, ContentType: res.header.Get("Content-Type")}, nil
}

// Delete 對應 deleteS3Object，物件本來就不存在時視為成功。
func (c *Client) Delete(ctx context.Context, cfg Config, key string) error {
	res, err := c.send(ctx, cfg, http.MethodDelete, key, nil, "")
	if err != nil {
		return err
	}
	if !res.ok() && res.status != http.StatusNotFound {
		return errors.New(res.describe("S3 刪除"))
	}
	return nil
}

var unsafeName = regexp.MustCompile(`[^A-Za-z0-9._-]`)

// SafeName 對應 replace(/[^A-Za-z0-9._-]/g, "-")。emoji 在 JavaScript 是兩個字，所以換成兩個橫線。
func SafeName(name string) string {
	return unsafeName.ReplaceAllStringFunc(name, func(s string) string { return strings.Repeat("-", textx.Len(s)) })
}

// UploadMegaBackup 對應 uploadMegaS4Backup。
func (c *Client) UploadMegaBackup(ctx context.Context, body []byte, filename string) (Uploaded, error) {
	cfg, err := configFrom(c.d.Env, "MEGA_S4", MegaStatus(c.d.Env), "MEGA S4 ")
	if err != nil {
		return Uploaded{}, err
	}
	return c.Put(ctx, cfg, JoinKey(cfg.Prefix, SafeName(filename)), body, "application/octet-stream")
}

// encodeSegment 只保留 RFC 3986 的一般字元，其餘都編碼，SigV4 規定要這樣算。
func encodeSegment(s string) string { return strings.ReplaceAll(url.QueryEscape(s), "+", "%20") }

func encodePath(key string) string {
	segments := strings.Split(key, "/")
	for i, s := range segments {
		segments[i] = encodeSegment(s)
	}
	return strings.Join(segments, "/")
}

func mac(key []byte, text string) []byte {
	h := hmac.New(sha256.New, key)
	h.Write([]byte(text))
	return h.Sum(nil)
}

func hashHex(b []byte) string {
	sum := sha256.Sum256(b)
	return hex.EncodeToString(sum[:])
}

// sign 對應 signedHeadersFor，加上 AWS SigV4 簽章的標頭。
func sign(req *http.Request, cfg Config, path string, body []byte, contentType string, now time.Time) {
	stamp := now.UTC().Format("20060102T150405Z")
	date, hash := stamp[:8], hashHex(body)
	names := "host;x-amz-content-sha256;x-amz-date"
	headers := "host:" + req.URL.Host + "\nx-amz-content-sha256:" + hash + "\nx-amz-date:" + stamp + "\n"
	if contentType != "" {
		names, headers = "content-type;"+names, "content-type:"+contentType+"\n"+headers
		req.Header.Set("Content-Type", contentType)
	}
	scope := date + "/" + cfg.Region + "/s3/aws4_request"
	request := strings.Join([]string{req.Method, path, "", headers, names, hash}, "\n")
	key := []byte("AWS4" + cfg.SecretAccessKey)
	for _, part := range []string{date, cfg.Region, "s3", "aws4_request"} {
		key = mac(key, part)
	}
	signature := hex.EncodeToString(mac(key, strings.Join([]string{"AWS4-HMAC-SHA256", stamp, scope, hashHex([]byte(request))}, "\n")))
	req.Header.Set("X-Amz-Content-Sha256", hash)
	req.Header.Set("X-Amz-Date", stamp)
	req.Header.Set("Authorization", "AWS4-HMAC-SHA256 Credential="+cfg.AccessKeyID+"/"+scope+", SignedHeaders="+names+", Signature="+signature)
}

var (
	errorTags = map[string]*regexp.Regexp{
		"Code":      regexp.MustCompile(`(?s)<[cC][oO][dD][eE]>(.*?)</[cC][oO][dD][eE]>`),
		"Message":   regexp.MustCompile(`(?s)<[mM][eE][sS][sS][aA][gG][eE]>(.*?)</[mM][eE][sS][sS][aA][gG][eE]>`),
		"RequestId": regexp.MustCompile(`(?s)<[rR][eE][qQ][uU][eE][sS][tT][iI][dD]>(.*?)</[rR][eE][qQ][uU][eE][sS][tT][iI][dD]>`),
	}
	xmlEntities = []string{"&lt;", "<", "&gt;", ">", "&quot;", `"`, "&apos;", "'", "&amp;", "&"}
)

func tag(xml, name string) string {
	m := errorTags[name].FindStringSubmatch(xml)
	if m == nil {
		return ""
	}
	text := textx.Trim(m[1])
	for i := 0; i < len(xmlEntities); i += 2 { // &amp; 最後才換，和 Node 的順序相同
		text = strings.ReplaceAll(text, xmlEntities[i], xmlEntities[i+1])
	}
	return text
}

// describe 對應 formatS3Error。
func (r result) describe(action string) string {
	details := strings.TrimPrefix(strings.ToValidUTF8(string(r.body), "\uFFFD"), "\uFEFF")
	code, message, requestID := tag(details, "Code"), tag(details, "Message"), tag(details, "RequestId")
	if requestID != "" {
		requestID = "（RequestId: " + requestID + "）"
	}
	failed := fmt.Sprintf("%s失敗（HTTP %d）：", action, r.status)
	switch {
	case code == "InvalidAccessKeyId":
		if message != "" {
			message = "服務回覆：" + message
		}
		return failed + "Access Key ID 無效或格式不正確，請確認環境變數中的 Access Key ID 是從 S3 相容物件儲存服務建立的 Access Key ID，不是帳號、bucket 名稱或 Secret Access Key。" + message + requestID
	case code != "" && message != "":
		return failed + code + " - " + message + requestID
	case code != "" || message != "":
		return failed + code + message + requestID
	case details != "":
		return failed + textx.Slice(details, 300)
	}
	return failed + r.statusText
}
