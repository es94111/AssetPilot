// Package design 讓伺服器產生的畫面（報表信）和網頁、App 用同一套顏色。
//
// design.json 由 tools/generate-design-tokens.mjs 從 shared/design 產生，不要手改。
package design

import (
	_ "embed"
	"encoding/json"
	"fmt"
	"math"
	"regexp"
	"slices"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

//go:embed design.json
var source []byte

// Sky 是首頁天空的一個時段。Top 是最上面的顏色，Text 與 Text2 是放在天空上的文字。
type Sky struct {
	Name  string  `json:"name"`
	From  float64 `json:"from"` // 從幾點開始
	Top   string  `json:"top"`
	Text  string  `json:"text"`
	Text2 string  `json:"text2"`
}

var tokens = func() (t struct {
	Color map[string]string `json:"color"`
	Skies []Sky             `json:"skies"`
	Tones []struct {
		Tone  int      `json:"tone"`
		Words []string `json:"words"`
	} `json:"tones"`
	OldDefaults []string `json:"oldDefaults"`
}) {
	if err := json.Unmarshal(source, &t); err != nil {
		panic(err)
	}
	return t
}()

// Color 取得亮色的 6 位色碼，例如 Color("income")。名稱寫錯時直接中止，測試就會發現。
func Color(name string) string {
	hex, ok := tokens.Color[name]
	if !ok {
		panic("shared/design/tokens.json 沒有這個顏色：" + name)
	}
	return hex
}

// SkyAt 對應 lib/generated/design.ts 的 skyAt，hour 是帳本時區現在幾點，可以有小數。
func SkyAt(hour float64) Sky {
	found := tokens.Skies[len(tokens.Skies)-1] // 天亮以前仍是夜晚
	for _, s := range tokens.Skies {
		if hour >= s.From {
			found = s
		}
	}
	return found
}

// Mix 把 share（0 到 1）比例的 hex 調進 base，對應 CSS 的 color-mix(in srgb, …)。
func Mix(hex, base string, share float64) string {
	a, b := channels(hex), channels(base)
	var out [3]int
	for i := range out {
		out[i] = int(math.Round((b[i] + float64((a[i]-b[i])*share)) * 255))
	}
	return fmt.Sprintf("#%02x%02x%02x", out[0], out[1], out[2])
}

func channels(hex string) (out [3]float64) {
	var c [3]int
	if _, err := fmt.Sscanf(hex, "#%02x%02x%02x", &c[0], &c[1], &c[2]); err != nil {
		panic(err)
	}
	for i, v := range c {
		out[i] = float64(v) / 255
	}
	return out
}

type oklch struct{ lightness, chroma, hue float64 }

func toOKLCH(hex string) oklch {
	var c [3]float64
	for i, v := range channels(hex) {
		if v <= 0.04045 {
			c[i] = v / 12.92
		} else {
			c[i] = math.Pow((v+0.055)/1.055, 2.4)
		}
	}
	l := math.Cbrt(0.4122214708*c[0] + 0.5363325363*c[1] + 0.0514459929*c[2])
	m := math.Cbrt(0.2119034982*c[0] + 0.6806995451*c[1] + 0.1073969566*c[2])
	s := math.Cbrt(0.0883024619*c[0] + 0.2817188376*c[1] + 0.6299787005*c[2])
	a := 1.9779984951*l - 2.428592205*m + 0.4505937099*s
	b := 0.0259040371*l + 0.7827717662*m - 0.808675766*s
	return oklch{0.2104542553*l + 0.793617785*m - 0.0040720468*s, math.Hypot(a, b), math.Atan2(b, a) * 180 / math.Pi}
}

var (
	hexColor = regexp.MustCompile(`^#[0-9a-f]{6}$`)
	palette  = func() (out []string) { // 分類色 1 到 10
		for n := range 10 {
			out = append(out, Color(fmt.Sprintf("cat%d", n+1)))
		}
		return out
	}()
)

// CategoryColor 對應 lib/categoryStyle.ts：由上層分類的名稱與帳本裡存的顏色，決定畫面上的分類色。
// 回傳的一定是 6 位色碼，可以直接寫進樣式。
func CategoryColor(name, stored string) string {
	if tone := categoryTone(name, stored); tone > 0 {
		return palette[tone-1]
	}
	return Color("catOther")
}

// categoryTone 的 1 到 10 是分類色，0 是「其他」。
func categoryTone(name, stored string) int {
	hex := strings.ToLower(textx.Trim(stored))
	if !hexColor.MatchString(hex) {
		hex = ""
	}
	if i := slices.Index(palette, hex); i >= 0 {
		return i + 1
	}
	if hex == "" || slices.Contains(tokens.OldDefaults, hex) {
		name = strings.ToLower(textx.Trim(name))
		for _, t := range tokens.Tones {
			if slices.ContainsFunc(t.Words, func(word string) bool { return strings.Contains(name, word) }) {
				return t.Tone
			}
		}
	}
	if hex == "" {
		return 0
	}
	return nearestTone(hex)
}

// nearestTone 替自訂顏色找最接近的一格，接近灰色的歸「其他」。
func nearestTone(hex string) (best int) {
	target := toOKLCH(hex)
	if target.chroma < 0.03 {
		return 0
	}
	smallest := math.Inf(1)
	for i, color := range palette {
		tone := toOKLCH(color)
		turn := math.Mod(math.Abs(target.hue-tone.hue), 360)
		distance := min(turn, 360-turn) + float64(40*math.Abs(target.lightness-tone.lightness))
		if distance < smallest {
			best, smallest = i+1, distance
		}
	}
	return best
}
