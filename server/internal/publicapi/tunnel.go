package publicapi

import (
	"bytes"
	"context"
	"encoding/json"
	"encoding/json/jsontext"
	"io"
	"math"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
)

const (
	tunnelMaxBytes = 20 << 20
	tunnelTimeout  = 30 * time.Second
)

// forwardedHints 刻意不含任何 IP 標頭、Cookie、Authorization 與 Referer。
var forwardedHints = []string{
	"User-Agent", "Sec-Ch-Ua", "Sec-Ch-Ua-Model", "Sec-Ch-Ua-Platform", "Sec-Ch-Ua-Platform-Version", "Origin",
}

// tunnel 對應 app/monitoring/route.ts：把瀏覽器的 Sentry 事件轉給部署者自己的專案。
// 事件的 DSN 必須與 SENTRY_DSN 完全相同，否則會變成任何人都能用的轉送站。
func (h handlers) tunnel(r *http.Request) (*httpapi.Response, error) {
	dsn := sentryDSN(h.d.Env)
	if dsn == "" || r.ContentLength > tunnelMaxBytes {
		_, _ = io.CopyN(io.Discard, r.Body, 2*tunnelMaxBytes) // 讀完再拒絕，瀏覽器才收得到狀態碼
	}
	switch {
	case dsn == "":
		return plain(http.StatusNotFound, "Not found"), nil
	case r.ContentLength <= 0:
		return plain(http.StatusLengthRequired, "Length required"), nil
	case r.ContentLength > tunnelMaxBytes:
		return plain(http.StatusRequestEntityTooLarge, "Payload too large"), nil
	}
	body, err := io.ReadAll(r.Body)
	if err != nil {
		return nil, err
	}
	if envelopeDSN(body) != dsn {
		return plain(http.StatusForbidden, "DSN not allowed"), nil
	}
	target := ingestURL(dsn)
	if target == "" {
		return plain(http.StatusInternalServerError, "Tunnel not configured"), nil
	}
	ctx, cancel := context.WithTimeout(r.Context(), tunnelTimeout)
	defer cancel()
	resp, err := h.forward(ctx, target, r.Header, body)
	if err != nil {
		return plain(http.StatusBadGateway, "Failed to forward envelope"), nil
	}
	return resp, nil
}

func (h handlers) forward(ctx context.Context, target string, from http.Header, body []byte) (*httpapi.Response, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, target, bytes.NewReader(body))
	if err != nil {
		return nil, err
	}
	req.Header = forwardHeaders(from)
	res, err := h.d.HTTP.Do(req)
	if err != nil {
		return nil, err
	}
	defer func() { _ = res.Body.Close() }()
	b, err := io.ReadAll(io.LimitReader(res.Body, tunnelMaxBytes))
	if err != nil {
		return nil, err
	}
	out := httpapi.Empty(res.StatusCode)
	out.Body = b
	out.Header["Content-Type"] = nil // 對方沒有指定時，不讓標準庫自動猜測
	for _, name := range []string{"Content-Type", "Retry-After", "X-Sentry-Rate-Limits"} {
		if v := res.Header.Get(name); v != "" {
			out.Header.Set(name, v)
		}
	}
	return out, nil
}

func forwardHeaders(from http.Header) http.Header {
	h := http.Header{"Content-Type": {"application/x-sentry-envelope"}, "User-Agent": {""}}
	for _, name := range forwardedHints {
		if v := from.Get(name); v != "" {
			h.Set(name, v)
		}
	}
	return h
}

func plain(status int, text string) *httpapi.Response {
	return httpapi.Bytes(status, "text/plain;charset=UTF-8", []byte(text))
}

// envelopeDSN 對應 parseSentryEnvelopeDsn：第一行是 JSON，格式不符時回傳空字串。
func envelopeDSN(body []byte) string {
	line, _, _ := bytes.Cut(body, []byte("\n"))
	if len(line) == 0 || len(line) > 65536 {
		return ""
	}
	var header any
	if json.Unmarshal(bytes.TrimPrefix(line, []byte("\uFEFF")), &header) != nil {
		return ""
	}
	fields, _ := header.(map[string]any)
	dsn, _ := fields["dsn"].(string)
	return dsn
}

var projectID = regexp.MustCompile(`^[0-9]+$`)

// ingestURL 對應 buildSentryIngestUrl。DSN 最後一段是專案編號，前面的路徑要保留。
func ingestURL(dsn string) string {
	u, err := url.Parse(dsn)
	if err != nil || u.Host == "" || u.User == nil || u.User.Username() == "" {
		return ""
	}
	segments := strings.FieldsFunc(u.EscapedPath(), func(r rune) bool { return r == '/' })
	if len(segments) == 0 || !projectID.MatchString(segments[len(segments)-1]) {
		return ""
	}
	path := "/api/" + segments[len(segments)-1] + "/envelope/"
	if prefix := segments[:len(segments)-1]; len(prefix) > 0 {
		path = "/" + strings.Join(prefix, "/") + path
	}
	return u.Scheme + "://" + u.Host + path + "?sentry_key=" + url.QueryEscape(u.User.String()) +
		"&sentry_version=7&sentry_client=assetpilot-tunnel"
}

// sentryDSN 對應 getSentryDsn：拿掉舊格式 DSN 的密碼，不送到瀏覽器。沒設定時回傳空字串。
func sentryDSN(env config.Env) string {
	raw := jsin.Trim(env.Get("SENTRY_DSN"))
	u, err := url.Parse(raw)
	if raw == "" || err != nil || u.Scheme == "" || u.Host == "" {
		return raw
	}
	if u.User != nil {
		if name := u.User.Username(); name != "" {
			u.User = url.User(name)
		} else {
			u.User = nil
		}
	}
	u.Host = strings.ToLower(u.Host)
	switch u.Scheme {
	case "https":
		u.Host = strings.TrimSuffix(u.Host, ":443")
	case "http":
		u.Host = strings.TrimSuffix(u.Host, ":80")
	}
	if u.Path == "" {
		u.Path = "/"
	}
	return u.String()
}

// sampleRate 對應 parseSentryTracesSampleRate，限制在 0 到 1，看不懂時用 0.1。
func sampleRate(env config.Env) jsontext.Value {
	raw := env.Get("SENTRY_TRACES_SAMPLE_RATE")
	n := jsin.Number(raw)
	if jsin.Trim(raw) == "" || math.IsNaN(n) || math.IsInf(n, 0) {
		n = 0.1
	}
	return store.JSNumber(min(1, max(0, n)))
}
