// Package obs 處理執行紀錄與錯誤監控，送出前先遮蔽機敏內容。
package obs

import (
	"net/http"
	"regexp"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

const redacted = "[已遮蔽]"

// rules 依序套用。寧可多遮一些文字，也不讓機敏內容留在紀錄裡。
var rules = []struct {
	pattern *regexp.Regexp
	replace string
}{
	// 資料庫等連線字串整段遮蔽。密碼可能含未編碼的空白、引號或 @，所以一路遮到同一行最後一個 @。
	{regexp.MustCompile("(?i)\\b(?:postgres|postgresql|mysql|mariadb|mongodb|mongodb\\+srv|redis|rediss|amqps?|smtps?|sqlserver)://(?:[^\\n]*@)?[^\\s\"'`<>]*"), redacted},
	// 密碼含 # 或 / 時，url.Parse 會把密碼的一部分當成連接埠寫進錯誤訊息。
	{regexp.MustCompile(`(invalid (?:port|URL escape|userinfo)) "(?:[^"\\]|\\.)*"`), `$1 "` + redacted + `"`},
	{regexp.MustCompile("(?i)\\b([a-z][a-z0-9+.-]*://)[^\\s\"'`<>]*@"), "$1" + redacted + "@"},
	// 標頭的值可能有空白和分號，遮到行尾。
	{regexp.MustCompile(`(?i)\b((?:set-)?cookie|(?:proxy-)?authorization|x-api-key|x-auth-token)(\\?["']?\s*[:=])[^\n]*`), "$1$2 " + redacted},
	{regexp.MustCompile(`(?i)\b(bearer|basic)\s+[A-Za-z0-9._~+/=-]+`), "$1 " + redacted},
	// JWT 與本站簽發的權杖（ap_api_、ap_mcp_、ap_notice_ 等）。
	{regexp.MustCompile(`\beyJ[\w-]+\.[\w-]+(?:\.[\w-]*)?`), redacted},
	{regexp.MustCompile(`\bap_[a-z]+_[\w-]{16,}`), redacted},
	{regexp.MustCompile(`(?i)([\w.-]*(?:` + secretWords + `)[\w-]*\\?["']?\s*[:=：]\s*)(?:\\?"[^"\n]*"?|'[^'\n]*'?|[^\s"'&,;})\]\\]+)`), "$1" + redacted},
	{regexp.MustCompile(`(?i)([?&](?:code|state|ticket|invite|key|sig|signature)=)[^\s&#"']+`), "$1" + redacted},
	// 網址放在另一個網址的參數裡時，= 會編碼成 %3D。
	{regexp.MustCompile(`(?i)([\w.-]*(?:` + secretWords + `|code|state|ticket|invite)[\w-]*%3D)[^\s&"'<>]+`), "$1" + redacted},
}

const secretWords = `passw(?:or)?d|passwd|passphrase|secret|token|jwt|credential|dsn|api[_-]?key|private[_-]?key|encryption[_-]?key|master[_-]?key|root[_-]?kek|database[_-]?url|direct[_-]?url|connection[_-]?string`

var secretName = regexp.MustCompile(`(?i)cookie|authorization|` + secretWords)

// RequestPath 讓紀錄和 Sentry 使用相同的路徑。URL.Path 已解碼，可能再次出現 ? 或 #。
func RequestPath(r *http.Request) string {
	return Scrub(textx.Slice(StripURL(r.URL.Path), 200))
}

// Scrub 遮蔽文字裡的 Cookie、Authorization、連線字串、密碼與權杖。
func Scrub(s string) string {
	if !strings.ContainsAny(s, ":=： _.%\t\n\r\f") {
		return s
	}
	for _, rule := range rules {
		s = rule.pattern.ReplaceAllString(s, rule.replace)
	}
	return s
}
