package push

import (
	"encoding/base64"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

type coded struct {
	Error string `json:"error"`
	Code  string `json:"code"`
	Field string `json:"field,omitzero"`
}

// invalid 對應 PushSubscriptionError。
func invalid(message string) error {
	return httpapi.RejectBody(http.StatusBadRequest, coded{Error: message, Code: "InvalidPushSubscription"})
}

// subscription 是驗證過的訂閱內容。
type subscription struct{ endpoint, p256dh, auth string }

var base64URL = regexp.MustCompile(`^[A-Za-z0-9_-]+={0,2}$`)

// parseSubscription 對應 normalizePushSubscription，body 是請求內容。
// 訂閱可以放在 subscription 欄位，也可以直接是整份內容。
func parseSubscription(body jsin.Body) (subscription, error) {
	raw := map[string]any(body)
	switch v := body["subscription"].(type) {
	case nil:
	case map[string]any:
		raw = v
	case []any:
		raw = nil // 陣列也是物件，只是沒有任何欄位
	default:
		return subscription{}, invalid("缺少訂閱內容")
	}
	endpoint, _ := raw["endpoint"].(string)
	endpoint = textx.Trim(endpoint)
	if _, err := parseEndpoint(endpoint); err != nil {
		return subscription{}, err
	}
	keys, _ := raw["keys"].(map[string]any)
	key := func(name string) string {
		v := keys[name]
		if v == nil {
			v = raw[name]
		}
		s, _ := v.(string)
		return textx.Trim(s)
	}
	s := subscription{endpoint, key("p256dh"), key("auth")}
	if !base64URL.MatchString(s.p256dh) || len(s.p256dh) < 80 || len(s.p256dh) > 128 {
		return s, invalid("p256dh 公鑰格式不正確")
	}
	if !base64URL.MatchString(s.auth) || len(s.auth) < 20 || len(s.auth) > 32 {
		return s, invalid("auth 密鑰格式不正確")
	}
	return s, nil
}

// pushServices 是瀏覽器推播服務的網域。只送到這裡列出的服務，
// 使用者才不能讓伺服器代為連到任意網址。
var pushServices = map[string]bool{
	"fcm.googleapis.com":                true,
	"android.googleapis.com":            true,
	"updates.push.services.mozilla.com": true,
	"push.services.mozilla.com":         true,
	"web.push.apple.com":                true,
}

func supported(host string) bool {
	host = strings.TrimSuffix(host, ".")
	return pushServices[host] || strings.HasSuffix(host, ".push.apple.com") || strings.HasSuffix(host, ".notify.windows.com")
}

// target 是拆開後的推播端點，path 包含查詢字串。
type target struct{ host, path string }

func (t target) origin() string { return "https://" + t.host }

var (
	urlScheme     = regexp.MustCompile(`^([A-Za-z][A-Za-z0-9+.-]*):`)
	forbiddenHost = regexp.MustCompile(`[\x00-\x20#/<>?@\\^|%:\[\]\x7f]`)
)

// parseEndpoint 對應 validatePushEndpoint。照瀏覽器 new URL() 的規則拆解，
// 檢查順序和文字與 Node 相同。含中文等非 ASCII 字元的網域一律不支援。
func parseEndpoint(value string) (target, error) {
	malformed := invalid("推播端點格式不正確")
	if value == "" || textx.Len(value) > 2048 || strings.ContainsRune(value, 0) {
		return target{}, malformed
	}
	value = strings.NewReplacer("\t", "", "\n", "", "\r", "").Replace(value)
	m := urlScheme.FindStringSubmatch(value)
	if m == nil {
		return target{}, malformed
	}
	scheme, rest := strings.ToLower(m[1]), value[len(m[0]):]
	switch scheme {
	case "https", "http", "ws", "wss", "ftp":
	default:
		return target{}, invalid("推播端點必須為 HTTPS")
	}
	rest, _, _ = strings.Cut(rest, "#")
	path, query, hasQuery := strings.Cut(rest, "?")
	path = strings.TrimLeft(strings.ReplaceAll(path, `\`, "/"), "/") // 反斜線等同斜線，開頭有幾條都可以
	authority, path, _ := strings.Cut(path, "/")
	user, host := "", authority
	if i := strings.LastIndex(authority, "@"); i >= 0 {
		user, host = authority[:i], authority[i+1:]
	}
	port := ""
	if i := strings.LastIndex(host, ":"); i >= 0 && !strings.HasSuffix(host, "]") {
		host, port = host[:i], host[i+1:]
	}
	host, err := url.PathUnescape(host)
	number, portErr := strconv.ParseUint(port, 10, 16)
	ipv6 := strings.HasPrefix(host, "[") && strings.HasSuffix(host, "]")
	switch {
	case err != nil || host == "" || (!ipv6 && forbiddenHost.MatchString(host)) || (port != "" && portErr != nil):
		return target{}, malformed
	case scheme != "https":
		return target{}, invalid("推播端點必須為 HTTPS")
	case user != "" && user != ":":
		return target{}, invalid("推播端點不得包含帳密")
	case port != "" && number != 443:
		return target{}, invalid("推播端點必須使用 HTTPS 標準連接埠")
	}
	if strings.ContainsFunc(host, func(r rune) bool { return r > 127 }) {
		return target{}, invalid("不支援此推播服務端點")
	}
	if host = strings.ToLower(host); !supported(host) {
		return target{}, invalid("不支援此推播服務端點")
	}
	path = "/" + path
	if hasQuery {
		path += "?" + query
	}
	return target{host, path}, nil
}

// decodeKey 對應 Buffer.from(value, "base64url")，結尾多出的一個字元會被忽略。
func decodeKey(value string) []byte {
	value = strings.TrimRight(value, "=")
	if len(value)%4 == 1 {
		value = value[:len(value)-1]
	}
	b, err := base64.RawURLEncoding.DecodeString(value)
	if err != nil {
		return nil
	}
	return b
}
