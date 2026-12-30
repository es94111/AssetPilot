package letter

import (
	"cmp"
	htmltemplate "html/template"
	"net/url"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/design"
)

// Notice 是一封短信：一句話、幾項重點、一個按鈕。邀請、提醒、加入通知與測試信都用它。
//
// 使用者取的名稱要先用 Name 整理過才能放進來。沒有內容的欄位不會出現在信裡。
type Notice struct {
	Subject, Preheader string
	Kind               string   // 右上角，例如「共用帳本邀請」
	Title              []string // 天空上的大字，一個元素一行
	From               string   // 大字下面的信箱。名稱可以自己取，有信箱才看得出是誰
	Lead               string   // 信箱下面的一句話，例如快到期了
	Art                string   // sky/ 裡的圖，空字串是白天的天空
	Facts              []Fact
	Button, Link, Hint string // Hint 在按鈕下面，說明按了會怎樣。沒有 Link 就沒有按鈕
	Sections           []Section
	Reason             string // 為什麼會收到這封信
}

// Fact 是一項重點。Mail 代表內容是信箱。
type Fact struct {
	Name, Value string
	Mail        bool
}

// Section 是按鈕下面的說明。Lead、Hint 和 Body 可以用換行分成幾行，手機上一行放得下 22 個字。
type Section struct{ Title, Body string }

// Site 是網站的網域，例如 asset.example.com。按鈕打不開時，自己到網站登入也看得到同樣的東西，不用附上一長串的連結。
func (n Notice) Site() string {
	u, err := url.Parse(n.Link)
	if err != nil {
		return ""
	}
	return u.Host
}

var notice = Parse(templates, "notice", htmltemplate.FuncMap{
	"lines": func(s string) []string { return strings.Split(s, "\n") },
})

// noon 是白天的天空。通知信不知道會在幾點打開，所以固定用白天。
const noon = 12

// Letter 把內容排成一封信。
func (n Notice) Letter() (Letter, error) {
	return notice.Write(n.Subject, struct {
		Notice
		Frame Frame
	}{n, Frame{Title: n.Subject, Kind: n.Kind, Preheader: n.Preheader, Sky: design.SkyAt(noon)}}, Sky(cmp.Or(n.Art, "day")))
}
