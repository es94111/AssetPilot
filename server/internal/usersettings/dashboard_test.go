package usersettings

import (
	"encoding/json/v2"
	"net/url"
	"reflect"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
)

func TestDashboardMatchesNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Value                                  any
		Normalized, Resolved                   DashboardLayout
		Cookie, Legacy, Serialized, User, Name string
		State                                  *Dashboard
		UpdatedAt                              float64
	}](t, "dashboard-layout") {
		check := func(what string, got, want any) {
			t.Helper()
			if !reflect.DeepEqual(got, want) {
				t.Fatalf("第 %d 筆的%s\n得到 %+v\n應為 %+v", i, what, got, want)
			}
		}
		normalized := normalizeDashboardLayout(c.Value)
		check("版面", normalized, c.Normalized)
		check("舊設定 "+c.Legacy, legacyDashboardLayout(c.Legacy), c.Resolved)
		check("Cookie 名稱", DashboardCookieName(c.User), c.Name)
		var state *Dashboard
		if d, ok := parseDashboardCookie(c.Cookie); ok {
			state = &d
		}
		check("Cookie "+c.Cookie, state, c.State)
		text, err := json.Marshal(Dashboard{normalized, c.UpdatedAt})
		if err != nil {
			t.Fatal(err)
		}
		check("Cookie 內容", url.QueryEscape(string(text)), c.Serialized)
	}
}
