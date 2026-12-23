package notices

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"errors"
	"net/http"
	"regexp"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

type settings struct {
	endpoint, model string
	enabled         bool
	// revision 在網址或模型改變時換新，使用者要重新同意才會繼續送出通知。
	revision string
	version  int64
	key      string // 加密過的 API Key
}

// load 對應 readNotificationSettings。
func (s *service) load(ctx context.Context) (settings, error) {
	row, err := dbq.New(s.d.Store.Pool).NoticesSettings(ctx)
	if errors.Is(err, pgx.ErrNoRows) {
		return settings{endpoint: defaultEndpoint, model: defaultModel}, nil
	}
	return settings{row.Endpoint, row.Model, row.Enabled == 1, row.Revision, row.Version, row.KeyEncrypted}, err
}

var hexKey = regexp.MustCompile(`^[a-fA-F\d]{64}$`)

// storageKey 對應同名的 Node 函式，沒有設定或格式錯誤時是空字串。
func (s *service) storageKey() string {
	if key := textx.Trim(s.d.Env.Get("NOTIFICATION_AI_SETTINGS_KEY")); hexKey.MatchString(key) {
		return strings.ToLower(key)
	}
	return ""
}

// provider 對應 getConfiguredNotificationProvider，不能使用時 ok 是 false。
func (s *service) provider(c settings) (p provider, ok bool) {
	secret := s.storageKey()
	if secret == "" || c.key == "" {
		return provider{}, false
	}
	key, err := keyring.DecryptSecret(c.key, secret)
	return provider{c.endpoint, c.model, key}, err == nil
}

// adminView 對應 adminNotificationSettings，只說明有沒有 API Key，不回傳內容。
type adminView struct {
	Endpoint    string `json:"endpoint"`
	Model       string `json:"model"`
	Enabled     bool   `json:"enabled"`
	Version     int64  `json:"version"`
	HasAPIKey   bool   `json:"hasApiKey"`
	CanStoreKey bool   `json:"canStoreKey"`
}

func (s *service) view(c settings) adminView {
	return adminView{c.endpoint, c.model, c.enabled, c.version, c.key != "", s.storageKey() != ""}
}

const maxAPIKey = 1024

var (
	modelSpace = regexp.MustCompile(`[\x00-\x1f]|` + ws)
	apiKeyText = regexp.MustCompile(`^[\x21-\x7e]+$`)
)

func invalid(message string) error { return httpapi.Reject(http.StatusBadRequest, message) }

func outdated() error {
	return httpapi.Reject(http.StatusConflict, "設定已被更新，請重新載入後再儲存。")
}

// save 對應 saveNotificationSettings。
func (s *service) save(ctx context.Context, body any) (settings, error) {
	fields, ok := body.(map[string]any)
	if !ok {
		return settings{}, invalid("設定格式無效。")
	}
	before, err := s.load(ctx)
	if err != nil {
		return settings{}, err
	}
	if version, ok := fields["version"].(float64); !ok || version != float64(before.version) {
		return settings{}, outdated()
	}
	rawModel, modelOK := fields["model"].(string)
	model := textx.Trim(rawModel)
	enabled, enabledOK := fields["enabled"].(bool)
	rawKey, keySent := fields["apiKey"]
	apiKey, isText := rawKey.(string)
	if !modelOK || model == "" || textx.Len(model) > 200 || modelSpace.MatchString(model) || !enabledOK ||
		rawKey != nil && (!isText || len(apiKey) > maxAPIKey || !apiKeyText.MatchString(apiKey)) {
		return settings{}, invalid("請提供有效的模型名稱、啟用狀態及 API Key。")
	}
	endpoint, ok := normalizeEndpoint(fields["endpoint"])
	if !ok {
		return settings{}, invalid("請輸入公開的 HTTPS API 網址，網址中請勿包含帳密、查詢參數或片段。")
	}

	next := settings{endpoint: endpoint, model: model, enabled: enabled, revision: before.revision, version: before.version + 1, key: before.key}
	switch secret := s.storageKey(); {
	case isText && secret == "":
		return settings{}, httpapi.Reject(http.StatusServiceUnavailable, "請先在伺服器設定 NOTIFICATION_AI_SETTINGS_KEY。")
	case isText:
		if next.key, err = keyring.EncryptSecret(apiKey, secret); err != nil {
			return settings{}, err
		}
	case keySent: // null 代表移除
		next.key = ""
	case endpoint != before.endpoint && before.key != "":
		// 否則改個網址就能把原本的 Key 送到別的地方。
		return settings{}, invalid("更換 API 網址時，請重新輸入 API Key。")
	}
	if endpoint != before.endpoint || model != before.model || before.revision == "" {
		next.revision = ids.UUID()
	}
	if _, usable := s.provider(next); enabled && !usable {
		return settings{}, invalid("啟用前請設定可使用的 API Key。")
	}
	var on int64
	if enabled {
		on = 1
	}
	n, err := dbq.New(s.d.Store.Pool).NoticesSaveSettings(ctx, dbq.NoticesSaveSettingsParams{
		Endpoint: endpoint, Model: model, KeyEncrypted: next.key, Enabled: on, Revision: next.revision,
		Version: next.version, Previous: before.version,
	})
	if err == nil && n == 0 {
		err = outdated()
	}
	return next, err
}

// issue 對應 issueCaptureToken，發給這次登入專用的擷取憑證。不是從 App 登入時回傳空字串。
func (s *service) issue(r *http.Request, id auth.Identity, revision string) (string, error) {
	device := httpapi.AppDeviceID(r.Header)
	if device == "" {
		return "", nil
	}
	secret := make([]byte, 32)
	_, _ = rand.Read(secret) // crypto/rand 不會失敗
	token := "ap_notice_" + base64.RawURLEncoding.EncodeToString(secret)
	n, err := dbq.New(s.d.Store.Pool).NoticesGrant(r.Context(), dbq.NoticesGrantParams{
		TokenHash: auth.HashToken(token), TokenVersion: id.TokenVersion, Revision: revision,
		SessionID: id.SessionID, UserID: id.ActorID, DeviceID: device,
	})
	if err != nil || n != 1 {
		return "", err
	}
	return token, nil
}

// revoke 對應 revokeCaptureToken。
func (s *service) revoke(ctx context.Context, sessionID string) error {
	return dbq.New(s.d.Store.Pool).NoticesRevoke(ctx, sessionID)
}

type grant struct{ userID, revision, timezone string }

var captureHeader = regexp.MustCompile(`^Bearer (ap_notice_[\w-]{43})$`)

// authorize 對應 authorizeNotificationCapture，憑證無效、登入已撤銷或帳號停用時 ok 是 false。
func (s *service) authorize(ctx context.Context, header string) (g grant, ok bool, err error) {
	m := captureHeader.FindStringSubmatch(header)
	if m == nil {
		return grant{}, false, nil
	}
	row, err := dbq.New(s.d.Store.Pool).NoticesCapture(ctx, auth.HashToken(m[1]))
	if errors.Is(err, pgx.ErrNoRows) {
		return grant{}, false, nil
	}
	if err != nil {
		return grant{}, false, err
	}
	var version int64
	if row.TokenVersion != nil {
		version = *row.TokenVersion
	}
	if row.IsActive == nil || *row.IsActive != 1 || !s.d.Auth.SessionFresh(row.ExpiresAt, row.LastSeenAt) || row.GrantVersion != version {
		return grant{}, false, nil
	}
	g = grant{row.UserID, row.Revision, "Asia/Taipei"}
	if row.Timezone != nil && *row.Timezone != "" {
		g.timezone = *row.Timezone
	}
	return g, true, nil
}
