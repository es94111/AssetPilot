package imports

import (
	"fmt"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 這個檔案把資料匯出成 CSV，再照網頁的方式匯入空帳本，內容要和原本相同。

// 各種備註的內容都不變。開頭與結尾的空白由網頁去掉，不在這裡。
func TestNotesSurvive(t *testing.T) {
	notes := map[string]string{
		"負數": "-5", "小數負數": "-1.50", "科學記號": "-1e5", "加號": "+886", "公式": `=HYPERLINK("http://x","y")`, "帳號": "@evan", "減號文字": "-- 備註",
		"逗號": "a,b", "引號": `他說 "好"`, "只有引號": `"`, "引號逗號": `",",`, "換行": "第一行\n第二行", "空行": "a\n\nb", "表情": "👨‍👩‍👧 🇹🇼", "全形": "（全形）＝１２３，", "零": "0",
		"像陣列": "[]", "單引號": "'70s", "單引號結尾": "it's", "超長": strings.Repeat("長😀\"", 9000), "反斜線": `\n \t C:\`, "分隔線": "a|b;c\tb",
		"單引號公式": "'=1+1", "單引號減號": "'-5", "兩個單引號": "''=1+1",
	}
	s := testdb.New(t)
	testdb.User(t, s, "from")
	testdb.User(t, s, "to")
	i := 0
	for _, note := range notes {
		i++
		testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, note)
			VALUES ($1, 'from', 'expense', $2, $2, $2, 'TWD', '1', '2026-01-01', '', '', $3)`, fmt.Sprint("n", i), i, note)
	}
	newTrip(t, s).move("from", "to", "transactions")
	for name, note := range notes {
		t.Run(name, func(t *testing.T) {
			got := testdb.One[string](t, s, `SELECT COALESCE((SELECT n.note FROM transactions n JOIN transactions o ON o.amount = n.amount AND o.user_id = 'from'
				WHERE n.user_id = 'to' AND o.note = $1), '（沒有匯入）')`, note)
			if got != note {
				t.Errorf("原本 %.60q，匯入後 %.60q", note, got)
			}
		})
	}
}
