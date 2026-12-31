package adminsystem

import (
	"encoding/json"
	"errors"
	"io"
	"math"
	"net/http"
	"slices"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// settingsUpdate 對應 SystemSettingsUpdate，nil 代表沒有提供。清單已經用換行接成一個字串。
type settingsUpdate struct {
	publicRegistration         *bool
	allowedRegistrationEmails  *string
	adminIPAllowlist           *string
	routeAuditMode             *string
	transactionPhotoStorage    *string
	transactionPhotoMaxBytes   *int64
	stockAutoUpdateEnabled     *bool
	stockAutoUpdateIntervalMin *int64

	provided []string // 依檢查順序
	tooLarge bool     // 有數字超過資料庫的上限
}

// parseSettings 對應 parseSystemSettingsUpdate：依固定順序檢查，回傳第一個錯誤。
// 省略的欄位不可以被重置。
func parseSettings(input any) (settingsUpdate, error) {
	var u settingsUpdate
	body, ok := input.(map[string]any)
	if !ok {
		return u, badRequest("請求內容必須為 JSON 物件")
	}
	var problem string
	// field 在欄位存在而且前面都沒有錯時，才執行 read。
	field := func(name, message string, read func(v any) bool) {
		v, ok := body[name]
		if !ok || problem != "" {
			return
		}
		if !read(v) {
			problem = name + " " + message
			return
		}
		u.provided = append(u.provided, name)
	}
	boolean := func(to **bool) func(any) bool {
		return func(v any) bool {
			b, ok := v.(bool)
			*to = &b
			return ok
		}
	}
	list := func(to **string) func(any) bool {
		return func(v any) bool {
			text, ok := joinList(v)
			*to = &text
			return ok
		}
	}
	oneOf := func(to **string, trim bool, allowed ...string) func(any) bool {
		return func(v any) bool {
			text, ok := v.(string)
			if trim {
				text = jsin.Trim(text)
			}
			*to = &text
			return ok && slices.Contains(allowed, text)
		}
	}
	whole := func(to **int64, low, high float64) func(any) bool {
		return func(v any) bool {
			f, ok := v.(float64)
			var n int64
			if ok && f >= 1<<63 {
				u.tooLarge = true
			} else {
				n = int64(f)
			}
			*to = &n
			return ok && f == math.Trunc(f) && f >= low && f <= high
		}
	}
	field("publicRegistration", "必須為布林值", boolean(&u.publicRegistration))
	field("allowedRegistrationEmails", "必須為字串陣列", list(&u.allowedRegistrationEmails))
	field("adminIpAllowlist", "必須為字串陣列", list(&u.adminIPAllowlist))
	field("routeAuditMode", "必須為 security、extended 或 minimal", oneOf(&u.routeAuditMode, false, "security", "extended", "minimal"))
	field("transactionPhotoStorage", "必須為 local、s3 或空字串", oneOf(&u.transactionPhotoStorage, true, "", "local", "s3"))
	field("transactionPhotoMaxBytes", "必須為非負整數（0 表示使用預設 10 MiB）", whole(&u.transactionPhotoMaxBytes, 0, math.MaxFloat64))
	field("stockAutoUpdateEnabled", "必須為布林值", boolean(&u.stockAutoUpdateEnabled))
	field("stockAutoUpdateIntervalMin", "必須為 1 ~ 1440 的整數（分鐘）", whole(&u.stockAutoUpdateIntervalMin, 1, 1440))
	if problem == "" && len(u.provided) == 0 {
		problem = "必須提供至少一個要更新的設定欄位"
	}
	if problem != "" {
		return u, badRequest(problem)
	}
	return u, nil
}

// joinList 接受字串，或全部是字串的陣列。
func joinList(v any) (string, bool) {
	if text, ok := v.(string); ok {
		return text, true
	}
	items, ok := v.([]any)
	texts := make([]string, len(items))
	for i, item := range items {
		text, isText := item.(string)
		if !isText {
			return "", false
		}
		texts[i] = text
	}
	return strings.Join(texts, "\n"), ok
}

type settingsBody struct {
	PublicRegistration         bool     `json:"publicRegistration"`
	AllowedRegistrationEmails  []string `json:"allowedRegistrationEmails"`
	AdminIPAllowlist           []string `json:"adminIpAllowlist"`
	RouteAuditMode             string   `json:"routeAuditMode"`
	TransactionPhotoStorage    *string  `json:"transactionPhotoStorage"`
	TransactionPhotoMaxBytes   *int64   `json:"transactionPhotoMaxBytes"`
	StockAutoUpdateEnabled     bool     `json:"stockAutoUpdateEnabled"`
	StockAutoUpdateIntervalMin int64    `json:"stockAutoUpdateIntervalMin"`
	InvitedRegistration        string   `json:"invitedRegistration"` // 由環境變數決定，這裡只能看
}

func (h handlers) view(s auth.SystemSettings) settingsBody {
	out := settingsBody{
		InvitedRegistration: h.d.Auth.InvitedRegistration(),
		PublicRegistration:  s.PublicRegistration, AllowedRegistrationEmails: s.AllowedRegistrationEmails, AdminIPAllowlist: s.AdminIPAllowlist,
		RouteAuditMode: s.RouteAuditMode, StockAutoUpdateEnabled: s.StockAutoUpdateEnabled, StockAutoUpdateIntervalMin: s.StockAutoUpdateIntervalMin,
	}
	if s.TransactionPhotoStorage != "" {
		out.TransactionPhotoStorage = &s.TransactionPhotoStorage
	}
	if s.TransactionPhotoMaxBytes != 0 {
		out.TransactionPhotoMaxBytes = &s.TransactionPhotoMaxBytes
	}
	return out
}

func (h handlers) getSettings(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	s, err := h.d.Auth.SystemSettings(r.Context(), h.d.Store.Pool)
	if err != nil {
		return nil, err
	}
	return httpapi.JSON(http.StatusOK, struct {
		settingsBody               `json:",inline"`
		StockAutoUpdateLastRun     int64  `json:"stockAutoUpdateLastRun"`
		StockAutoUpdateLastSummary string `json:"stockAutoUpdateLastSummary"`
	}{h.view(s), s.StockAutoUpdateLastRun, s.StockAutoUpdateLastSummary})
}

func (h handlers) putSettings(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	var input any
	b, err := io.ReadAll(io.LimitReader(r.Body, maxBody))
	if err != nil || json.Unmarshal(b, &input) != nil {
		input = nil
	}
	u, err := parseSettings(input)
	if err != nil {
		return nil, err
	}
	if u.tooLarge { // Node 沒有檢查上限，資料庫拒絕後回 500
		return nil, errors.New("transactionPhotoMaxBytes 超過資料庫上限")
	}
	var before, after auth.SystemSettings
	// 上鎖才能得到正確的「修改前」，稽核只記真的改變的欄位。
	err = h.d.Store.InTx(r.Context(), func(tx pgx.Tx) error {
		if err := store.LockOwner(r.Context(), tx, "system-settings", "1"); err != nil {
			return err
		}
		if before, err = h.d.Auth.SystemSettings(r.Context(), tx); err != nil {
			return err
		}
		if err := dbq.New(tx).AdminSystemUpdateSettings(r.Context(), u.params(h.d.NowMS(), id.OwnerID)); err != nil {
			return err
		}
		after, err = h.d.Auth.SystemSettings(r.Context(), tx)
		return err
	})
	if err != nil {
		return nil, err
	}
	was, now := h.view(before).fields(), h.view(after).fields()
	changed := slices.DeleteFunc(slices.Clone(u.provided), func(name string) bool { return was[name] == now[name] })
	if len(changed) > 0 {
		h.d.Audit.SensitiveAction(r, id, "admin.system_settings.update", "success", struct {
			ChangedFields string `json:"changed_fields"`
		}{strings.Join(changed, ", ")})
	}
	return httpapi.JSON(http.StatusOK, struct {
		Success      bool `json:"success"`
		settingsBody `json:",inline"`
	}{true, h.view(after)})
}

func (u settingsUpdate) params(now int64, by string) dbq.AdminSystemUpdateSettingsParams {
	return dbq.AdminSystemUpdateSettingsParams{
		PublicRegistration: flag(u.publicRegistration), AllowedRegistrationEmails: normalized(u.allowedRegistrationEmails, auth.ParseRegistrationEmails),
		AdminIpAllowlist: normalized(u.adminIPAllowlist, auth.ParseIPAllowlist), RouteAuditMode: u.routeAuditMode,
		TransactionPhotoStorage: u.transactionPhotoStorage, TransactionPhotoMaxBytes: u.transactionPhotoMaxBytes,
		StockAutoUpdateEnabled: flag(u.stockAutoUpdateEnabled), StockAutoUpdateIntervalMin: u.stockAutoUpdateIntervalMin,
		NowMs: now, UpdatedBy: by,
	}
}

func flag(v *bool) *int64 {
	if v == nil {
		return nil
	}
	var n int64
	if *v {
		n = 1
	}
	return &n
}

func normalized(v *string, parse func(string) []string) *string {
	if v == nil {
		return nil
	}
	text := strings.Join(parse(*v), "\n")
	return &text
}

// fields 把設定轉成可以直接比較的值，欄位名稱與請求相同。
func (b settingsBody) fields() map[string]any {
	storage, size := "", int64(0)
	if b.TransactionPhotoStorage != nil {
		storage = *b.TransactionPhotoStorage
	}
	if b.TransactionPhotoMaxBytes != nil {
		size = *b.TransactionPhotoMaxBytes
	}
	return map[string]any{
		"publicRegistration": b.PublicRegistration, "allowedRegistrationEmails": strings.Join(b.AllowedRegistrationEmails, "\n"),
		"adminIpAllowlist": strings.Join(b.AdminIPAllowlist, "\n"), "routeAuditMode": b.RouteAuditMode,
		"transactionPhotoStorage": storage, "transactionPhotoMaxBytes": size,
		"stockAutoUpdateEnabled": b.StockAutoUpdateEnabled, "stockAutoUpdateIntervalMin": b.StockAutoUpdateIntervalMin,
	}
}
