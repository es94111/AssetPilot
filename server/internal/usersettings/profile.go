package usersettings

import (
	"encoding/json/v2"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// profile 是 GET /api/users/me 與 PATCH /api/users/me/timezone 的回應。
// 只有前者帶 default_currency。
type profile struct {
	ID              string  `json:"id"`
	Email           string  `json:"email"`
	DisplayName     string  `json:"display_name"`
	Timezone        *string `json:"timezone"`
	HasPassword     bool    `json:"has_password"` // 密碼登入已停用，固定是 false
	GoogleID        string  `json:"google_id"`
	AvatarURL       string  `json:"avatar_url"`
	ThemeMode       string  `json:"theme_mode"`
	DefaultCurrency string  `json:"default_currency,omitzero"`
	IsAdmin         bool    `json:"is_admin"`
	IsActive        bool    `json:"is_active"`
	CreatedAt       string  `json:"created_at"`
	UpdatedAt       *string `json:"updated_at"`
}

func orDefault(v *string, fallback string) string {
	if v == nil || *v == "" {
		return fallback
	}
	return *v
}

func loadProfile(r *http.Request, db dbq.DBTX, userID string) (profile, error) {
	u, err := dbq.New(db).UsersettingsProfile(r.Context(), userID)
	if errors.Is(err, pgx.ErrNoRows) {
		return profile{}, userNotFound()
	}
	if err != nil {
		return profile{}, err
	}
	created, err := usertime.ParseISO(orDefault(u.CreatedAt, usertime.ISOMillis(0)))
	if err != nil {
		return profile{}, err
	}
	return profile{
		ID: u.ID, Email: u.Email, DisplayName: u.DisplayName, Timezone: u.Timezone,
		GoogleID: orDefault(u.GoogleID, ""), AvatarURL: orDefault(u.AvatarUrl, ""),
		ThemeMode: auth.NormalizeThemeMode(orDefault(u.ThemeMode, "")),
		IsAdmin:   u.IsAdmin != nil && *u.IsAdmin != 0, IsActive: u.IsActive == nil || *u.IsActive != 0,
		CreatedAt: created,
	}, nil
}

type codeError struct {
	Error string `json:"error"`
	Code  string `json:"code"`
	Field string `json:"field,omitzero"`
}

func userNotFound() error {
	return httpapi.RejectBody(http.StatusNotFound, codeError{Error: "User not found", Code: "NotFound"})
}

func (h handlers) me(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	p, err := loadProfile(r, h.d.Store.Pool, id.OwnerID)
	if err != nil {
		return nil, err
	}
	c, err := LoadCurrency(r.Context(), h.d.Store.Pool, id.OwnerID, h.d.NowMS())
	if err != nil {
		return nil, err
	}
	p.DefaultCurrency = c.Default
	p.Timezone = new(orDefault(p.Timezone, usertime.Taipei))
	return httpapi.JSON(http.StatusOK, p)
}

type timezoneChange struct {
	From   string `json:"from"`
	To     string `json:"to"`
	Source string `json:"source"`
}

func (h handlers) timezone(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	zone, _ := body["timezone"].(string)
	if !usertime.ValidZone(zone) {
		return nil, httpapi.RejectBody(http.StatusBadRequest, codeError{"時區格式無效", "ValidationError", "timezone"})
	}
	source := "manual"
	if body["source"] == "auto-detect" {
		source = "auto-detect"
	}
	ctx, now := r.Context(), usertime.ISO(h.d.Now())
	var p profile
	err := h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		old, err := q.UsersettingsLockTimezone(ctx, id.OwnerID)
		if errors.Is(err, pgx.ErrNoRows) {
			return userNotFound()
		}
		if err != nil {
			return err
		}
		if from := orDefault(old, usertime.Taipei); from != zone {
			metadata, err := json.Marshal(timezoneChange{from, zone, source})
			if err != nil {
				return err
			}
			if err := q.UsersettingsSetTimezone(ctx, dbq.UsersettingsSetTimezoneParams{Timezone: &zone, ID: id.OwnerID}); err != nil {
				return err
			}
			// 不用 audit.Writer：這裡的 from、to、source 不在它的允許清單，Node 也是直接寫入。
			if err := q.AuditInsertOperation(ctx, dbq.AuditInsertOperationParams{
				ID: ids.New(), UserID: id.OwnerID, Role: "user", Action: "user.timezone.update",
				IpAddress: h.d.ClientIP(r), UserAgent: httpapi.Header(r.Header, "User-Agent"),
				At: now, Result: "success", Metadata: string(metadata),
			}); err != nil {
				return err
			}
		}
		p, err = loadProfile(r, tx, id.OwnerID)
		return err
	})
	if err != nil {
		return nil, err
	}
	p.UpdatedAt = &now
	return httpapi.JSON(http.StatusOK, p)
}
