package design

import (
	"cmp"
	"encoding/json"
	"os"
	"testing"
)

// 網頁、App 與伺服器用同一組案例，同一個分類在哪裡都是同一個顏色。
func TestCategoryToneMatchesSharedCases(t *testing.T) {
	b, err := os.ReadFile("../../../shared/design/category-cases.json")
	if err != nil {
		t.Fatal(err)
	}
	var cases []struct {
		Name   string `json:"name"`
		Parent string `json:"parent"`
		Color  string `json:"color"`
		Tone   int    `json:"tone"`
	}
	if err := json.Unmarshal(b, &cases); err != nil || len(cases) < 20 {
		t.Fatalf("只有 %d 筆案例（%v）", len(cases), err)
	}
	for _, c := range cases {
		if got := categoryTone(cmp.Or(c.Parent, c.Name), c.Color); got != c.Tone {
			t.Errorf("%s／%s %s 是 %d，應為 %d", c.Parent, c.Name, c.Color, got, c.Tone)
		}
	}
	for _, bad := range []string{"", "red", "#abc", `"><script>`, "#12345678"} {
		if got := CategoryColor("沒看過的名稱", bad); got != Color("catOther") {
			t.Errorf("%q 變成 %s", bad, got)
		}
	}
}

func TestSkyAndMix(t *testing.T) {
	for hour, want := range map[float64]string{0: "night", 4.99: "night", 5: "dawn", 7.99: "dawn", 8: "day", 16.4: "day", 16.5: "dusk", 18.49: "dusk", 18.5: "night", 23.9: "night"} {
		if got := SkyAt(hour).Name; got != want {
			t.Errorf("%v 點是 %s，應為 %s", hour, got, want)
		}
	}
	for _, c := range []struct {
		share float64
		want  string
	}{{0, "#ffffff"}, {1, "#000000"}, {0.5, "#808080"}} {
		if got := Mix("#000000", "#ffffff", c.share); got != c.want {
			t.Errorf("%v 是 %s，應為 %s", c.share, got, c.want)
		}
	}
}
