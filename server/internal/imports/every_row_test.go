package imports

import (
	"fmt"
	"maps"
	"math/rand/v2"
	"slices"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// trickyLedger 寫入一本刻意難配對的帳：同一天同金額的轉帳、三個帳戶互轉、來回轉帳、跨幣別還款、
// 消費與手續費、同名的上下層分類、停用的帳戶與信用卡，以及完全相同的好幾筆。回傳每一件事有哪幾筆。
func trickyLedger(v trip, r *rand.Rand, user string) (events [][]string) {
	v.t.Helper()
	testdb.User(v.t, v.s, user)
	exec := func(sql string, args ...any) { v.t.Helper(); testdb.Exec(v.t, v.s, sql, args...) }
	exec(`INSERT INTO accounts (id, user_id, name, currency, category, account_type, is_active) VALUES
		($1 || 'a', $1, '甲', 'TWD', 'bank', '銀行', 1), ($1 || 'b', $1, '乙', 'TWD', 'bank', '銀行', 0),
		($1 || 'c', $1, '丙', 'TWD', 'cash', '現金', 1), ($1 || 'u', $1, '美元卡', 'USD', 'credit_card', '信用卡', 0)`, user)
	exec(`INSERT INTO categories (id, user_id, name, type, parent_id) VALUES ($1 || 'k1', $1, '其他', 'expense', ''), ($1 || 'k2', $1, '其他', 'expense', $1 || 'k1'),
		($1 || 'k3', $1, '餐飲', 'expense', ''), ($1 || 'k4', $1, '其他', 'expense', $1 || 'k3'), ($1 || 'k5', $1, '其他', 'income', '')`, user)
	n := 0
	add := func(id, kind, date string, twd, original float64, currency, rate, category, account, to, linked, note string, fee int) {
		if category != "" {
			category = user + category
		}
		if to != "" {
			to = user + to
		}
		exec(`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, transfer_to_account_id, linked_id, note, is_fx_fee, tags, created_at, updated_at)
			VALUES ($1, $2, $3, $4, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, '[]', $15, 5)`,
			id, user, kind, twd, original, currency, rate, date, category, user+account, to, linked, note, fee, r.IntN(3))
	}
	accounts := []string{"a", "b", "c"}
	for range 6 + r.IntN(14) {
		date, note, amount := pick(r, "2026-01-01", "2026-01-02"), pick(r, "", "", "x"), pick(r, 100.0, 100, 100, 5, 50.5)
		i := r.IntN(3)
		from, to := accounts[i], accounts[(i+1+r.IntN(2))%3]
		for range pick(r, 1, 1, 2) {
			n++
			o, p := fmt.Sprint(user, "-", n, "o"), fmt.Sprint(user, "-", n, "p")
			switch r.IntN(6) {
			case 0, 1, 2:
				add(o, "transfer_out", date, amount, amount, "TWD", "1", "", from, to, p, note, 0)
				add(p, "transfer_in", date, amount, amount, "TWD", "1", "", to, from, o, pick(r, note, note, "y"), 0)
			case 3: // 台幣銀行還美元卡，兩筆的台幣差幾分
				usd := pick(r, 3.13, 100.31)
				add(o, "transfer_out", date, usd*32+pick(r, 0.0, 0.08), 0, "TWD", "1", "", from, "u", p, note, 0)
				add(p, "transfer_in", date, usd*32, usd, "USD", "32", "", "u", from, o, note, 0)
			case 4:
				usd, category := pick(r, 10.0, 20), pick(r, "k1", "k2", "k4", "")
				add(o, "expense", date, usd*32, usd, "USD", "32", category, pick(r, "u", "a"), "", p, note, 0)
				exec(`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, transfer_to_account_id, linked_id, note, is_fx_fee, tags, created_at, updated_at)
					SELECT $1, user_id, 'expense', $2, $2, $2, 'TWD', '1', date, category_id, account_id, '', id, '國外刷卡手續費', 1, '[]', created_at, 5 FROM transactions WHERE id = $3`, p, pick(r, 5.0, 5, 6), o)
			default:
				kind := pick(r, "expense", "expense", "income")
				add(o, kind, date, amount, amount, "TWD", "1", map[bool]string{true: "k5", false: pick(r, "k1", "k2", "k3", "k4", "")}[kind == "income"], from, "", "", note, 0)
				p = ""
			}
			event := []string{o}
			if p != "" {
				event = append(event, p)
			}
			events = append(events, event)
		}
	}
	return events
}

// exportedRows 是網頁匯出再讀進來的每一列。
func (v trip) exportedRows(user string) []map[string]string {
	v.t.Helper()
	w := v.a.Do(user, "GET", "/api/transactions/export", "")
	if w.Code != 200 {
		v.t.Fatal(w.Code, w.Body)
	}
	return webRows(w.Body.String())
}

func (v trip) importRows(user string, rows []map[string]string) (imported int) {
	v.t.Helper()
	if len(rows) == 0 {
		return 0
	}
	got := send(v.t, newDeps(v.s), "transactions", user, fileBody(v.t, rows...))
	if got.Status != 200 || len(got.Body["errors"].([]any)) > 0 {
		v.t.Fatalf("匯入失敗：%v", got)
	}
	return int(got.Body["imported"].(float64))
}

func countRows(rows []map[string]string) map[string]int {
	out := map[string]int{}
	for _, row := range rows {
		out[fmt.Sprint(row)]++
	}
	return out
}

func removeRows(v trip, ids []string) {
	v.t.Helper()
	testdb.Exec(v.t, v.s, "UPDATE transactions SET linked_id = '' WHERE linked_id = ANY($1)", ids)
	testdb.Exec(v.t, v.s, "DELETE FROM transactions WHERE id = ANY($1)", ids)
}

// 各種「帳本已經有一部分」的情況，匯入完整的檔案之後，內容、餘額與連結都要和匯出時一樣，再匯入是 0 筆。
func TestEveryRowPartialLedger(t *testing.T) {
	for _, way := range []string{"刪掉幾件事", "刪掉任意幾筆", "什麼都沒刪", "檔案打亂"} {
		t.Run(way, func(t *testing.T) {
			t.Parallel()
			v := newTrip(t, testdb.New(t))
			r := rand.New(rand.NewPCG(63, uint64(len(way))))
			failed := 0
			for n := range 120 {
				user := fmt.Sprint("p", n)
				events := trickyLedger(v, r, user)
				rows, facts := v.exportedRows(user), v.facts(user)
				var gone []string
				for _, event := range events {
					switch {
					case way == "什麼都沒刪" || r.IntN(2) == 0:
					case way == "刪掉任意幾筆":
						// 轉帳任一半（以前只匯入過一半），或只刪手續費。刪消費時畫面會一起刪手續費，不會只留下手續費。
						i := r.IntN(len(event))
						if len(event) == 2 && testdb.One[int](t, v.s, "SELECT is_fx_fee FROM transactions WHERE id = $1", event[1]) == 1 {
							i = 1
						}
						gone = append(gone, event[i])
					default:
						gone = append(gone, event...)
					}
				}
				removeRows(v, gone)
				if way == "檔案打亂" {
					r.Shuffle(len(rows), func(i, j int) { rows[i], rows[j] = rows[j], rows[i] })
				}
				before := storedRows(v, user)
				imported := v.importRows(user, rows)
				after := storedRows(v, user)
				problems := brokenRules(before, after)
				if want := countRows(rows); !maps.Equal(want, countRows(v.exportedRows(user))) {
					problems = append(problems, fmt.Sprintf("匯入 %d 筆，應補 %d 筆，內容和匯出時不同", imported, len(gone)))
				}
				// 備註的配對在內容相同時分不出來，不比對。
				notes := func(line string) bool { return len(line) > 6 && line[:6] == "備註" }
				a, b := slices.DeleteFunc(slices.Clone(facts), notes), slices.DeleteFunc(v.facts(user), notes)
				if way == "刪掉任意幾筆" { // 帳本裡兩個都沒有連結的一半，見 TestEveryRowBothHalvesUnlinked
					linked := func(line string) bool { return len(line) > 6 && (line[:6] == "轉帳" || line[:6] == "沒有") }
					a, b = slices.DeleteFunc(a, linked), slices.DeleteFunc(b, linked)
				}
				if !slices.Equal(a, b) {
					problems = append(problems, "少了 "+missing(a, b)+"\n多了 "+missing(b, a))
				}
				if again := v.importRows(user, rows); again != 0 || !maps.Equal(after, storedRows(v, user)) {
					problems = append(problems, fmt.Sprintf("再匯入一次多出 %d 筆，或改了帳本", again))
				}
				if len(problems) > 0 {
					if failed++; failed <= 3 {
						t.Errorf("第 %d 本（刪了 %d 筆）：\n%s", n, len(gone), firstLines(problems))
					}
				}
			}
			t.Logf("120 本裡有 %d 本不同", failed)
		})
	}
}
