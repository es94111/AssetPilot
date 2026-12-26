package statsreport

import (
	"bytes"
	"embed"
	htmltemplate "html/template"
	"regexp"
	"strings"
	// nosemgrep: go.lang.security.audit.xss.import-text-template.import-text-template -- 只用來寫純文字版，不會當成 HTML 顯示
	texttemplate "text/template"

	"github.com/es94111/AssetPilot/server/internal/design"
	"github.com/es94111/AssetPilot/server/internal/mailer"
)

// 信件的版面。信箱支援的寫法很少，改 mail.html.tmpl 時要遵守：
//
//   - 只用 table 排版，樣式寫在 style 屬性。拿掉 <style> 後仍要能完整閱讀，Gmail 有時會整段丟掉。
//   - 不用 SVG、flex、grid、position、CSS 變數、網頁字型和 data: 圖片。顏色只用 6 位色碼。
//   - 有底色的 td 同時寫 bgcolor，文字色和底色寫在同一格。圓角與間距在傳統版 Outlook 會不見，不能靠它們傳達意思。
//   - 圖表旁邊一定有數字，漲跌同時用符號、正負號和顏色。
//   - 整封信小於 60 KB。Gmail 大約在 100 KB 截斷。
//   - 只有亮色。color-scheme 設成 light only，手機的 Gmail 才不會自己反轉顏色。
//
// TestMailStaysCompatible 會檢查大部分規則。支援情況查 https://www.caniemail.com 。
//
//go:embed mail.html.tmpl mail.txt.tmpl
var templates embed.FS

// 天空由 tools/generate-email-sky.mjs 產生，檔名是時段。
//
//go:embed sky/*.png
var skies embed.FS

var (
	indent   = regexp.MustCompile(`(?m)^\s+`)
	htmlMail = htmltemplate.Must(htmltemplate.New("mail").Funcs(htmltemplate.FuncMap{
		"color":    design.Color,
		"mso":      func(kind string) htmltemplate.HTML { return mso[kind] },
		"last":     func(i int, n int) bool { return i == n-1 },
		"stick":    func(height int, tone string) column { return column{Height: height, Tone: design.Color(tone)} },
		"weekdays": func() []string { return []string{"一", "二", "三", "四", "五", "六", "日"} },
		// 預覽文字後面補空白，信箱才不會接著顯示內文。
		"padding": func() [90]struct{} { return [90]struct{}{} },
	}).Parse(source("mail.html.tmpl")))
	textMail = texttemplate.Must(texttemplate.New("mail").Parse(source("mail.txt.tmpl")))
)

// mso 是只有傳統版 Outlook 看得到的內容。html/template 會刪掉註解，所以從這裡放進去。
var mso = map[string]htmltemplate.HTML{
	"font":  `<!--[if mso]><style>*{font-family:"Microsoft JhengHei",sans-serif !important}</style><![endif]-->`,
	"open":  `<!--[if mso]><table role="presentation" width="600" align="center" cellpadding="0" cellspacing="0" border="0"><tr><td><![endif]-->`,
	"close": `<!--[if mso]></td></tr></table><![endif]-->`,
}

// source 去掉 HTML 範本的縮排。Gmail 超過約 100 KB 就會截斷，縮排不用跟著寄。
func source(name string) string {
	b, err := templates.ReadFile(name)
	if err != nil {
		panic(err)
	}
	if strings.HasPrefix(name, "mail.html") {
		return indent.ReplaceAllString(string(b), "")
	}
	return string(b)
}

const skyID = "sky@assetpilot"

func (r report) email(to Reader, origin string) (Email, error) {
	p := r.page(to, origin)
	var html, text bytes.Buffer
	if err := htmlMail.Execute(&html, p); err != nil {
		return Email{}, err
	}
	if err := textMail.Execute(&text, p); err != nil {
		return Email{}, err
	}
	image, err := skies.ReadFile("sky/" + p.Sky.Name + ".png")
	if err != nil {
		return Email{}, err
	}
	return Email{
		Subject: r.subject(to.Ledger), HTML: html.String(), Text: strings.TrimSpace(blankLines.ReplaceAllString(text.String(), "\n\n")) + "\n",
		Images: []mailer.Image{{ID: skyID, Name: "sky.png", PNG: image}},
	}, nil
}

var blankLines = regexp.MustCompile(`\n{3,}`)
