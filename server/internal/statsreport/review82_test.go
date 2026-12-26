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

// 使用者已經換日、共用帳本還在前一天時，等帳本也換日才寄，不然會提早一整期。每一期仍然剛好一封。
func TestReview82SharedLetterWaitsForLedgerDay(t *testing.T) {
	for _, c := range []struct {
		name, user, ledger, freq string
		day, minutes             int    // 排定的日期與時間
		from                     string // 開始檢查的時間，之後每分鐘一次，共兩天
		want                     []string
		sent                     string // 第一封寄出的時間，最多晚十分鐘
	}{
		{"東京的人、台北的帳本，月報", "Asia/Tokyo", "Asia/Taipei", "monthly", 1, 30, "2026-11-30T15:00:00Z", []string{"2026 年 11 月"}, "2026-11-30T16:00:00Z"},
		{"東京的人、台北的帳本，日報", "Asia/Tokyo", "Asia/Taipei", "daily", 1, 30, "2026-11-30T15:00:00Z", []string{"11/30", "12/1"}, "2026-11-30T16:00:00Z"},
		{"台北的人、洛杉磯的帳本", "Asia/Taipei", "America/Los_Angeles", "monthly", 1, 540, "2026-11-30T16:00:00Z", []string{"2026 年 11 月"}, "2026-12-01T08:00:00Z"},
		{"同一天就不用等", "Asia/Tokyo", "Asia/Taipei", "monthly", 1, 540, "2026-11-30T15:00:00Z", []string{"2026 年 11 月"}, "2026-12-01T00:00:00Z"},
		{"帳本比較早換日", "America/New_York", "Asia/Taipei", "daily", 1, 540, "2026-12-01T05:00:00Z", []string{"11/30", "12/1"}, "2026-12-01T14:00:00Z"},
		{"差了超過一天，等不到就照常寄", "Pacific/Kiritimati", "Pacific/Pago_Pago", "daily", 1, 540, "2026-11-30T10:00:00Z", []string{"11/29", "11/30"}, "2026-11-30T19:00:00Z"},
	} {
		t.Run(c.name, func(t *testing.T) {
			db := testdb.New(t)
			users(t, db)
			s := open(t, db, nil)
			shared(t, db)
			schedule(t, db, "x", "u1", c.freq)
			testdb.Exec(t, db, "UPDATE users SET timezone = $1 WHERE id = 'u1'", c.user)
			testdb.Exec(t, db, "UPDATE financial_ledgers SET timezone = $1 WHERE id = 'team'", c.ledger)
			from, err := time.Parse(time.RFC3339, c.from)
			if err != nil {
				t.Fatal(err)
			}
			testdb.Exec(t, db, "UPDATE report_schedules SET ledger_id = 'team', day_of_month = $1, hour = $2, minute = $3, last_run = $4", c.day, c.minutes/60, c.minutes%60, from.Add(-time.Hour).UnixMilli())
			s.ms.Store(from.UnixMilli())
			var got []string
			var first time.Time
			for range 48 * 60 {
				if err := s.service().RunAll(t.Context()); err != nil {
					t.Fatal(err)
				}
				for _, l := range s.sent() {
					if len(got) == 0 {
						first = time.UnixMilli(s.ms.Load())
					}
					got = append(got, l.Subject)
				}
				s.ms.Add(time.Minute.Milliseconds())
			}
			if len(got) != len(c.want) {
				t.Fatalf("寄出 %q，應為 %q", got, c.want)
			}
			for i, w := range c.want {
				if !strings.HasPrefix(got[i], w) {
					t.Errorf("第 %d 封是 %s，應為 %s", i+1, got[i], w)
				}
			}
			sent, err := time.Parse(time.RFC3339, c.sent)
			if late := first.Sub(sent); err != nil || late < 0 || late > 10*time.Minute {
				t.Errorf("第一封在 %s 寄出，應為 %s", first.UTC(), c.sent)
			}
		})
	}
}
