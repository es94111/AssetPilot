package ledger

import (
	"encoding/json"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/letter"
	"github.com/es94111/AssetPilot/server/internal/letter/lettertest"
)

const (
	home  = "https://asset.example.com"
	token = "3f1c9a5e7b2d4f6081a3c5e7092b4d6f8e1a3c5b7d9f0e2c4a6b8d0f1e3c5a7b"
)

// expiry 是台北時間 2027 年 1 月 7 日（週四）15:00:42。
var expiry = time.Date(2027, 1, 7, 7, 0, 42, 0, time.UTC)

func family(role auth.Role) offer {
	return offer{
		from: person{"林小航", "pilot@example.com"}, confirmed: true, ledger: "我們家", to: "lin@example.com", role: role, expiresAt: expiry, timezone: "Asia/Taipei", origin: home,
	}
}

func must(t *testing.T) func(letter.Letter, error) letter.Letter {
	return func(mail letter.Letter, err error) letter.Letter {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
		return mail
	}
}

// 這些檔案可以直接用瀏覽器打開看版面。內容都是編的。
func TestLetterSamples(t *testing.T) {
	long := family(auth.RoleEditor)
	long.from = person{"Maximiliana Konstantinopolou-Wolfeschlegelstein", "maximiliana.konstantinopolou@example.com"}
	long.ledger = "林家三代同堂的共同生活費與孩子教育基金還有阿公阿嬤的醫療費和每年一次的家族旅行（2026 年重新整理的版本，舊的請不要再用）"
	unsure := family(auth.RoleEditor)
	unsure.confirmed = false
	joined := func(member person, ledgerName string) (letter.Letter, error) {
		return joinedLetter(member, ledgerName, auth.RoleEditor, expiry.Add(-6*24*time.Hour), "Asia/Taipei", home)
	}
	for name, mail := range map[string]letter.Letter{
		"invitation":        must(t)(family(auth.RoleEditor).invitation(token)),
		"invitation-viewer": must(t)(family(auth.RoleViewer).invitation(token)),
		"invitation-long":   must(t)(long.invitation(token)),
		"invitation-unsure": must(t)(unsure.invitation(token)),
		"reminder":          must(t)(family(auth.RoleEditor).reminder()),
		"reminder-long":     must(t)(long.reminder()),
		"joined":            must(t)(joined(person{"陳小美", "lin@example.com"}, "我們家")),
		"joined-long":       must(t)(joined(long.from, long.ledger)),
	} {
		lettertest.Check(t, name, mail)
		lettertest.Same(t, name, mail)
	}
}

// 信裡的說法要和站上的卡片一樣。
func TestLettersSpeakLikeThePage(t *testing.T) {
	b, err := os.ReadFile("../../../shared/i18n/app_zh_Hant_TW.arb")
	if err != nil {
		t.Fatal(err)
	}
	var words map[string]any
	if err := json.Unmarshal(b, &words); err != nil {
		t.Fatal(err)
	}
	editor, viewer := must(t)(family(auth.RoleEditor).invitation(token)), must(t)(family(auth.RoleViewer).invitation(token))
	reminder := must(t)(family(auth.RoleEditor).reminder())
	joined := must(t)(joinedLetter(person{"陳小美", "lin@example.com"}, "我們家", auth.RoleEditor, expiry, "Asia/Taipei", home))
	fill := strings.NewReplacer("{name}", "陳小美", "{ledger}", "我們家", "{when}", "1 月 7 日（週四）15:00")
	for _, c := range []struct {
		key  string
		mail letter.Letter
	}{
		{"uiLedgersDoesEditor", editor}, {"uiLedgersDoesViewer", viewer}, {"uiLedgersRemoveNow", joined},
		{"uiLedgersJoinCanEditor", editor}, {"uiLedgersJoinCanViewer", viewer}, {"uiLedgersJoinSeen", editor}, {"uiLedgersJoinUntil", editor},
		{"uiLedgersJoinLook", editor}, {"uiLedgersJoinLook", reminder}, {"uiLedgersJoinSoon", reminder},
		{"uiLedgersMemberJoined", joined}, {"uiLedgersWelcomeMembers", joined},
	} {
		said, _ := words[c.key].(string)
		if said == "" {
			t.Errorf("文字檔沒有 %s", c.key)
			continue
		}
		hidden, _, _ := strings.Cut(c.mail.HTML[strings.Index(c.mail.HTML, "mso-hide:all"):], "</div>")
		if all := strings.ReplaceAll(c.mail.Text+hidden, "\n", ""); !strings.Contains(all, fill.Replace(said)) {
			t.Errorf("站上的 %s 是 %q，信裡沒有這句：\n%s", c.key, said, c.mail.Text)
		}
	}
}

