// Package letter 寫好要寄給使用者的信：共用的外框、通知信的版面，以及把使用者取的名稱放進信裡的規則。
//
// 這裡只寫內容，不寄信，也不匯入 core，所以 ledger 等底層套件都能用。寄信由 mailer 負責。
package letter

import (
	"bytes"
	"embed"
	htmltemplate "html/template"
	"io/fs"
	"regexp"
	"strings"
	// nosemgrep: go.lang.security.audit.xss.import-text-template.import-text-template -- 只用來寫純文字版，不會當成 HTML 顯示
	texttemplate "text/template"

	"github.com/es94111/AssetPilot/server/internal/design"
)

// Letter 是一封寫好的信。Text 是純文字版，給不顯示 HTML 的信箱與螢幕報讀。
type Letter struct {
	Subject, HTML, Text string
	Images              []Image
}

// Image 是 HTML 用 cid:ID 引用的圖片，跟著信一起寄。ID 與 Name 只用英數字和 . - @。
type Image struct {
	ID   string
	Name string
	PNG  []byte
}

// 信箱支援的寫法很少，改 *.html.tmpl 時要遵守：
//
//   - 只用 table 排版，樣式寫在 style 屬性。拿掉 <style> 後仍要能完整閱讀，Gmail 有時會整段丟掉。
//   - 不用 SVG、flex、grid、position、CSS 變數、網頁字型和 data: 圖片。顏色只用 6 位色碼。
//   - 有底色的 td 同時寫 bgcolor，文字色和底色寫在同一格。圓角與間距在傳統版 Outlook 會不見，不能靠它們傳達意思。
//   - 只有亮色。color-scheme 設成 light only，手機的 Gmail 才不會自己反轉顏色。
//   - 整封信小於 60 KB。Gmail 大約在 100 KB 截斷。
//
// lettertest.Check 會檢查大部分規則。支援情況查 https://www.caniemail.com 。
//
//go:embed frame.html.tmpl notice.html.tmpl notice.txt.tmpl
var templates embed.FS

// 天空由 tools/generate-email-sky.mjs 產生。檔名是時段，together 是兩架飛機。
//
//go:embed sky/*.png
var skies embed.FS

// SkyID 是天空圖的識別碼，範本用 cid: 引用它。
const SkyID = "sky@assetpilot"

// Sky 取得一張天空圖。名稱寫錯時直接中止，測試就會發現。
func Sky(name string) Image {
	png, err := skies.ReadFile("sky/" + name + ".png")
	if err != nil {
		panic(err)
	}
	return Image{ID: SkyID, Name: "sky.png", PNG: png}
}

// Frame 是外框要的內容。Pad 在預覽文字後面補空白，信箱才不會接著顯示內文。
type Frame struct {
	Title, Kind, Preheader string
	Sky                    design.Sky
	Pad                    bool
}

// mso 是只有傳統版 Outlook 看得到的內容。html/template 會刪掉註解，所以從這裡放進去。
var mso = map[string]htmltemplate.HTML{
	"font":  `<!--[if mso]><style>*{font-family:"Microsoft JhengHei",sans-serif !important}</style><![endif]-->`,
	"open":  `<!--[if mso]><table role="presentation" width="600" align="center" cellpadding="0" cellspacing="0" border="0"><tr><td><![endif]-->`,
	"close": `<!--[if mso]></td></tr></table><![endif]-->`,
}

var frame = htmltemplate.Must(htmltemplate.New("frame").Funcs(htmltemplate.FuncMap{
	"color":   design.Color,
	"mso":     func(kind string) htmltemplate.HTML { return mso[kind] },
	"padding": func() [90]struct{} { return [90]struct{}{} },
}).Parse(source(templates, "frame.html.tmpl")))

var indent = regexp.MustCompile(`(?m)^\s+`)

// source 去掉 HTML 範本的縮排。Gmail 超過約 100 KB 就會截斷，縮排不用跟著寄。
func source(files fs.FS, name string) string {
	b, err := fs.ReadFile(files, name)
	if err != nil {
		panic(err)
	}
	if strings.HasSuffix(name, ".html.tmpl") {
		return indent.ReplaceAllString(string(b), "")
	}
	return string(b)
}

// Template 是一種信的版面，HTML 版與純文字版用同一份資料。
type Template struct {
	html *htmltemplate.Template
	text *texttemplate.Template
}

// Parse 讀取 name.html.tmpl 與 name.txt.tmpl。HTML 版可以用外框的 start、brand、art 與 end。
// 範本寫錯時直接中止，只在程式啟動時呼叫。
func Parse(files fs.FS, name string, funcs htmltemplate.FuncMap) Template {
	html := htmltemplate.Must(frame.Clone())
	return Template{
		html: htmltemplate.Must(html.New(name).Funcs(funcs).Parse(source(files, name+".html.tmpl"))),
		text: texttemplate.Must(texttemplate.New(name).Parse(source(files, name+".txt.tmpl"))),
	}
}

var blankLines = regexp.MustCompile(`\n{3,}`)

// Write 把資料放進版面。
func (t Template) Write(subject string, data any, images ...Image) (Letter, error) {
	var html, text bytes.Buffer
	if err := t.html.Execute(&html, data); err != nil {
		return Letter{}, err
	}
	if err := t.text.Execute(&text, data); err != nil {
		return Letter{}, err
	}
	return Letter{
		Subject: subject, HTML: html.String(), Text: strings.TrimSpace(blankLines.ReplaceAllString(text.String(), "\n\n")) + "\n",
		Images: images,
	}, nil
}
