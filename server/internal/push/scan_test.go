package push

import (
	"fmt"
	"math/rand/v2"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func found(t *testing.T, s *store.Store, user, zone string, now time.Time) []string {
	t.Helper()
	events, err := scan(t.Context(), dbq.New(s.Pool), user, zone, now)
	if err != nil {
		t.Fatal(err)
	}
	out := []string{}
	for _, e := range events {
		out = append(out, e.Category+" "+e.Key)
	}
	slices.Sort(out)
	return out
}

const stock = "INSERT INTO stocks (id, user_id, symbol, name) VALUES ('s', $1, '2330', '台積電')"

func TestDueBills(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	card := func(id, category, kind string, active, day any, spent float64, date string) {
		testdb.Exec(t, s, "INSERT INTO accounts (id, user_id, name, category, account_type, is_active, statement_closing_day) VALUES ($1, 'u1', $1, $2, $3, $4, $5)", id, category, kind, active, day)
		testdb.Exec(t, s, "INSERT INTO transactions (id, user_id, type, amount, original_amount, date, account_id) VALUES ($1, 'u1', 'expense', $2, 0, $3, $1)", id, spent, date)
	}
	card("命中", "credit_card", "信用卡", 1, 22, 8888.888, "2026-11-23") // 這一期的第一天
	card("舊資料", "", "信用卡", 1, 22, 1, "2026-12-22")
	card("別天結帳", "credit_card", "信用卡", 1, 20, 100, "2026-12-01")
	card("銀行", "bank", "銀行", 1, 22, 100, "2026-12-01")
	card("沒有結帳日", "credit_card", "信用卡", 1, nil, 100, "2026-12-01")
	card("停用", "credit_card", "信用卡", 0, 22, 100, "2026-12-01")
	card("上一期", "credit_card", "信用卡", 1, 22, 100, "2026-11-22")
	card("不到一分", "credit_card", "信用卡", 1, 22, 0.004, "2026-12-01")
	card("月底", "credit_card", "信用卡", 1, 31, 100, "2026-02-01")
	if got := found(t, s, "u1", "Asia/Taipei", noon); !slices.Equal(got, []string{"bill_due bill:命中:2026-12-22", "bill_due bill:舊資料:2026-12-22"}) {
		t.Errorf("得到 %q", got)
	}
	// 小月沒有 31 日，改在月底結帳。
	for day, want := range map[int]int{27: 0, 28: 1} {
		if got := found(t, s, "u1", "UTC", time.Date(2026, 2, day, 12, 0, 0, 0, time.UTC)); len(got) != want {
			t.Errorf("2 月 %d 日得到 %q", day, got)
		}
	}
}

func TestScanSkipsDisabled(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	testdb.Exec(t, s, stock, "u1")
	testdb.Exec(t, s, "INSERT INTO stock_dividends (id, user_id, stock_id, amount, date, cash_dividend) VALUES ('d', 'u1', 's', 1, '2026-12-22', 1), ('舊', 'u1', 's', 1, '2026-12-21', 1), ('零', 'u1', 's', 0, '2026-12-22', 0)")
	if got := found(t, s, "u1", "壞掉的時區", noon); !slices.Equal(got, []string{"dividend dividend:d"}) {
		t.Errorf("得到 %q", got)
	}
	if got := found(t, s, "u1", "America/Los_Angeles", noon); !slices.Equal(got, []string{"dividend dividend:舊"}) {
		t.Errorf("以使用者的時區決定今天，得到 %q", got)
	}
	testdb.Exec(t, s, "INSERT INTO user_settings (user_id, push_dividend) VALUES ('u1', 0)")
	if got := found(t, s, "u1", "Asia/Taipei", noon); len(got) != 0 {
		t.Errorf("關閉後不應偵測，得到 %q", got)
	}
}

// 隨機資料同時交給現行 Node 與 Go 偵測，事件和去重用的鍵必須完全相同。
func TestScanMatchesNode(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	rnd := rand.New(rand.NewPCG(20261223, 33))
	pick := func(list ...string) string { return list[rnd.IntN(len(list))] }
	zones := []string{"Asia/Taipei", "America/Los_Angeles", "Pacific/Kiritimati", "", "UTC+8", "壞掉的時區", "UTC"}
	moments := []time.Time{noon, time.Date(2028, 2, 29, 12, 0, 0, 0, time.UTC), time.Date(2026, 12, 31, 20, 0, 0, 0, time.UTC)}
	var batch pgx.Batch
	var users []string
	for u := range 60 {
		id := fmt.Sprintf("u%02d", u)
		zone := zones[u%len(zones)]
		users = append(users, id+"|"+zone)
		batch.Queue("INSERT INTO users (id, email, password_hash, display_name, timezone) VALUES ($1, $1 || '@example.test', 'x', $1, $2)", id, zone)
		if u == 0 {
			batch.Queue(stock, id)
		}
		if u%5 == 0 {
			batch.Queue("INSERT INTO user_settings (user_id, push_bill_due, push_budget_exceeded, push_dividend) VALUES ($1, $2, $3, $4)", id, rnd.IntN(2), rnd.IntN(2), rnd.IntN(2))
		}
		for c, parent := range []string{"", "", "0", "0", "1", "missing"} {
			if parent != "" {
				parent = id + "-c" + parent
			}
			batch.Queue("INSERT INTO categories (id, user_id, name, type, parent_id) VALUES ($1, $2, $1, 'expense', $3)", id+"-c"+strconv.Itoa(c), id, parent)
		}
		for m, at := range moments {
			day := func(back int) string { return at.AddDate(0, 0, 1-rnd.IntN(back)).Format(time.DateOnly) }
			for a := range 4 {
				account := fmt.Sprintf("%s-a%d%d", id, m, a)
				var closing any
				if rnd.IntN(5) > 0 {
					closing = max(1, at.Day()-1+rnd.IntN(3))
				}
				batch.Queue("INSERT INTO accounts (id, user_id, name, category, account_type, is_active, statement_closing_day) VALUES ($1, $2, $1, $3, $4, $5, $6)",
					account, id, pick("credit_card", "credit_card", "", "bank"), pick("信用卡", "信用卡", "銀行", ""), min(1, rnd.IntN(8)), closing)
				for n := range rnd.IntN(4) {
					var original, twd any = float64(rnd.IntN(30000)) / 100, float64(rnd.IntN(30000)) / 100
					if rnd.IntN(4) == 0 {
						original = nil
					}
					batch.Queue(`INSERT INTO transactions (id, user_id, type, amount, original_amount, twd_amount, date, category_id, account_id, exclude_from_stats)
						VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`, fmt.Sprintf("%s-t%d", account, n), id, pick("expense", "expense", "expense", "income"),
						float64(rnd.IntN(3))/1000, original, twd, day(45), pick(id+"-c0", id+"-c1", id+"-c2", id+"-c3", id+"-c4", id+"-c5", ""), account, max(0, rnd.IntN(6)-4))
				}
			}
			for b := range 5 {
				batch.Queue("INSERT INTO budgets (id, user_id, category_id, amount, year_month) VALUES ($1, $2, $3, $4, $5)", fmt.Sprintf("%s-b%d%d", id, m, b), id,
					pick(id+"-c0", id+"-c1", id+"-c2", id+"-c4", id+"-c5", id+"-cmissing", ""), 1+rnd.IntN(400), at.AddDate(0, 0, rnd.IntN(2)).Format("2006-01"))
				batch.Queue("INSERT INTO stock_dividends (id, user_id, stock_id, amount, date, cash_dividend, stock_dividend_shares) VALUES ($1, $2, 's', 0, $3, $4, $5)",
					fmt.Sprintf("%s-d%d%d", id, m, b), id, day(3), rnd.IntN(2), rnd.IntN(2))
			}
		}
	}
	if err := s.Pool.SendBatch(t.Context(), &batch).Close(); err != nil {
		t.Fatal(err)
	}
	for _, at := range moments {
		want := nodeResult[[][]string](t, s, append([]string{"scan", strconv.FormatInt(at.UnixMilli(), 10)}, users...)...)
		kinds := map[string]int{}
		for i, user := range users {
			id, zone, _ := strings.Cut(user, "|")
			got := found(t, s, id, zone, at)
			if !slices.Equal(got, want[i]) {
				t.Fatalf("%s %s\nGo   %q\nNode %q", at, user, got, want[i])
			}
			for _, e := range got {
				kinds[strings.Fields(e)[0]]++
			}
		}
		if kinds[billDue] < 5 || kinds[budgetExceeded] < 5 || kinds[dividend] < 5 {
			t.Errorf("%s 的案例不足：%v", at, kinds)
		}
		t.Logf("%s：%v", at, kinds)
	}
}
