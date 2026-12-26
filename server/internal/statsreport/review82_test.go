package statsreport_test

import (
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/statsreport"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func (s *site) letter(owner, freq string) string {
	s.t.Helper()
	mail, err := s.service().Build(s.t.Context(), owner, freq, "Asia/Taipei", statsreport.Reader{Name: "小航"}, time.UnixMilli(start))
	if err != nil {
		s.t.Fatal(err)
	}
	return mail.Text
}

func (s *site) has(text string, want, never []string) {
	s.t.Helper()
	for _, w := range want {
		if !strings.Contains(text, w) {
			s.t.Errorf("沒有「%s」\n%s", w, text)
		}
	}
	for _, w := range never {
		if strings.Contains(text, w) {
			s.t.Errorf("不該有「%s」\n%s", w, text)
		}
	}
}

func spend(t *testing.T, db *store.Store, id, owner, kind string, amount int, date string) {
	t.Helper()
	testdb.Exec(t, db, `INSERT INTO transactions (id, user_id, type, amount, date, note, exclude_from_stats, created_at) VALUES ($1, $2, $3, $4, $5, $1, 0, 1)`, id, owner, kind, amount, date)
}

// 審查 82：日報的清單和筆數都只算收支。轉帳不能佔掉位置，只有轉帳的日子也不能說沒有紀錄。
func TestReview82DailyIgnoresTransfers(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	for i := range 9 {
		spend(t, db, fmt.Sprintf("午餐%d", i), "u1", "expense", 10, "2026-12-22")
	}
	for _, owner := range []string{"u1", "u2"} {
		for i := range 4 {
			spend(t, db, fmt.Sprintf("%s轉出%d", owner, i), owner, "transfer_out", 500, "2026-12-22")
			spend(t, db, fmt.Sprintf("%s轉入%d", owner, i), owner, "transfer_in", 500, "2026-12-22")
		}
	}
	text := s.letter("u1", "daily")
	s.has(text, []string{"昨天花了 NT$90", "還有 1 筆，"}, []string{"轉出", "轉入"})
	if n := strings.Count(text, "・午餐"); n != 8 {
		t.Errorf("列出 %d 筆，應為 8", n)
	}
	for _, freq := range []string{"daily", "weekly"} {
		s.has(s.letter("u2", freq), []string{"沒有"}, []string{"沒有新的紀錄", "沒有紀錄", "沒有留下紀錄", "轉出"})
	}
}

// 沒有股價的股票不算進市值與損益，和儀表板相同，否則會變成賠光。
func TestReview82UnpricedStocks(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	testdb.Exec(t, db, `INSERT INTO stocks (id, user_id, symbol, name, market, currency, current_price) VALUES
		('a', 'u1', '2330', 'x', 'TW', 'TWD', 0), ('b', 'u1', '0050', 'y', 'TW', 'TWD', 110), ('c', 'u2', '2330', 'x', 'TW', 'TWD', NULL)`)
	testdb.Exec(t, db, `INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price) VALUES
		('a', 'u1', 'a', '2026-01-02', 'buy', 1000, 500), ('b', 'u1', 'b', '2026-01-02', 'buy', 1000, 100), ('c', 'u2', 'c', '2026-01-02', 'buy', 1000, 500)`)
	const note = "1 檔還沒有股價，沒有算進來。"
	s.has(s.letter("u1", "monthly"), []string{"股票市值（1 檔） NT$110,000", "投入成本 NT$100,000", "帳面損益 +10,000（▲ 10.00%）", note}, nil)
	s.has(s.letter("u2", "daily"), []string{"【現在的資產】\n" + note}, []string{"股票市值", "帳面損益"})
	mail, err := s.service().Build(t.Context(), "u2", "daily", "Asia/Taipei", statsreport.Reader{Name: "小航"}, time.UnixMilli(start))
	if err != nil || !strings.Contains(mail.HTML, ">"+note+"</p>") {
		t.Errorf("HTML 沒有寫出沒有股價的檔數（%v）", err)
	}
}

// 這個月的數字和首頁一樣包含日期在後面的紀錄，所以不能說是到目前為止，也不能說已經用掉。
func TestReview82MonthIncludesLaterDates(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	spend(t, db, "午餐", "u1", "expense", 200, "2026-12-05")
	spend(t, db, "房租", "u1", "expense", 3800, "2026-12-31")
	testdb.Exec(t, db, `INSERT INTO budgets (id, user_id, category_id, year_month, amount) VALUES ('b', 'u1', NULL, '2026-12', 10000)`)
	for _, freq := range []string{"daily", "weekly"} {
		s.has(s.letter("u1", freq), []string{"【12 月的收支】\n支出 −4,000", "總預算 NT$10,000，支出佔 40%，還有 NT$6,000"}, []string{"到目前", "用了"})
	}
}

