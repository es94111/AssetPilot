package reconciliation

import (
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 銀行的檔案前面有幾列說明都能存成格式；沒有標題列時用 #1、#2 指定第幾欄。存好以後用識別碼就能匯入。
func TestSavedFormats(t *testing.T) {
	s := testdb.New(t)
	seed(t, s, "u")
	e := newSite(t, s)
	const rows = `2026-09-10,午餐,-100\n2026-09-13,\"晚餐, 兩人\",-88\n`
	for _, c := range []struct{ name, profile, content, bad string }{
		{"五列說明", `{"skipRows":5,"columns":{"date":"日期","amount":"金額","description":"摘要"}}`, `a\nb\nc\nd\ne\n日期,摘要,金額\n` + rows, "第 8 列"},
		{"沒有標題列", `{"hasHeader":false,"columns":{"date":"#1","description":"#2","amount":"#3"}}`, rows, "第 2 列"},
		{"沒有標題列、四列說明", `{"hasHeader":false,"skipRows":4,"columns":{"date":"#1","description":"#2","debit":"#3"}}`, `a\nb\nc\nd\n` + rows, "第 6 列"},
	} {
		t.Run(c.name, func(t *testing.T) {
			saved := e.send("u", "POST", "profiles", `{"name":"`+c.name+`","profile":`+c.profile+`}`)
			if saved.Status != 201 {
				t.Fatalf("存不進去：%v", saved)
			}
			id := saved.Body["profile"].(obj)["id"].(string)
			r := e.send("u", "POST", "import", `{"content":"`+c.content+`","profileId":"`+id+`"}`)
			if r.Status != 200 || r.Body["statementTotal"] != 2.0 || r.Body["dateFrom"] != "2026-09-10" || r.Body["dateTo"] != "2026-09-13" {
				t.Fatalf("匯入得到 %v", r)
			}
			// 看不懂的列照原檔的列數說明，整份都不匯入。
			broken := strings.Replace(c.content, "2026-09-13", "2026-13-13", 1)
			r = e.send("u", "POST", "import", `{"content":"`+broken+`","profileId":"`+id+`"}`)
			errors, _ := r.Body["errors"].([]any)
			if r.Status != 400 || len(errors) != 1 || "第 "+text(errors[0].(obj)["line"])+" 列" != c.bad {
				t.Errorf("壞掉的列得到 %v，應該說%s", r, c.bad)
			}
		})
	}
}
