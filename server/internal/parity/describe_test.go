package parity

import (
	"encoding/json/jsontext"
	"net/http"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/station"
)

func TestDescribe(t *testing.T) {
	for _, c := range []struct {
		v    any
		want string
	}{
		{missing{}, "沒有這個欄位"}, {nil, "null"}, {true, "布林 true"}, {"", "空字串"}, {"私人🌕", "字串（4 字）"},
		{"2026-12-23T00:00:00.000Z", "時間字串"}, {jsontext.Value("100"), "數字（整數）"}, {jsontext.Value("1.250"), "數字（小數 2 位）"},
		{map[string]any{"a": nil}, "物件（1 個欄位）"}, {[]any{nil, nil}, "陣列（2 筆）"},
	} {
		if got := describe(c.v); got != c.want {
			t.Errorf("%v 得到 %s，應為 %s", c.v, got, c.want)
		}
	}
}

// 訊息要看得出操作、處理者、欄位與兩站的型別，而且不能帶出值。
func TestDifferenceMessages(t *testing.T) {
	route := http.Header{station.RouteHeader: {"tags GET /api/tags/{id}"}, "Cache-Control": {"no-store"}}
	left := responseSide(t, nil, `{"color":"private-a1","count":1,"ok":true,"items":[1,2],"note":"x"}`)
	right := responseSide(t, route, `{"color":"private-b1","count":"1","ok":false,"items":[1]}`)
	c := Case{Name: "getTag/success", Method: "GET", Path: "/api/tags/{{tag}}"}
	left.vars = map[string]string{"tag": "private-id"}
	right.vars = left.vars
	diffs, err := Run(left, right, []Case{c})
	if err != nil {
		t.Fatal(err)
	}
	text := strings.Join(diffs, "\n")
	const prefix = "[getTag/success] GET /api/tags/{{tag}}（Go 的 tags 群組處理） "
	for _, want := range []string{
		`標頭 Cache-Control：Node=沒有 Go="no-store"`,
		"欄位 /color：Node=字串（10 字） Go=字串（10 字），從第 9 個字開始不同",
		"欄位 /count：Node=數字（整數） Go=字串（1 字）",
		"欄位 /items：Node=陣列（2 筆） Go=陣列（1 筆）",
		"欄位 /note：Node=字串（1 字） Go=沒有這個欄位",
		"欄位 /ok：Node=布林 true Go=布林 false",
	} {
		if !strings.Contains(text, prefix+want+"\n") && !strings.HasSuffix(text, prefix+want) {
			t.Errorf("缺少訊息 %s", want)
		}
	}
	if len(diffs) != 6 || strings.Contains(text, "private") {
		t.Errorf("得到 %d 處差異：\n%s", len(diffs), text)
	}
	if len(right.Served) != 1 || right.Served[0] != "tags GET /api/tags/{id}" || left.Served[0] != "" {
		t.Errorf("處理者紀錄 %q %q", left.Served, right.Served)
	}
}

func TestExpectationMessage(t *testing.T) {
	side := responseSide(t, nil, `{"color":"private"}`)
	c := Case{Name: "x", Method: "GET", Path: "/", Expect: map[string]any{"/color": jsontext.Value("1")}}
	_, err := side.send(c)
	if err == nil || !strings.Contains(err.Error(), "/color 預期=數字（整數） 收到=字串（7 字）") || strings.Contains(err.Error(), "private") {
		t.Errorf("%v", err)
	}
	c.Expect = map[string]any{"/missing": "x"}
	if _, err = side.send(c); err == nil || !strings.Contains(err.Error(), "收到=沒有這個欄位") {
		t.Errorf("%v", err)
	}
}

func TestMarkBeforeEachRequest(t *testing.T) {
	var order []int
	left, right := responseSide(t, nil, "{}"), responseSide(t, nil, "{}")
	right.Mark = func(i int) error { order = append(order, i); return nil }
	if _, err := Run(left, right, []Case{{Name: "a", Method: "GET", Path: "/"}, {Name: "b", Method: "GET", Path: "/"}}); err != nil {
		t.Fatal(err)
	}
	if len(order) != 2 || order[0] != 0 || order[1] != 1 {
		t.Errorf("標記順序 %v", order)
	}
}
