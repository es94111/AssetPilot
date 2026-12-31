package usersettings

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"slices"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
)

// homeKey 是新首頁在 dashboard_layout 裡的欄位，和舊儀表板的 moduleOrder、hiddenModules 並存。
const homeKey = "home"

type homeModule struct {
	id       string
	replaces []string // 它合併的舊模組
}

// homeModules 是新首頁的模組，依預設順序排列。
// 舊的 summary 與 attention 變成首頁固定的部分，沒有對應的模組。
var homeModules = []homeModule{
	{"recent", []string{"recent", "incomeRecent"}},
	{"spending", []string{"spending", "whyChanged"}},
	{"netWorth", []string{"assets"}},
	{"upcoming", []string{"cashOutlook"}},
	{"heatmap", []string{"heatmap"}},
	{"invest", []string{"portfolioHealth"}},
	{"goals", []string{"goalReminders", "savingsScenario"}},
}

// HomeLayout 是新首頁的模組順序與隱藏的模組。Order 一定列出全部模組。
type HomeLayout struct {
	Order  []string `json:"order"`
	Hidden []string `json:"hidden"`
}

func defaultHomeLayout() HomeLayout { return normalizeHome(nil, []any{"invest", "goals"}) }

// normalizeHome 去掉不認得和重複的模組，沒列出的依預設順序接在後面。
func normalizeHome(order, hidden []any) HomeLayout {
	known := func(list []any) []string {
		out := []string{}
		for _, item := range list {
			if id, ok := item.(string); ok && !slices.Contains(out, id) && slices.ContainsFunc(homeModules, func(m homeModule) bool { return m.id == id }) {
				out = append(out, id)
			}
		}
		return out
	}
	out := HomeLayout{known(order), known(hidden)}
	for _, m := range homeModules {
		if !slices.Contains(out.Order, m.id) {
			out.Order = append(out.Order, m.id)
		}
	}
	return out
}

// homeFrom 讀取儲存的內容或請求內容，兩個陣列都要有。
func homeFrom(value any) (HomeLayout, bool) {
	fields, _ := value.(map[string]any)
	order, hasOrder := fields["order"].([]any)
	hidden, hasHidden := fields["hidden"].([]any)
	return normalizeHome(order, hidden), hasOrder && hasHidden
}

func savedHome(layout string) (HomeLayout, bool) {
	fields, _ := parseJSON(layout).(map[string]any)
	return homeFrom(fields[homeKey])
}

// homeFromDashboard 把舊儀表板的版面換成新首頁：合併的模組只要有一個開著就開，順序取最前面的那個。
func homeFromDashboard(old DashboardLayout) HomeLayout {
	first := map[string]int{}
	out := HomeLayout{Order: []string{}, Hidden: []string{}}
	for _, m := range homeModules {
		first[m.id] = len(old.ModuleOrder)
		hidden := true
		for _, id := range m.replaces {
			if i := slices.Index(old.ModuleOrder, id); i >= 0 {
				first[m.id] = min(first[m.id], i)
			}
			hidden = hidden && slices.Contains(old.HiddenModules, id)
		}
		out.Order = append(out.Order, m.id)
		if hidden {
			out.Hidden = append(out.Hidden, m.id)
		}
	}
	slices.SortStableFunc(out.Order, func(a, b string) int { return first[a] - first[b] })
	return out
}

// LoadHome 讀取新首頁的版面，userID 要傳 Identity.ActorID。沒有存過時由舊儀表板的版面轉換，
// 舊版面和 LoadDashboard 一樣先看這個瀏覽器的 Cookie。兩種都沒有時是預設的版面。
func LoadHome(r *http.Request, db dbq.DBTX, userID string) (HomeLayout, error) {
	row, err := dbq.New(db).UsersettingsDashboard(r.Context(), userID)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return HomeLayout{}, err
	}
	saved := textOf(row.DashboardLayout)
	if home, ok := savedHome(saved); ok {
		return home, nil
	}
	if d, ok := parseDashboardCookie(httpapi.CookieValue(r.Header, DashboardCookieName(userID))); ok {
		return homeFromDashboard(d.Layout), nil
	}
	if _, ok := layoutOf(saved); ok {
		return homeFromDashboard(legacyDashboardLayout(saved)), nil
	}
	return defaultHomeLayout(), nil
}

// setLayout 只換掉 dashboard_layout 的一個欄位，其他原樣保留。原本的內容不是 JSON 物件時沒有可以保留的。
func setLayout(ctx context.Context, q *dbq.Queries, userID, saved, key string, value any) error {
	fields := map[string]json.RawMessage{}
	if json.Unmarshal([]byte(saved), &fields) != nil || fields == nil {
		fields = map[string]json.RawMessage{}
	}
	var err error
	if fields[key], err = json.Marshal(value); err != nil {
		return err
	}
	layout, err := json.Marshal(fields)
	if err != nil {
		return err
	}
	return q.UsersettingsSetDashboard(ctx, dbq.UsersettingsSetDashboardParams{UserID: userID, DashboardLayout: string(layout)})
}

// changeLayout 鎖住設定列以後，把 dashboard_layout 的一個欄位換成 next 算出來的內容。還沒有設定列時先新增。
func (h handlers) changeLayout(ctx context.Context, userID, key string, next func(saved string) any) error {
	return h.d.Store.InTx(ctx, func(tx pgx.Tx) error {
		q := dbq.New(tx)
		if err := q.UsersettingsInsertCurrency(ctx, dbq.UsersettingsInsertCurrencyParams{UserID: userID, UpdatedAt: new(h.d.NowMS())}); err != nil {
			return err
		}
		row, err := q.UsersettingsLockDashboard(ctx, userID)
		if err != nil {
			return err
		}
		saved := textOf(row)
		return setLayout(ctx, q, userID, saved, key, next(saved))
	})
}

func textOf(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}

// RestoreHome 從個人資料包帶回新首頁的版面。設定已經存在的人，資料包的整列會被略過，
// 所以另外處理：目前還沒有存過首頁版面時才採用。layout 是資料包裡的 dashboard_layout。
func RestoreHome(ctx context.Context, tx pgx.Tx, userID, layout string) error {
	home, ok := savedHome(layout)
	if !ok {
		return nil
	}
	q := dbq.New(tx)
	saved, err := q.UsersettingsLockDashboard(ctx, userID)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil // 資料包的整列會直接新增
	}
	if err != nil {
		return err
	}
	if _, exists := savedHome(textOf(saved)); exists {
		return nil
	}
	return setLayout(ctx, q, userID, textOf(saved), homeKey, home)
}

// saveHome 對應 PUT /api/user/settings/home。版面跟著登入的人，存進資料庫，每個裝置都相同。
func (h handlers) saveHome(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	home, ok := homeFrom(map[string]any(jsin.Read(r.Body, maxBody)))
	if !ok {
		return nil, invalid("order", "order 與 hidden 都要是陣列")
	}
	if err := h.changeLayout(r.Context(), id.ActorID, homeKey, func(string) any { return home }); err != nil {
		return nil, err
	}
	return private(httpapi.JSON(http.StatusOK, home))
}
