package auth

import (
	"strings"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// IsActive 對應 isActiveUserFlag：只有 1 算啟用，NULL 和其他值都視為停用。
func IsActive(flag *int64) bool { return flag != nil && *flag == 1 }

// AdminRole 對應 displayAdminRole，不是管理員時是空字串。
func AdminRole(isAdmin bool, role string) string {
	switch {
	case !isAdmin:
		return ""
	case strings.ToLower(jsin.Trim(role)) == "readonly":
		return "readonly"
	}
	return "super"
}

// IsSuperAdmin 對應 resolveIsSuperAdmin。和 AdminRole 不同，這裡沿用 Node，不去除前後空白。
func IsSuperAdmin(isAdmin bool, role string) bool {
	return isAdmin && strings.ToLower(role) != "readonly"
}

// NormalizeThemeMode 對應 normalizeThemeMode。
func NormalizeThemeMode(mode string) string {
	switch v := strings.ToLower(jsin.Trim(mode)); v {
	case "light", "dark":
		return v
	}
	return "system"
}

// PublicUser 是登入後回給使用者的帳號資料。
type PublicUser struct {
	ID           string  `json:"id"`
	Email        string  `json:"email"`
	DisplayName  string  `json:"displayName"`
	IsAdmin      bool    `json:"isAdmin"`
	AdminRole    string  `json:"adminRole"`
	IsSuperAdmin bool    `json:"isSuperAdmin"`
	ThemeMode    *string `json:"themeMode"`
	HasPassword  bool    `json:"hasPassword"` // 密碼登入已停用，固定是 false
	GoogleLinked bool    `json:"googleLinked"`
	AppleLinked  bool    `json:"appleLinked"`
	AvatarURL    string  `json:"avatarUrl"`
}

// FormatUser 對應 formatUser。
func FormatUser(u dbq.User) PublicUser {
	isAdmin := truthy(u.IsAdmin)
	return PublicUser{
		ID: u.ID, Email: u.Email, DisplayName: u.DisplayName,
		IsAdmin: isAdmin, AdminRole: AdminRole(isAdmin, text(u.AdminRole)), IsSuperAdmin: IsSuperAdmin(isAdmin, text(u.AdminRole)),
		ThemeMode:    u.ThemeMode,
		GoogleLinked: text(u.GoogleID) != "", AppleLinked: text(u.AppleID) != "",
		AvatarURL: text(u.AvatarUrl),
	}
}

// 下面四個對應 String(v || "")、v || 預設值、Number(v) || 0 和 !!v。

func text(v *string) string {
	if v == nil {
		return ""
	}
	return *v
}

func textOr(v *string, fallback string) string {
	if s := text(v); s != "" {
		return s
	}
	return fallback
}

func number(v *int64) int64 {
	if v == nil {
		return 0
	}
	return *v
}

func truthy(v *int64) bool { return number(v) != 0 }