// 開始記帳以前的日子不是沒有花錢。
func TestReview82QuietDaysStartWithFirstRecord(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	spend(t, db, "早餐", "u1", "expense", 50, "2026-11-26")
	spend(t, db, "午餐", "u1", "expense", 50, "2026-11-28")
	mail, err := s.service().Build(t.Context(), "u1", "monthly", "Asia/Taipei", statsreport.Reader{Name: "小航"}, time.UnixMilli(start))
	if err != nil {
		t.Fatal(err)
	}
	s.has(mail.Text, []string{"・3 天：沒有任何支出。"}, []string{"28 天"}) // 27、29、30 日
	s.has(mail.HTML, []string{"有 3 天沒有任何支出。"}, nil)
}

// 一個日期壞掉的目標不能讓整封信寄不出去。
func TestReview82BrokenGoalIsSkipped(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	testdb.Exec(t, db, `INSERT INTO accounts (id, user_id, name, initial_balance, currency) VALUES ('a', 'u1', '存款', 300, 'TWD')`)
	testdb.Exec(t, db, `INSERT INTO savings_goals (id, user_id, name, target_amount, target_date, start_date, account_id, created_at, updated_at) VALUES
		('壞1', 'u1', '壞的期限', 1000, '2027/06/30', '2026-11-01', 'a', 1, 1), ('壞2', 'u1', '壞的起算', 1000, '2027-06-30', '', 'a', 2, 2),
		('好', 'u1', '旅行', 1000, '2027-06-30', '2026-11-01', 'a', 3, 3)`)
	for _, freq := range []string{"weekly", "monthly"} {
		s.has(s.letter("u1", freq), []string{"・旅行 30%：已經有 NT$300，還差 NT$700。"}, []string{"壞的"})
	}
	for _, id := range []string{"壞1", "壞2"} {
		if !strings.Contains(s.logs.String(), "goal="+id) && !strings.Contains(s.logs.String(), `goal="`+id) {
			t.Errorf("紀錄裡沒有 %s：%s", id, s.logs.String())
		}
	}
}

// 個人帳本用使用者自己的時區。資料庫裡個人帳本的時區一律是台北，不能拿來用。
func TestReview82PersonalLetterUsesOwnZone(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	testdb.Exec(t, db, "UPDATE users SET timezone = 'America/New_York' WHERE id = 'u1'")
	schedule(t, db, "d", "u1", "daily")
	schedule(t, db, "m", "u1", "monthly")
	for _, c := range []struct{ id, at, subject, hello string }{
		{"d", "2026-12-23T14:00:00Z", "12/22（二）", "u1，早安"},    // 當地 23 日 09:00，台北 22:00
		{"d", "2026-12-24T01:00:00Z", "12/22（二）", "u1，晚安"},    // 當地 23 日 20:00，台北已經是 24 日
		{"m", "2027-01-01T01:00:00Z", "2026 年 11 月", "u1，晚安"}, // 當地 12 月 31 日，台北已經是 1 月
	} {
		at, err := time.Parse(time.RFC3339, c.at)
		if err != nil {
			t.Fatal(err)
		}
		s.ms.Store(at.UnixMilli())
		if r, err := s.service().RunNow(t.Context(), c.id, "測試"); err != nil || r.Status != "completed" {
			t.Fatalf("%+v %v", r, err)
		}
		if l := s.sent(); len(l) != 1 || !strings.HasPrefix(l[0].Subject, c.subject) || !strings.HasPrefix(l[0].Text, c.hello) {
			t.Errorf("%s 寄出 %.200v", c.at, l)
		}
	}
}

