package httpapi

import (
	"net/http"
	"regexp"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

// ClientIPFunc 依 TRUST_PROXY 決定怎麼判斷來源 IP。整個程式共用同一個結果，
// 限流、管理員允許清單和稽核才會記到同一個來源。
func ClientIPFunc(env config.Env) func(*http.Request) string {
	trust := false
	switch strings.ToLower(jsin.Trim(env.Get("TRUST_PROXY"))) {
	case "1", "true", "yes", "on":
		trust = true
	}
	return func(r *http.Request) string { return ClientIP(r, trust) }
}

var notDeviceID = regexp.MustCompile(`[^a-zA-Z0-9_-]`)

// AppDeviceID 對應 getAppDeviceIdFromHeaders。瀏覽器沒有這個標頭，回傳空字串。
func AppDeviceID(h http.Header) string {
	id := notDeviceID.ReplaceAllString(jsin.Trim(Header(h, "X-AssetPilot-Device-Id")), "")
	return id[:min(len(id), 64)]
}

// UserAgent 對應 getUserAgentFromHeaders：App 會附上裝置識別碼，最長 400 字。
func UserAgent(h http.Header) string {
	ua := jsin.Trim(Header(h, "User-Agent"))
	if id := AppDeviceID(h); id != "" {
		ua += " AssetPilotDeviceId/" + id
	}
	return textx.Slice(ua, 400)
}
