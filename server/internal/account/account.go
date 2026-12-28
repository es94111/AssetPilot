// Package account 是帳號設定、登入裝置、登出與目前使用者的端點。
//
// 新舊網址的回應格式和長度上限不同，例如 /api/account/theme 與
// /api/account/settings/theme，兩邊都有用戶端在用，不可合併。
package account

import (
	"net/http"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/publicapi"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usersettings"
)

const maxBody = 10 << 20 // 與入口的上限相同

type handlers struct{ d *core.Deps }

// Register 登記 account 群組裡的帳號設定與登入裝置。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("account", "PUT /api/account/display-name", d.Access.User(h.displayName))
	rt.API("account", "PUT /api/account/settings/display-name", d.Access.User(h.settingsDisplayName))
	rt.API("account", "PUT /api/account/theme", d.Access.User(h.theme))
	rt.API("account", "PUT /api/account/settings/theme", d.Access.User(h.settingsTheme))
	rt.API("account", "POST /api/account/settings/language", d.Access.User(h.language))
	// 密碼登入已停用，Node 不檢查登入是否有效就回 410。
	rt.API("account", "PUT /api/account/password", publicapi.PasswordDisabled)
	rt.API("account", "PUT /api/account/settings/password", publicapi.PasswordDisabled)
	rt.API("account", "GET /api/account/sessions", d.Access.User(h.sessions))
	rt.API("account", "DELETE /api/account/sessions/{id}", d.Access.User(h.revokeSession))
}

// RegisterLogin 登記 login 群組裡的目前使用者與登出。
func RegisterLogin(rt *httpapi.Router, d *core.Deps) {
	h := handlers{d}
	rt.API("login", "GET /api/auth/me", d.Access.User(h.me))
	rt.API("login", "POST /api/auth/logout", h.logout)
}

// saveDisplayName 檢查並儲存顯示名稱，tooLong 是超過 limit 時的錯誤文字。
func (h handlers) saveDisplayName(r *http.Request, id auth.Identity, limit int, tooLong string) (string, error) {
	name := jsin.Trim(jsin.String(jsin.Read(r.Body, maxBody)["displayName"]))
	if name == "" {
		return "", httpapi.Reject(http.StatusBadRequest, "顯示名稱不可空白")
	}
	if textx.Len(name) > limit {
		return "", httpapi.Reject(http.StatusBadRequest, tooLong)
	}
	return name, dbq.New(h.d.Store.Pool).AccountSetDisplayName(r.Context(), dbq.AccountSetDisplayNameParams{DisplayName: name, ID: id.ActorID})
}

func (h handlers) displayName(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	name, err := h.saveDisplayName(r, id, 50, "顯示名稱最多 50 字")
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		Success     bool   `json:"success"`
		DisplayName string `json:"displayName"`
	}{true, name})
}

func (h handlers) settingsDisplayName(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	if _, err := h.saveDisplayName(r, id, 64, "顯示名稱最多 64 字"); err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, map[string]bool{"ok": true})
}

func (h handlers) saveTheme(r *http.Request, id auth.Identity, mode string) error {
	return dbq.New(h.d.Store.Pool).AccountSetTheme(r.Context(), dbq.AccountSetThemeParams{ThemeMode: mode, ID: id.ActorID})
}

// theme 把不認得的值當成 system。
func (h handlers) theme(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	mode := auth.NormalizeThemeMode(jsin.String(jsin.Read(r.Body, maxBody)["themeMode"]))
	if err := h.saveTheme(r, id, mode); err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		Success   bool   `json:"success"`
		ThemeMode string `json:"themeMode"`
	}{true, mode})
}

// settingsTheme 拒絕不認得的值，沒有送時才當成 system。
func (h handlers) settingsTheme(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	input := strings.ToLower(jsin.Trim(jsin.String(jsin.Read(r.Body, maxBody)["themeMode"])))
	mode := auth.NormalizeThemeMode(input)
	if input != "" && input != mode {
		return nil, httpapi.RejectBody(http.StatusBadRequest, struct {
			Error string `json:"error"`
			Code  string `json:"code"`
			Field string `json:"field"`
		}{"themeMode 必須為 light / dark / system 之一", "ValidationError", "themeMode"})
	}
	if err := h.saveTheme(r, id, mode); err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		OK        bool   `json:"ok"`
		ThemeMode string `json:"themeMode"`
	}{true, mode})
}

func (h handlers) language(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	return publicapi.LocalePreference(r, h.d.Now, func(locale string) error {
		return dbq.New(h.d.Store.Pool).AccountSetLanguage(r.Context(), dbq.AccountSetLanguageParams{
			Language: locale, Now: h.d.NowMS(), UserID: id.ActorID,
		})
	})
}

func (h handlers) me(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	u, err := dbq.New(h.d.Store.Pool).AccountMe(r.Context(), id.ActorID)
	if err != nil {
		return nil, notFound(err)
	}
	currency, err := usersettings.LoadCurrency(r.Context(), h.d.Store.Pool, id.ActorID, h.d.NowMS())
	if err != nil {
		return nil, err
	}
	var appleID *string
	apple := config.AppleLogin(h.d.Env)
	if apple.NativeEnabled() || apple.WebEnabled() {
		appleID, err = dbq.New(h.d.Store.Pool).AppleSubject(r.Context(), id.ActorID)
		if err != nil {
			return nil, notFound(err)
		}
	}
	type user struct {
		auth.PublicUser
		DefaultCurrency string `json:"defaultCurrency"`
	}
	return httpapi.JSON(http.StatusOK, struct {
		User user `json:"user"`
	}{user{
		auth.FormatUser(dbq.User{
			ID: u.ID, Email: u.Email, DisplayName: u.DisplayName, GoogleID: u.GoogleID, AppleID: appleID, AvatarUrl: u.AvatarUrl,
			ThemeMode: u.ThemeMode, IsAdmin: u.IsAdmin, AdminRole: u.AdminRole,
		}),
		currency.Default,
	}})
}
