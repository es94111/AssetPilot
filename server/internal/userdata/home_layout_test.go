package userdata_test

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 個人資料包帶得走新首頁的版面。新帳號一開始就有設定，整列會被略過，版面仍要帶回來。
func TestBundleCarriesHomeLayout(t *testing.T) {
	t.Parallel()
	const home = `"home":{"order":["goals","recent","spending","netWorth","upcoming","heatmap","invest"],"hidden":["recent"]}`
	from := testdb.New(t)
	testdb.User(t, from, "source")
	testdb.Exec(t, from, `INSERT INTO user_settings (user_id, default_currency, dashboard_layout, updated_at) VALUES ('source', 'JPY', $1, 1)`, `{`+home+`,"moduleOrder":["recent"]}`)
	w := testapp.New(t, from, testapp.Options{}).Do("source", "GET", bundlePath, nil)
	if w.Code != 200 {
		t.Fatalf("匯出得到 %d %.300s", w.Code, w.Body)
	}
	zip := w.Body.Bytes()
	for _, c := range []struct{ name, before, want string }{
		{"沒有設定列", "", `JPY {` + home + `,"moduleOrder":["recent"]}`},
		{"新帳號", `{}`, `TWD {` + home + `}`},
		{"保留目前的舊版面", `{"moduleOrder":["assets"]}`, `TWD {` + home + `,"moduleOrder":["assets"]}`},
		{"目前的新版面優先", `{"home":{"order":[],"hidden":[]}}`, `TWD {"home":{"order":[],"hidden":[]}}`},
	} {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			to := testdb.New(t)
			testdb.User(t, to, "target")
			if c.before != "" {
				testdb.Exec(t, to, `INSERT INTO user_settings (user_id, dashboard_layout, updated_at) VALUES ('target', $1, 9)`, c.before)
			}
			a := testapp.New(t, to, testapp.Options{})
			if code, got := restore(t, a, "target", "", zip); code != 200 {
				t.Fatalf("還原得到 %d %+v", code, got)
			}
			if got := testdb.One[string](t, to, `SELECT concat_ws(' ', default_currency, dashboard_layout) FROM user_settings WHERE user_id = 'target'`); got != c.want {
				t.Errorf("得到 %s\n應為 %s", got, c.want)
			}
		})
	}
}