// 共用帳本的信也照收件人的日期，和排程、last_run、月報的領取相同。帳本在哪個時區、有沒有調整夏令時間，每一期都剛好一封。
func TestReview82SharedLetterOncePerPeriod(t *testing.T) {
	const taipei, tokyo, newYork, losAngeles = "Asia/Taipei", "Asia/Tokyo", "America/New_York", "America/Los_Angeles"
	for _, c := range []struct {
		name, user, ledger, freq string
		day, minutes             int    // 排定的日期（0 是每月最後一天）與時間
		from                     string // 開始檢查的時間，之後每半小時一次
		days                     int
		hello                    string
		want                     []string
		sent                     string // 第一封寄出的時間
	}{
		{"東京的人、台北的帳本，月報", tokyo, taipei, "monthly", 1, 30, "2026-11-30T15:00:00Z", 33, "晚安", []string{"2026 年 11 月", "2026 年 12 月"}, "2026-11-30T15:30:00Z"},
		{"東京的人、台北的帳本，日報", tokyo, taipei, "daily", 1, 30, "2026-11-30T15:00:00Z", 3, "晚安", []string{"11/30", "12/1", "12/2"}, "2026-11-30T15:30:00Z"},
		{"台北的人、洛杉磯的帳本，月報", taipei, losAngeles, "monthly", 1, 540, "2026-11-30T16:00:00Z", 33, "早安", []string{"2026 年 11 月", "2026 年 12 月"}, "2026-12-01T01:00:00Z"},
		{"台北的人、洛杉磯的帳本，週報", taipei, losAngeles, "weekly", 1, 540, "2026-11-30T16:00:00Z", 14, "早安", []string{"11/25－12/1", "12/2－12/8"}, "2026-12-02T01:00:00Z"},
		{"洛杉磯的人、台北的帳本，月底寄", losAngeles, taipei, "monthly", 0, 510, "2026-09-29T12:00:00Z", 185, "早安",
			[]string{"2026 年 8 月", "2026 年 9 月", "2026 年 10 月", "2026 年 11 月", "2026 年 12 月", "2027 年 1 月", "2027 年 2 月"}, "2026-09-30T15:30:00Z"},
		{"紐約的人、台北的帳本，冬令時間開始", newYork, taipei, "daily", 1, 690, "2026-10-30T12:00:00Z", 5, "午安", []string{"10/29", "10/30", "10/31", "11/1", "11/2"}, "2026-10-30T15:30:00Z"},
		{"紐約的人、台北的帳本，夏令時間開始", newYork, taipei, "daily", 1, 690, "2027-03-12T12:00:00Z", 5, "午安", []string{"3/11", "3/12", "3/13", "3/14", "3/15"}, "2027-03-12T16:30:00Z"},
		{"帳本那天沒有午夜", taipei, "America/Santiago", "daily", 1, 540, "2026-09-04T00:00:00Z", 5, "早安", []string{"9/3", "9/4", "9/5", "9/6", "9/7"}, "2026-09-04T01:00:00Z"},
		{"自己那天沒有午夜", "America/Santiago", taipei, "daily", 1, 0, "2026-09-05T04:00:00Z", 4, "晚安", []string{"9/4", "9/5", "9/6", "9/7", "9/8"}, "2026-09-05T04:00:00Z"},
		{"差了超過一天", "Pacific/Kiritimati", "Pacific/Pago_Pago", "daily", 1, 540, "2026-11-30T10:00:00Z", 2, "早安", []string{"11/30", "12/1"}, "2026-11-30T19:00:00Z"},
	} {
		t.Run(c.name, func(t *testing.T) {
			s, from := sharedSchedule(t, c.user, c.ledger, c.freq, c.day, c.minutes, c.from)
			got, first := s.watch(from, c.days)
			if len(got) != len(c.want) {
				t.Fatalf("寄出 %d 封，應為 %q：%q", len(got), c.want, subjects(got))
			}
			for i, w := range c.want {
				after, ok := strings.CutPrefix(got[i].Subject, w) // 後面不能還有數字，12/1 不是 12/10
				if !ok || strings.ContainsAny(after[:1], "0123456789") || !strings.HasPrefix(got[i].Text, "u1，"+c.hello) {
					t.Errorf("第 %d 封是 %s，%.20q，應為 %s，%s", i+1, got[i].Subject, got[i].Text, w, c.hello)
				}
			}
			if at := first.UTC().Format(time.RFC3339); at != c.sent {
				t.Errorf("第一封在 %s 寄出，應為 %s", at, c.sent)
			}
		})
	}
}

// 管理員在帳本換日以前手動寄月報，寄的也要是剛結束的那個月。寄錯月份又領走這個月，正確的那一封就再也寄不出去。
func TestReview82RunNowBeforeLedgerDay(t *testing.T) {
	s, now := sharedSchedule(t, "Asia/Taipei", "America/Los_Angeles", "monthly", 1, 540, "2027-01-01T00:30:00Z") // 台北 1 日 08:30，洛杉磯還在 12 月
	if r, err := s.service().RunNow(t.Context(), "x", "管理員手動"); err != nil || r.Status != "completed" {
		t.Fatalf("%+v %v", r, err)
	}
	if l := subjects(s.sent()); len(l) != 1 || !strings.HasPrefix(l[0], "2026 年 12 月的") {
		t.Errorf("手動寄出 %q", l)
	}
	if l, _ := s.watch(now, 32); len(l) != 1 || !strings.HasPrefix(l[0].Subject, "2027 年 1 月的") {
		t.Errorf("之後自動寄出 %q", subjects(l))
	}
}