// 名稱是別人取的，不能在主旨、預覽文字或標題放進廣告，也不能多出標籤、連結或一行假的內文。
func TestNamesAreOnlyNames(t *testing.T) {
	bad := family(auth.RoleEditor)
	bad.from = person{"系統公告\u202e\r\nBcc: x@evil.example 請立刻匯款到指定帳戶", "someone@example.com"}
	bad.ledger = "恭喜中獎\r\n\r\n請點 https://evil.example/win 領取 <a href=\"https://evil.example\">按這裡</a>"
	for kind, mail := range map[string]letter.Letter{
		"邀請": must(t)(bad.invitation(token)), "提醒": must(t)(bad.reminder()),
		"加入": must(t)(joinedLetter(bad.from, "我們家", auth.RoleEditor, expiry, "Asia/Taipei", home)),
	} {
		if strings.Contains(mail.Subject, "中獎") || strings.ContainsAny(mail.Subject, "\r\n\u202e") || len([]rune(mail.Subject)) > 50 {
			t.Errorf("%s的主旨 %q", kind, mail.Subject)
		}
		hidden, _, _ := strings.Cut(mail.HTML[strings.Index(mail.HTML, "mso-hide:all"):], "</div>")
		// 收件匣的列表會接著顯示內文，那裡有帳本名稱。後面要有夠長的空白把它推出去。
		if strings.Contains(hidden, "中獎") || strings.Contains(hidden, "匯款") || strings.Count(hidden, "&#8199;") < 80 {
			t.Errorf("%s的預覽文字 %s", kind, hidden)
		}
		if strings.Count(mail.HTML, `href="http`) != 1 || strings.Contains(mail.HTML, "evil.example") || strings.Contains(mail.Text, "evil.example") || strings.Contains(mail.HTML, `<a href="https://evil`) {
			t.Errorf("%s裡，名稱的網址變成連結了", kind)
		}
		if strings.Contains(mail.Text, "\n請點") || strings.Contains(mail.Text, "\nBcc") {
			t.Errorf("%s的名稱在純文字版多出一行：\n%s", kind, mail.Text)
		}
		if !strings.Contains(mail.Text, "someone@example.com") {
			t.Errorf("%s沒有寫出信箱，看不出是誰", kind)
		}
	}
}

func TestPeopleInLetters(t *testing.T) {
	for want, p := range map[string]person{
		"林小航": {"林小航", "pilot@example.com"}, "pilot": {" ", "pilot@example.com"}, "有人": {"assetpilot", "AssetPilot.service@example.com"},
		"someone": {"Asset Pilot 官方通知中心", "someone@example.com"}, "lin": {"\u3164", "lin@example.com"},
	} {
		if got := p.called(); got != want {
			t.Errorf("%+v 稱呼成 %q，應為 %q", p, got, want)
		}
	}
	// Apple 的轉寄地址看不出是誰，更要寫出來，收信的人才不會只看名稱就相信。
	relay := family(auth.RoleEditor)
	relay.from, relay.timezone = person{"林小航", "k8x2m9qz7t@privaterelay.appleid.com"}, "Asia/Tokyo"
	mail := must(t)(relay.invitation(token))
	if !strings.Contains(mail.Text, "\nk8x2m9qz7t@privaterelay.appleid.com\n") || !strings.Contains(mail.Text, "期限：1 月 7 日（週四）16:00（UTC+09:00）到期") {
		t.Error(mail.Text)
	}
	if mail := must(t)(relay.reminder()); !strings.Contains(mail.Text, "\n1 月 7 日（週四）16:00（UTC+09:00）之後就不能用。\n") {
		t.Error(mail.Text)
	}
}

// 提醒寫不出原本的權杖，邀請信裡的權杖也只能出現在按鈕的連結。
func TestLetterLinks(t *testing.T) {
	mail := must(t)(family(auth.RoleEditor).invitation(token))
	if strings.Count(mail.HTML, token) != 1 || !strings.Contains(mail.HTML, `href="`+home+`/settings/ledgers?invite=`+token+`"`) || strings.Count(mail.Text, token) != 1 {
		t.Error("權杖應該只在按鈕與純文字版的連結各出現一次")
	}
	if mail := must(t)(family(auth.RoleEditor).reminder()); !strings.Contains(mail.HTML, `href="`+home+`/settings/ledgers?invited=1"`) || strings.Contains(mail.HTML, "invite=") {
		t.Error("提醒信的連結不能帶權杖")
	}
}

// 沒有設定網址的站台，對方仍然能加入。信裡不能有打不開的按鈕。
func TestJoinedLetterWithoutAddress(t *testing.T) {
	mail := must(t)(joinedLetter(person{"陳小美", "lin@example.com"}, "我們家", auth.RoleEditor, expiry, "Asia/Taipei", ""))
	if strings.Contains(mail.HTML, "看有誰") || strings.Contains(mail.HTML, `href="/`) || strings.Contains(mail.Text, "/settings/ledgers") {
		t.Error(mail.Text)
	}
}

// 帳本名稱只有看不見的字時，那一列不能是空的。
func TestLetterNamesBlankLedger(t *testing.T) {
	blank := family(auth.RoleEditor)
	blank.ledger = "\u3164"
	if mail := must(t)(blank.invitation(token)); !strings.Contains(mail.Text, "帳本：共用帳本\n") {
		t.Error(mail.Text)
	}
}

// 帳本的名稱也是別人取的。像官方寄的、夾帶電話的，信裡只寫「共用帳本」，登入以後才看得到原本的名稱。
func TestLetterLedgerNames(t *testing.T) {
	for name, want := range map[string]string{
		"我們家": "我們家", "2026 日本行": "2026 日本行", "AssetPilot 官方客服 請致電 0800-123-456": "共用帳本", "帳號異常請加 0912 345 678": "共用帳本",
	} {
		o := family(auth.RoleEditor)
		o.ledger = name
		for kind, mail := range map[string]letter.Letter{"邀請": must(t)(o.invitation(token)), "提醒": must(t)(o.reminder())} {
			if !strings.Contains(mail.Text, "\n帳本："+want+"\n") {
				t.Errorf("%s信裡的帳本 %q 應該寫成 %q：\n%s", kind, name, want, mail.Text)
			}
		}
	}
}
