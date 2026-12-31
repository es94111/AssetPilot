// Package lettertest 是寫信的測試共用的檢查。
package lettertest

import (
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/letter"
)

var (
	banned  = regexp.MustCompile(`(?i)<svg|<script|data:image|display:\s*(flex|grid)|position:|var\(--|rgba?\(|url\(|@import|<link|ZgotmplZ|<no value>|%!|\}\}`)
	escaped = regexp.MustCompile(`&#\d+;`)
	color   = regexp.MustCompile(`#[0-9a-zA-Z]+`)
	six     = regexp.MustCompile(`^#[0-9a-f]{6}$`)
)

// Check 檢查一封信有沒有用到信箱不支援的寫法。規則見 letter.go。
func Check(t *testing.T, name string, mail letter.Letter) {
	t.Helper()
	if found := banned.FindString(mail.HTML); found != "" {
		t.Errorf("%s 用了信箱不支援的 %q", name, found)
	}
	for _, hex := range color.FindAllString(escaped.ReplaceAllString(mail.HTML, ""), -1) {
		if !six.MatchString(hex) {
			t.Errorf("%s 的色碼 %s 不是 6 位", name, hex)
		}
	}
	if len(mail.HTML) > 60_000 { // Gmail 大約在 100 KB 截斷
		t.Errorf("%s 有 %d 個位元組", name, len(mail.HTML))
	}
	if strings.Count(mail.HTML, "<h1") != 1 || strings.Count(mail.HTML, "cid:"+letter.SkyID) != 1 || strings.Count(mail.HTML, "<table") != strings.Count(mail.HTML, "</table>") {
		t.Errorf("%s 的標題、圖片或表格數量不對", name)
	}
	if len(mail.Images) != 1 || mail.Images[0].ID != letter.SkyID || !strings.HasPrefix(string(mail.Images[0].PNG), "\x89PNG") {
		t.Errorf("%s 沒有附上天空", name)
	}
	if strings.ContainsAny(mail.Text, "<>&{}") || mail.Text == "" {
		t.Errorf("%s 的純文字版不乾淨：%s", name, mail.Text)
	}
}

// Same 和 testdata/mail 裡的樣本比對。版面或文案一改，樣本就會不同。
// 確認過畫面後加上 UPDATE_MAIL=1 重跑，就會更新。
func Same(t *testing.T, name string, mail letter.Letter) {
	t.Helper()
	for ext, got := range map[string]string{".html": mail.HTML, ".txt": "主旨：" + mail.Subject + "\n\n" + mail.Text} {
		file := filepath.Join("testdata", "mail", name+ext)
		if os.Getenv("UPDATE_MAIL") != "" {
			if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
				t.Fatal(err)
			}
			if err := os.WriteFile(file, []byte(got), 0o644); err != nil {
				t.Fatal(err)
			}
		}
		want, err := os.ReadFile(file)
		if err != nil {
			t.Fatal(err)
		}
		if got != strings.ReplaceAll(string(want), "\r\n", "\n") {
			t.Errorf("%s 和樣本不同。畫面沒有問題的話，加上 UPDATE_MAIL=1 重跑", file)
		}
	}
}
