package usersettings

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const homePath = "/api/user/settings/home"

func short(l HomeLayout) string {
	return strings.Join(l.Order, ",") + "|" + strings.Join(l.Hidden, ",")
}

// 舊的 12 個模組換成新的 7 個。cookie 是這個瀏覽器的設定，優先於資料庫裡的舊設定，但比不上存過的新設定。
func TestLoadHome(t *testing.T) {
	t.Parallel()
	const standard = "recent,spending,netWorth,upcoming,heatmap,invest,goals"
	cookie := func(order, hidden string) string {
		return `{"layout":{"moduleOrder":[` + order + `],"hiddenModules":[` + hidden + `]},"updatedAt":1}`
	}
	s := testdb.New(t)
	testdb.User(t, s, "u")
	testdb.Exec(t, s, `INSERT INTO user_settings (user_id, updated_at) VALUES ('u', 7)`)
	for _, c := range []struct{ name, saved, cookie, want string }{
		{"沒有存過", `{}`, "", standard + "|invest,goals"},
		{"看不懂", `x`, "x", standard + "|invest,goals"},
		{"不是物件", `[1]`, "", standard + "|invest,goals"},
		// 舊的預設順序是 heatmap、spending、recent、assets……，全部打開。
		{"舊設定全開", `{"moduleOrder":[],"hiddenModules":[]}`, "", "heatmap,spending,recent,netWorth,upcoming,goals,invest|"},
		{"順序取最前面的", `{"moduleOrder":["summary","goalReminders","whyChanged","assets","spending","savingsScenario"],"hiddenModules":[]}`, "", "goals,spending,netWorth,heatmap,recent,upcoming,invest|"},
		{"有一個開著就開", `{"moduleOrder":["summary"],"hiddenModules":["spending","goalReminders","savingsScenario","recent","cashOutlook"]}`, "", "heatmap,spending,recent,netWorth,upcoming,goals,invest|upcoming,goals"},
		{"兩個都關才關", `{"moduleOrder":["summary"],"hiddenModules":["spending","whyChanged","recent","incomeRecent","assets","heatmap","portfolioHealth"]}`, "", "heatmap,spending,recent,netWorth,upcoming,goals,invest|recent,spending,netWorth,heatmap,invest"},
		{"Cookie", `{"moduleOrder":["summary","assets"],"hiddenModules":[]}`, cookie(`"cashOutlook"`, `"assets"`), "upcoming,heatmap,spending,recent,netWorth,goals,invest|netWorth"},
		{"新的優先", `{"moduleOrder":["assets"],"hiddenModules":[],"home":{"order":["goals"],"hidden":["recent"]}}`, cookie(`"cashOutlook"`, ``), "goals,recent,spending,netWorth,upcoming,heatmap,invest|recent"},
		{"去掉不認得的", `{"home":{"order":["x",1,"invest","invest"],"hidden":["summary","heatmap",null]}}`, "", "invest,recent,spending,netWorth,upcoming,heatmap,goals|heatmap"},
		{"壞掉的新設定", `{"home":{"order":"x"}}`, "", standard + "|invest,goals"},
	} {
		testdb.Exec(t, s, `UPDATE user_settings SET dashboard_layout = $1`, c.saved)
		r := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil)
		if c.cookie != "" {
			r.Header.Set("Cookie", DashboardCookieName("u")+"="+url.PathEscape(c.cookie))
		}
		if got, err := LoadHome(r, s.Pool, "u"); err != nil || short(got) != c.want {
			t.Errorf("%s 得到 %s（%v），應為 %s", c.name, short(got), err, c.want)
		}
	}
	if got, err := LoadHome(httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil), s.Pool, "nobody"); err != nil || short(got) != standard+"|invest,goals" {
		t.Errorf("沒有設定列的人得到 %s（%v）", short(got), err)
	}
}

func homeAPI(t *testing.T) (*store.Store, *testapi.API) {
	t.Helper()
	s := testdb.New(t)
	testdb.User(t, s, "u")
	return s, testapi.New(t, s, func(rt *httpapi.Router, d *core.Deps) { Register(rt, d) })
}

func layoutText(t *testing.T, s *store.Store) string {
	t.Helper()
	return testdb.One[string](t, s, `SELECT dashboard_layout FROM user_settings WHERE user_id = 'u'`)
}

