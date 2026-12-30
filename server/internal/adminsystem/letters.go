package adminsystem

import (
	"fmt"
	"time"

	"github.com/es94111/AssetPilot/server/internal/letter"
)

// testLetter 寫一封測試信。版面和邀請信相同，收到以後能順便確認圖片、連結與垃圾郵件的情況。
//
// 沒有可以放進信件的網址時，origin 是空字串。這時報表還是寄得出去，但是帳本邀請會失敗，所以要說清楚。
func testLetter(to, origin string, at time.Time) (letter.Letter, error) {
	n := letter.Notice{
		Subject: "寄信設定成功了｜AssetPilot 測試信", Preheader: "報表、帳本邀請都會像這樣寄出去。",
		Kind: "測試信", Title: []string{"寄信設定成功了"},
		Facts: []letter.Fact{
			{Name: "寄到", Value: to, Mail: true},
			{Name: "寄出時間", Value: fmt.Sprintf("%d 月 %d 日 %s", at.Month(), at.Day(), at.Format("15:04"))},
		},
		Sections: []letter.Section{
			{Title: "再看兩件事", Body: "這封信在收件匣，不在垃圾郵件。\n上面看得到藍天和飛機，代表圖片也有寄到。"},
		},
		Reason: "你按了「寄一封測試信給我」，所以寄信給你。",
	}
	if origin == "" {
		n.Sections = append(n.Sections, letter.Section{Title: "還差一個設定", Body: "環境變數 APP_URL 還沒有填好。\n信裡放不了連結，帳本邀請也寄不出去。"})
	} else {
		n.Button, n.Link, n.Hint = "回到寄信設定", origin+"/settings/admin?tab=email", "打得開，代表信裡的連結也對。"
	}
	return n.Letter()
}
