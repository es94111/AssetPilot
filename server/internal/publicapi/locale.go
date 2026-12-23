package publicapi

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"
	"time"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

const defaultLocale = "zh-TW"

// 曾經支援的語系代碼仍可送出，實際一律顯示繁體中文。對應 lib/i18n/config.ts。
var acceptedLocales = map[string]bool{
	defaultLocale: true, "zh-CN": true, "en": true, "es": true, "ar": true,
	"fr": true, "hi": true, "pt-BR": true, "ru": true, "ko": true,
}

func (h handlers) locale(r *http.Request) (*httpapi.Response, error) {
	return LocalePreference(r, h.d.Now, nil)
}

// LocalePreference 對應 lib/i18n/localePreference.ts 的 updateLocalePreference。
// 輸入通過檢查後才呼叫 save 儲存偏好，不需要儲存時傳 nil。
func LocalePreference(r *http.Request, now func() time.Time, save func(locale string) error) (*httpapi.Response, error) {
	raw, err := io.ReadAll(r.Body)
	var body any
	// request.json() 會略過開頭的 BOM。同名欄位取最後一個，所以用第 1 版 encoding/json。
	if err != nil || json.Unmarshal(bytes.TrimPrefix(raw, []byte("\uFEFF")), &body) != nil {
		return nil, httpapi.Reject(http.StatusBadRequest, "無效的請求內容")
	}
	fields, _ := body.(map[string]any)
	if value, _ := fields["locale"].(string); !acceptedLocales[value] {
		return nil, httpapi.Reject(http.StatusBadRequest, "不支援的語言")
	}
	if save != nil {
		if err := save(defaultLocale); err != nil {
			return nil, err
		}
	}
	resp, err := httpapi.JSON(http.StatusOK, struct {
		OK     bool   `json:"ok"`
		Locale string `json:"locale"`
	}{true, defaultLocale})
	if err != nil {
		return nil, err
	}
	const year = 365 * 24 * time.Hour
	// nosemgrep: go.lang.security.audit.net.cookie-missing-httponly.cookie-missing-httponly, go.lang.security.audit.net.cookie-missing-secure.cookie-missing-secure -- 只是語系代碼，屬性與 Node 相同
	resp.Cookies = []*http.Cookie{{
		Name: "locale", Value: defaultLocale, Path: "/",
		MaxAge: int(year / time.Second), Expires: now().Add(year), SameSite: http.SameSiteLaxMode,
	}}
	return resp, nil
}