func TestSaveHome(t *testing.T) {
	t.Parallel()
	s, a := homeAPI(t)
	const saved = `{"order":["goals","recent","spending","netWorth","upcoming","heatmap","invest"],"hidden":["recent"]}`
	// 還沒有設定列的人會新增一列，其他欄位是預設值。
	a.Want("u", "PUT", homePath, `{"order":["goals","x"],"hidden":["recent","recent"]}`, 200, saved)
	if got := testdb.One[string](t, s, `SELECT concat_ws(' ', default_currency, pinned_currencies, updated_at > 0) FROM user_settings`); got != `TWD ["TWD"] t` {
		t.Errorf("新增的設定列是 %s", got)
	}
	for _, body := range []string{``, `{}`, `[]`, `{"order":[]}`, `{"hidden":[]}`, `{"order":"recent","hidden":[]}`, `{"order":[],"hidden":null}`} {
		a.Want("u", "PUT", homePath, body, 400, `{"error":"ValidationError","field":"order","message":"order 與 hidden 都要是陣列"}`)
	}
	a.Want("", "PUT", homePath, saved, 401, `{"error":"未登入"}`)

	// 只換掉 home：舊版面、不認得的欄位與兩個版本號都不變。
	const old = `{"future":12345678901234567890,"hiddenModules":["assets"],"moduleOrder":["recent"]`
	testdb.Exec(t, s, `UPDATE user_settings SET dashboard_layout = $1, dashboard_layout_updated_at = 5, updated_at = 6`, old+`}`)
	a.Want("u", "PUT", homePath, saved, 200, saved)
	if got := layoutText(t, s); got != `{"future":12345678901234567890,"hiddenModules":["assets"],"home":`+saved+`,"moduleOrder":["recent"]}` {
		t.Errorf("存成 %s", got)
	}
	if got := testdb.One[string](t, s, `SELECT concat_ws(' ', dashboard_layout_updated_at, updated_at) FROM user_settings`); got != "5 6" {
		t.Errorf("版本號變成 %s", got)
	}

	// 舊的 GET 不受影響，舊的 PUT 也不會清掉 home。
	const oldPath = "/api/user/settings/dashboard"
	before := testapi.Read[Dashboard](t, a.Do("u", "GET", oldPath, ""), 200)
	if before.UpdatedAt != 5 || before.Layout.ModuleOrder[0] != "recent" || strings.Join(before.Layout.HiddenModules, ",") != "assets" {
		t.Errorf("舊版面變成 %+v", before)
	}
	w := a.Do("u", "PUT", oldPath, `{"layout":{"moduleOrder":["assets"],"hiddenModules":[]},"expectedUpdatedAt":5}`)
	if w.Code != 200 {
		t.Fatalf("舊版面儲存得到 %d %s", w.Code, w.Body)
	}
	cookie, _, _ := strings.Cut(w.Header().Get("Set-Cookie"), ";")
	r := httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/", nil)
	r.Header.Set("Cookie", cookie)
	if got, err := LoadHome(r, s.Pool, "u"); err != nil || short(got) != "goals,recent,spending,netWorth,upcoming,heatmap,invest|recent" {
		t.Errorf("舊版面儲存後，新首頁變成 %s（%v）", short(got), err)
	}
	// 只存過新首頁的人，舊儀表板仍是第一次使用的預設版面。
	testdb.Exec(t, s, `UPDATE user_settings SET dashboard_layout = '{}'`)
	a.Want("u", "PUT", homePath, saved, 200, saved)
	if got := testapi.Read[Dashboard](t, a.Do("u", "GET", oldPath, ""), 200); len(got.Layout.HiddenModules) != len(defaultHiddenModules) {
		t.Errorf("舊儀表板變成 %+v", got.Layout)
	}
}

// 同時儲存時不會失敗，也不會弄丟舊版面。
func TestSaveHomeTogether(t *testing.T) {
	t.Parallel()
	s, a := homeAPI(t)
	codes := make([]int, 8)
	testdb.Together(len(codes), func(i int) {
		codes[i] = a.Do("u", "PUT", homePath, fmt.Sprintf(`{"order":["%s"],"hidden":[]}`, homeModules[i%len(homeModules)].id)).Code
	})
	for _, code := range codes {
		if code != 200 {
			t.Fatalf("得到 %v", codes)
		}
	}
	var got struct {
		Home HomeLayout `json:"home"`
	}
	if err := json.Unmarshal([]byte(layoutText(t, s)), &got); err != nil || len(got.Home.Order) != len(homeModules) {
		t.Errorf("存成 %s（%v）", layoutText(t, s), err)
	}
}