// sharedSchedule 準備 u1 在共用帳本的一個排程，時鐘停在 from。
func sharedSchedule(t *testing.T, user, ledger, freq string, day, minutes int, from string) (*site, time.Time) {
	t.Helper()
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	shared(t, db)
	schedule(t, db, "x", "u1", freq)
	now, err := time.Parse(time.RFC3339, from)
	if err != nil {
		t.Fatal(err)
	}
	testdb.Exec(t, db, "UPDATE users SET timezone = $1 WHERE id = 'u1'", user)
	testdb.Exec(t, db, "UPDATE financial_ledgers SET timezone = $1 WHERE id = 'team'", ledger)
	testdb.Exec(t, db, "UPDATE report_schedules SET ledger_id = 'team', day_of_month = $1, hour = $2, minute = $3, last_run = $4", day, minutes/60, minutes%60, now.AddDate(0, 0, -2).UnixMilli())
	s.ms.Store(now.UnixMilli())
	return s, now
}

func subjects(letters []letter) (out []string) {
	for _, l := range letters {
		out = append(out, l.Subject)
	}
	return out
}

// watch 從 from 起每半小時檢查一次，共 days 天，回傳寄出的信與第一封的時間。
func (s *site) watch(from time.Time, days int) (got []letter, first time.Time) {
	s.t.Helper()
	for i := range days * 48 {
		now := from.Add(time.Duration(i) * 30 * time.Minute)
		s.ms.Store(now.UnixMilli())
		if err := s.service().RunAll(s.t.Context()); err != nil {
			s.t.Fatal(err)
		}
		if l := s.sent(); len(l) > 0 {
			if got == nil {
				first = now
			}
			got = append(got, l...)
		}
	}
	return got, first
}

// 前一期只記了後面幾天時不能比，否則剛開始用的人一定會看到「多花了」。前一期第一天就有紀錄才比。
func TestReview82NoComparisonBeforeFirstRecord(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	for i, d := range []string{"2026-10-02", "2026-11-05", "2026-11-06"} {
		spend(t, db, fmt.Sprint("月", i), "u1", "expense", 1000*(i+1), d)
	}
	for i, d := range []string{"2026-12-10", "2026-12-20", "2026-12-21"} {
		spend(t, db, fmt.Sprint("週", i), "u2", "expense", 1000*(i+1), d)
	}
	for owner, freq := range map[string]string{"u1": "monthly", "u2": "weekly"} {
		s.has(s.letter(owner, freq), []string{"花了 NT$5,000"}, []string{"↑", "比 10 月", "比前 7 天"})
	}
	spend(t, db, "月初", "u1", "expense", 10, "2026-10-01")
	spend(t, db, "週初", "u2", "expense", 10, "2026-12-09")
	s.has(s.letter("u1", "monthly"), []string{"↑ 比 10 月多 NT$3,990"}, nil)
	s.has(s.letter("u2", "weekly"), []string{"↑ 比前 7 天多 NT$3,990"}, nil)
}

// 沒有收支時，下面還有內容才說「整理在下面」。剛建立的共用帳本什麼都沒有。
func TestReview82QuietLetterPromisesOnlyWhatFollows(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	const line = "帳本其他的部分，還是替你整理在下面。"
	check := func(want bool) {
		t.Helper()
		for _, freq := range []string{"daily", "weekly", "monthly"} {
			mail, err := s.service().Build(t.Context(), "u1", freq, "Asia/Taipei", statsreport.Reader{Name: "小航"}, time.UnixMilli(start))
			if err != nil || strings.Contains(mail.HTML, line) != want || strings.Contains(mail.Text, line) != want || strings.Contains(mail.HTML, "<h2") != want {
				t.Errorf("%s（%v）應為 %v\n%s", freq, err, want, mail.Text)
			}
		}
	}
	check(false)
	testdb.Exec(t, db, `INSERT INTO accounts (id, user_id, name, initial_balance, currency) VALUES ('a', 'u1', '現金', 0, 'TWD')`)
	check(true)
}
