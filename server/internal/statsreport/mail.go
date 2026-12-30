package statsreport

import (
	"embed"
	htmltemplate "html/template"

	"github.com/es94111/AssetPilot/server/internal/design"
	"github.com/es94111/AssetPilot/server/internal/letter"
)

// 報表信的版面。共用的外框與信箱的限制見 letter 套件，另外兩條只和報表有關：
//
//   - 圖表旁邊一定有數字，漲跌同時用符號、正負號和顏色。
//   - 天空跟著寄出的時段換，問候也是。
//
//go:embed mail.html.tmpl mail.txt.tmpl
var templates embed.FS

var mailLayout = letter.Parse(templates, "mail", htmltemplate.FuncMap{
	"last":     func(i int, n int) bool { return i == n-1 },
	"stick":    func(height int, tone string) column { return column{Height: height, Tone: design.Color(tone)} },
	"weekdays": func() []string { return []string{"一", "二", "三", "四", "五", "六", "日"} },
})

// Frame 是信件外框要的內容。
func (p page) Frame() letter.Frame {
	return letter.Frame{Title: p.Title + " " + p.Report, Kind: p.Report, Preheader: p.Preheader, Sky: p.Sky, Pad: true}
}

func (r report) email(to Reader, origin string) (Email, error) {
	p := r.page(to, origin)
	return mailLayout.Write(r.subject(to.Ledger), p, letter.Sky(p.Sky.Name))
}
