package ledger

import (
	"fmt"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/letter"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// 這個檔案寫帳本的三封信：邀請、提醒、對方加入了。說法和站上的卡片相同，文字見 shared/i18n 的 uiLedgers。
//
// 名稱是使用者自己取的，會被拿來冒充或寄廣告，所以：
//
//   - 內文的名稱一定和信箱一起寫，才看得出有沒有冒充。
//   - 別人取的帳本名稱只出現在內文的一列，不放進主旨、預覽文字與標題。
//   - 都先用 letter.Name 整理過。

// person 是信裡的一個人。
type person struct{ name, email string }

func personOf(id auth.Identity) person { return person{id.DisplayName, id.Email} }

// called 是信裡怎麼稱呼這個人：名稱，沒有取或不適合就用信箱 @ 前面的字。
func (p person) called() string {
	account, _, _ := strings.Cut(p.email, "@")
	for _, s := range []string{p.name, account} {
		if name := letter.Name(s, letter.PersonMax); letter.Personal(name) {
			return name
		}
	}
	return "有人"
}

// page 是網站裡的一頁。沒有設定網址時是空字串，信裡就沒有按鈕。
func page(origin, path string) string {
	if origin == "" {
		return ""
	}
	return origin + path
}

// does 是成員能做的事。
func does(role auth.Role) string {
	if role == auth.RoleEditor {
		return "可以記帳和修改"
	}
	return "只能看，不能改"
}

// moment 例如「1 月 7 日（週四）15:00」。不是台北時間才註明。
func moment(at time.Time, timezone string) (string, error) {
	if !usertime.ValidZone(timezone) {
		timezone = usertime.Taipei
	}
	zone, err := usertime.Location(timezone)
	if err != nil {
		return "", err
	}
	at = at.In(zone)
	text := fmt.Sprintf("%d 月 %d 日（週%s）%s", at.Month(), at.Day(), []string{"日", "一", "二", "三", "四", "五", "六"}[at.Weekday()], at.Format("15:04"))
	if timezone != usertime.Taipei {
		text += at.Format("（UTC-07:00）")
	}
	return text, nil
}

// after 把文字接在時間後面。數字後面空一格，括號後面不用。
func after(moment, text string) string { return strings.Replace(moment+" "+text, "） ", "）", 1) }

const (
	justSignIn  = "用上面的信箱登入就看得到邀請，不一定要點信。\n看過再決定，要加入或拒絕都可以。"
	hiddenMail  = "用 Apple 登入時，不要選「隱藏我的電子郵件」，信箱才對得上。"
	seesNothing = "你沒有加入，對方就什麼都看不到。"
)

// offer 是一個邀請要寫進信裡的內容。
type offer struct {
	from      person
	confirmed bool // 證明過 from 的信箱是他本人的
	ledger    string
	to        string // 受邀的信箱
	role      auth.Role
	expiresAt time.Time
	timezone  string // 邀請的人的時區，對方可能還沒有帳號
	origin    string // 網站的網址
}

// bookName 是信裡寫的帳本名稱。它和人的名稱一樣是別人自己取的，像官方或夾帶電話的不寫，對方登入後就看得到。
func bookName(name string) string {
	if name = letter.Name(name, letter.LedgerMax); !letter.Personal(name) {
		return "共用帳本"
	}
	return name
}

func (o offer) facts() []letter.Fact {
	return []letter.Fact{
		{Name: "帳本", Value: bookName(o.ledger)},
		{Name: "你能做什麼", Value: does(o.role)},
		{Name: "登入要用", Value: o.to, Mail: true},
	}
}

// about 是按鈕下面的說明。信裡靠信箱認人，很早以前建立的帳號卻可以填別人的信箱，沒證明過就要說出來。
func (o offer) about(sections ...letter.Section) []letter.Section {
	if o.confirmed {
		return sections
	}
	return append([]letter.Section{{Title: "先問一下對方", Body: "標題下面的信箱，還沒確認過是他本人的。\n加入以前，先用電話或 LINE 問問他。"}}, sections...)
}

// invitation 是邀請信。收信的人可能沒聽過 AssetPilot，也可能不認識邀請他的人。
func (o offer) invitation(token string) (letter.Letter, error) {
	until, err := moment(o.expiresAt, o.timezone)
	if err != nil {
		return letter.Letter{}, err
	}
	name, can := o.from.called(), "加入後，你可以記帳和修改。"
	if o.role != auth.RoleEditor {
		can = "加入後，你只能看，不能新增或修改。"
	}
	return letter.Notice{
		Subject: name + " 邀請你一起記帳｜共用帳本邀請", Preheader: can + after(until, "到期。"),
		Kind: "共用帳本邀請", Title: []string{name, "邀請你一起記帳"}, From: o.from.email, Art: "together",
		Facts:  append(o.facts(), letter.Fact{Name: "期限", Value: after(until, "到期")}),
		Button: "看邀請", Link: o.origin + "/settings/ledgers?invite=" + token, Hint: justSignIn,
		Sections: o.about(
			letter.Section{Title: "第一次用 AssetPilot？", Body: "它是記帳用的網站，可以和家人共用一本帳。\n" + hiddenMail},
			letter.Section{Title: "加入以後", Body: "你看得到這本帳全部的內容，包含以前記的。\n帳本裡的人會看到你的名字和信箱。\n你的個人帳本還是只有你看得到。"},
			letter.Section{Title: "不認識對方？", Body: "不用理這封信，最多再提醒一次就不會再寄。\n" + seesNothing},
		),
		Reason: "有人在 AssetPilot 邀請了這個信箱，所以寄信給你。",
	}.Letter()
}

// reminder 是第 5 天的提醒，每個邀請最多一封。
//
// 資料庫只有權杖的雜湊，寫不出原本的連結，所以用不帶權杖的網址：用受邀的信箱登入就看得到邀請。
func (o offer) reminder() (letter.Letter, error) {
	until, err := moment(o.expiresAt, o.timezone)
	if err != nil {
		return letter.Letter{}, err
	}
	name, day := o.from.called(), strings.SplitAfter(until, "日")[0]
	return letter.Notice{
		Subject: name + " 邀請你一起記帳，" + day + "到期｜共用帳本邀請", Preheader: "你還沒回覆。用這個信箱登入就看得到邀請，要加入或拒絕都可以。",
		Kind: "還沒回覆的邀請", Title: []string{name, "邀請你一起記帳"}, From: o.from.email, Lead: "快到期了，\n" + after(until, "之後就不能用。"), Art: "together",
		Facts:  o.facts(),
		Button: "看邀請", Link: o.origin + "/settings/ledgers?invited=1", Hint: justSignIn,
		Sections: o.about(
			letter.Section{Title: "登入了卻看不到邀請？", Body: "看一下是不是用上面的信箱登入。\n" + hiddenMail},
			letter.Section{Title: "不想加入，或不認識對方？", Body: "不用理這封信，到期就失效，也不會再提醒。\n" + seesNothing},
		),
		Reason: "有人在 AssetPilot 邀請了這個信箱，只提醒這一次。",
	}.Letter()
}

// joinedLetter 告訴邀請的人對方加入了，沒有開通知的人才寄。信箱萬一打錯，這是最早知道的機會。
//
// 帳本名稱是收信的人看過的，可以放進主旨與標題。
func joinedLetter(member person, ledgerName string, role auth.Role, at time.Time, timezone, origin string) (letter.Letter, error) {
	when, err := moment(at, timezone)
	if err != nil {
		return letter.Letter{}, err
	}
	name, joined := member.called(), "加入「"+letter.Name(ledgerName, letter.PersonMax)+"」了"
	return letter.Notice{
		Subject: name + " " + joined + "｜共用帳本通知", Preheader: "對方" + does(role) + "，看得到以前記的帳。",
		Kind: "共用帳本通知", Title: []string{name, joined}, From: member.email, Art: "together",
		Facts:  []letter.Fact{{Name: "對方能做什麼", Value: does(role)}, {Name: "加入時間", Value: when}},
		Button: "看有誰", Link: page(origin, "/settings/ledgers"),
		Sections: []letter.Section{
			{Title: "信箱打錯了，或不認識這個人？", Body: "到「帳本與成員」點對方的名字，選「移除」。\n對方馬上看不到這本帳，記過的帳會留著。"},
		},
		Reason: "你邀請了對方，但是沒有打開通知，所以寄信告訴你。",
	}.Letter()
}
