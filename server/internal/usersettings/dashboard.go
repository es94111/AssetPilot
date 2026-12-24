package usersettings

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"math"
	"net/http"
	"net/url"
	"slices"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// 儀表板可用的區塊，依預設順序排列（DASHBOARD_MODULE_IDS）。
var dashboardModules = []string{
	"summary", "heatmap", "spending", "recent", "assets", "attention", "whyChanged",
	"cashOutlook", "savingsScenario", "goalReminders", "portfolioHealth", "incomeRecent",
}

var defaultHiddenModules = []string{
	"attention", "whyChanged", "cashOutlook", "savingsScenario", "goalReminders", "portfolioHealth", "incomeRecent",
}

// DashboardLayout 對應 DashboardLayoutPreference。
type DashboardLayout struct {
	Version       int      `json:"version"`
	ModuleOrder   []string `json:"moduleOrder"`
	HiddenModules []string `json:"hiddenModules"`
}

// Dashboard 對應 DashboardLayoutPreferenceState。UpdatedAt 可能來自使用者的 Cookie，不一定是整數。
type Dashboard struct {
	Layout    DashboardLayout `json:"layout"`
	UpdatedAt float64         `json:"updatedAt"`
}

// DashboardCookieName 對應 dashboardLayoutCookieName，每個帳號各有一個 Cookie。
func DashboardCookieName(userID string) string {
	id := jsin.Trim(userID)
	if id == "" {
		id = "anonymous"
	}
	sum := sha256.Sum256([]byte(id))
	return "assetpilot_dashboard_layout_v1_" + hex.EncodeToString(sum[:])[:24]
}

// LoadDashboard 對應 readDashboardLayoutPreferenceState。先看這個瀏覽器的 Cookie，
// 沒有或看不懂時才用資料庫裡的舊設定。版面跟著登入的人，userID 要傳 Identity.ActorID。
func LoadDashboard(r *http.Request, db dbq.DBTX, userID string) (Dashboard, error) {
	return loadDashboard(r.Context(), db, userID, httpapi.CookieValue(r.Header, DashboardCookieName(userID)))
}

func loadDashboard(ctx context.Context, db dbq.DBTX, userID, cookie string) (Dashboard, error) {
	if d, ok := parseDashboardCookie(cookie); ok {
		return d, nil
	}
	row, err := dbq.New(db).UsersettingsDashboard(ctx, userID)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return Dashboard{}, err
	}
	saved := ""
	if row.DashboardLayout != nil {
		saved = *row.DashboardLayout
	}
	d := Dashboard{Layout: legacyDashboardLayout(saved)}
	if row.DashboardLayoutUpdatedAt != nil {
		d.UpdatedAt = float64(*row.DashboardLayoutUpdatedAt)
	}
	return d, nil
}

// normalizeDashboardLayout 對應同名函式。value 是 nil 時得到第一次使用的預設版面。
func normalizeDashboardLayout(value any) DashboardLayout {
	candidate, _ := value.(map[string]any)
	hidden := []string{}
	if list, ok := candidate["hiddenModules"].([]any); ok {
		hidden = knownModules(list)
	} else if value == nil {
		hidden = slices.Clone(defaultHiddenModules)
	}
	order, _ := candidate["moduleOrder"].([]any)
	return DashboardLayout{Version: 3, ModuleOrder: withMissing(knownModules(order)), HiddenModules: hidden}
}

// knownModules 去掉不認得和重複的區塊。
func knownModules(list []any) []string {
	out := []string{}
	for _, item := range list {
		if id, ok := item.(string); ok && slices.Contains(dashboardModules, id) && !slices.Contains(out, id) {
			out = append(out, id)
		}
	}
	return out
}

// withMissing 把沒列出的區塊依預設順序接在後面。
func withMissing(order []string) []string {
	for _, id := range dashboardModules {
		if !slices.Contains(order, id) {
			order = append(order, id)
		}
	}
	return order
}

// savedLayout 判斷是不是真的存過的版面。舊的設定 API 一定會存兩個陣列，
// 兩個都沒有的（例如資料庫預設的 {}）視為沒有設定過。
func savedLayout(value any) (map[string]any, bool) {
	layout, ok := value.(map[string]any)
	_, hasOrder := layout["moduleOrder"].([]any)
	_, hasHidden := layout["hiddenModules"].([]any)
	return layout, ok && (hasOrder || hasHidden)
}

func parseJSON(text string) any {
	var v any
	if json.Unmarshal([]byte(text), &v) != nil {
		return nil
	}
	return v
}

// layoutOf 接受版面物件，或存成 JSON 文字的版面。
func layoutOf(value any) (map[string]any, bool) {
	if text, ok := value.(string); ok {
		value = parseJSON(text)
	}
	return savedLayout(value)
}

// parseDashboardCookie 對應 parseDashboardLayoutCookieStateOrNull。
func parseDashboardCookie(raw string) (Dashboard, bool) {
	decoded, err := url.PathUnescape(raw)
	if err != nil || !utf8.ValidString(decoded) {
		return Dashboard{}, false
	}
	value, ok := parseJSON(decoded).(map[string]any)
	if !ok {
		return Dashboard{}, false
	}
	inner, hasLayout := value["layout"]
	if !hasLayout { // 更早的格式只存版面，沒有版本
		layout, ok := savedLayout(value)
		return Dashboard{Layout: normalizeDashboardLayout(layout)}, ok
	}
	layout, ok := layoutOf(inner)
	stamp, hasStamp := value["updatedAt"]
	updatedAt := jsin.Number(stamp)
	if !ok || !hasStamp || math.IsInf(updatedAt, 0) || !(updatedAt >= 0) {
		return Dashboard{}, false
	}
	return Dashboard{Layout: normalizeDashboardLayout(layout), UpdatedAt: updatedAt}, true
}

// legacyDashboardLayout 對應 resolveDashboardLayoutPreference 讀取資料庫舊設定的部分。
// 早期版本沒有 summary、heatmap、recent 三個區塊，要補在使用者習慣的位置。
func legacyDashboardLayout(saved string) DashboardLayout {
	value, ok := layoutOf(saved)
	if !ok {
		return normalizeDashboardLayout(nil)
	}
	layout := normalizeDashboardLayout(value)
	list, _ := value["moduleOrder"].([]any)
	requested := knownModules(list)
	if slices.ContainsFunc(requested, func(id string) bool { return id == "summary" || id == "heatmap" || id == "recent" }) {
		return layout
	}
	order := []string{"summary"}
	for _, id := range requested {
		order = append(order, id)
		if id == "incomeRecent" {
			order = append(order, "recent")
		}
	}
	layout.ModuleOrder = withMissing(order)
	if slices.Contains(layout.HiddenModules, "incomeRecent") && !slices.Contains(layout.HiddenModules, "recent") {
		layout.HiddenModules = append(layout.HiddenModules, "recent")
	}
	return layout
}
