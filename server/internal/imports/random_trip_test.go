package imports

import (
	"fmt"
	"math"
	"math/rand/v2"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// randomLedger 寫入一本隨機的帳，刻意讓日期、金額、備註與名稱常常相同。
func randomLedger(t *testing.T, v trip, r *rand.Rand, user string) {
	t.Helper()
	exec := func(sql string, args ...any) { t.Helper(); testdb.Exec(t, v.s, sql, args...) }
	testdb.User(t, v.s, user)
	notes := []string{"", "", "咖啡", "咖啡", "'=1+1", "=1+1", "-5", "'-5", "第一行\n第二行", `他說 "好", 走`, "👨‍👩‍👧", "國外刷卡手續費"}
	accounts := []string{""} // 有些交易沒有帳戶
	for i, name := range []string{"信用卡", "銀行", "現金", "@錢包", "'舊卡"}[:2+r.IntN(4)] {
		id, bank, fee, day := fmt.Sprint(user, "-a", i), "", any(nil), any(nil)
		category, kind := "bank", "銀行"
		if i == 0 || i == 4 {
			category, kind, bank = "credit_card", "信用卡", pick(r, "", user+"-a1", user+"-a1")
			fee, day = pick[any](r, nil, 0, 1.5), pick[any](r, nil, 1, 15, 31)
		}
		exec(`INSERT INTO accounts (id, user_id, name, category, account_type, initial_balance, currency, icon, exclude_from_total, linked_bank_id, overseas_fee_rate, note, created_at, sort_order, is_active, statement_closing_day)
			VALUES ($1, $2, $3, $4, $5, $6, $7, 'fa-wallet', $8, $9, $10, $11, '2026-01-01', $12, $13, $14)`,
			id, user, name, category, kind, pick(r, 0, -12.5, 1000), pick(r, "TWD", "TWD", "USD"), r.IntN(2), bank, fee, pick(r, notes...), r.IntN(3), pick(r, 1, 1, 0), day)
		accounts = append(accounts, id)
	}
	categories := map[string][]string{"income": {""}, "expense": {""}}
	for _, kind := range []string{"income", "expense"} {
		for p, parent := range []string{"餐飲", "交通", "其他"}[:1+r.IntN(3)] {
			id := fmt.Sprint(user, "-", kind, p)
			exec(`INSERT INTO categories (id, user_id, name, type, color, parent_id, sort_order) VALUES ($1, $2, $3, $4, '#112233', '', $5)`, id, user, parent, kind, r.IntN(5))
			categories[kind] = append(categories[kind], id)
			for c, child := range []string{"其他", "餐飲", "午餐"}[:r.IntN(4)] {
				exec(`INSERT INTO categories (id, user_id, name, type, color, parent_id, sort_order) VALUES ($1, $2, $3, $4, '#AABBCC', $5, $6)`, fmt.Sprint(id, "-", c), user, child, kind, id, r.IntN(5))
				categories[kind] = append(categories[kind], fmt.Sprint(id, "-", c))
			}
		}
	}
	exec(`INSERT INTO transaction_tags (id, user_id, name, name_key, is_active, created_at, updated_at) VALUES ($1 || '-t1', $1, '旅行', '旅行', 1, 1, 1), ($1 || '-t2', $1, 'Work', 'work', 1, 1, 1)`, user)
	n := 0
	add := func(id, kind string, amount float64, currency string, original float64, rate, date, category, account, to, linked, note string, fee, excluded int) {
		exec(`INSERT INTO transactions (id, user_id, type, amount, twd_amount, currency, original_amount, fx_rate, date, category_id, account_id, transfer_to_account_id, linked_id, note, is_fx_fee, exclude_from_stats, tags, created_at)
			VALUES ($1, $2, $3, $4, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, '[]', $16)`,
			id, user, kind, amount, currency, original, rate, date, category, account, to, linked, note, fee, excluded, r.IntN(4))
	}
	for range 30 {
		date, note := pick(r, "2026-01-01", "2026-01-02", "2026-02-28"), pick(r, notes...)
		account, amount := pick(r, accounts...), pick(r, 60.0, 60, 100, 12.34)
		kind, from, to := pick(r, "transfer", "foreign", "income", "expense", "expense"), pick(r, accounts[1:]...), pick(r, accounts[1:]...)
		original, excluded, tags := float64(pick(r, 10, 10, 20)), r.IntN(2), []string{"-t1", "-t2"}[:r.IntN(3)]
		category := pick(r, categories[map[bool]string{true: "income", false: "expense"}[kind == "income"]]...)
		for range pick(r, 1, 1, 1, 2, 3) { // 內容完全相同的好幾筆
			n++
			id := fmt.Sprint(user, "-", n)
			switch {
			case kind == "transfer" && from != to:
				add(id+"o", "transfer_out", amount, "TWD", amount, "1", date, "", from, to, id+"i", note, 0, 0)
				add(id+"i", "transfer_in", amount, "TWD", amount, "1", date, "", to, from, id+"o", note, 0, 0)
			case kind == "foreign":
				add(id, "expense", original*32, "USD", original, "32", date, category, account, "", id+"f", note, 0, excluded)
				add(id+"f", "expense", original/2, "TWD", original/2, "1", date, category, account, "", id, "國外刷卡手續費", 1, excluded)
			case kind != "transfer":
				add(id, kind, amount, "TWD", amount, "1", date, category, account, "", "", note, 0, excluded)
				for _, tag := range tags {
					exec("INSERT INTO transaction_tag_links (transaction_id, tag_id, user_id, created_at) VALUES ($1, $2, $3, 1)", id, user+tag, user)
				}
			}
		}
	}
}

// exported 是匯出檔的每一列，排序後才能比較：匯入的交易建立時間都相同，同一天的先後不固定。
// 帳戶的建立與更新時間是匯入的那一刻，不比較。
func (v trip) exported(user, kind string) []string {
	v.t.Helper()
	w := v.a.Do(user, "GET", "/api/"+kind+"/export", "")
	if w.Code != 200 {
		v.t.Fatal(w.Code, w.Body)
	}
	var out []string
	for _, row := range webRows(w.Body.String()) {
		delete(row, "建立時間")
		delete(row, "更新時間")
		out = append(out, text(row))
	}
	slices.Sort(out)
	return out
}

// 匯出檔看不到的部分：每個帳戶的餘額、轉帳的兩端、手續費與原交易。
var ledgerFacts = []string{
	`SELECT concat_ws(' ', '餘額', a.name, trim_scale(a.initial_balance + COALESCE(sum(CASE WHEN t.type IN ('income', 'transfer_in') THEN t.amount ELSE -t.amount END), 0))) FROM accounts a LEFT JOIN transactions t ON t.account_id = a.id AND t.user_id = a.user_id WHERE a.user_id = $1 GROUP BY a.id, a.name, a.initial_balance`,
	`SELECT concat_ws(' ', '轉帳', o.date, trim_scale(o.amount), a.name, b.name) FROM transactions o JOIN transactions i ON i.id = o.linked_id AND i.linked_id = o.id AND i.type = 'transfer_in' JOIN accounts a ON a.id = o.account_id JOIN accounts b ON b.id = i.account_id WHERE o.user_id = $1 AND o.type = 'transfer_out'`,
	`SELECT concat_ws(' ', '備註', o.date, trim_scale(o.amount), a.name, b.name, o.note, i.note) FROM transactions o JOIN transactions i ON i.id = o.linked_id AND i.linked_id = o.id AND i.type = 'transfer_in' JOIN accounts a ON a.id = o.account_id JOIN accounts b ON b.id = i.account_id WHERE o.user_id = $1 AND o.type = 'transfer_out'`,
	`SELECT concat_ws(' ', '手續費', f.date, trim_scale(f.amount), trim_scale(m.original_amount), m.currency, m.is_fx_fee) FROM transactions f JOIN transactions m ON m.id = f.linked_id AND m.linked_id = f.id WHERE f.user_id = $1 AND f.is_fx_fee = 1`,
	`SELECT concat_ws(' ', '沒有連結', count(*)) FROM transactions WHERE user_id = $1 AND (type LIKE 'transfer%' OR is_fx_fee = 1) AND COALESCE(linked_id, '') = ''`,
	`SELECT concat_ws(' ', '分類', c.type, p.name, c.name, t.type, count(*)) FROM transactions t JOIN categories c ON c.id = t.category_id LEFT JOIN categories p ON p.id = c.parent_id WHERE t.user_id = $1 GROUP BY c.type, p.name, c.name, t.type`,
}

func (v trip) facts(user string) (out []string) {
	v.t.Helper()
	for _, q := range ledgerFacts {
		rows, err := v.s.Pool.Query(v.t.Context(), q, user)
		if err != nil {
			v.t.Fatal(err)
		}
		for rows.Next() {
			var line string
			if err := rows.Scan(&line); err != nil {
				v.t.Fatal(err)
			}
			out = append(out, line)
		}
		if rows.Err() != nil {
			v.t.Fatal(rows.Err())
		}
	}
	slices.Sort(out)
	return out
}

// 隨機帳本匯出，匯入空帳本，再匯出：兩份檔案逐列相同，餘額、轉帳與手續費的連結也相同。
// 再匯入一次，以及匯入原本的帳本，都是 0 筆。只匯入一半再匯入全部，結果也要相同。
func TestRandomLedgerRoundTrip(t *testing.T) {
	v := newTrip(t, testdb.New(t))
	kinds := []string{"accounts", "categories", "transactions"}
	r := rand.New(rand.NewPCG(58, 1))
	pairs, fees, repeated := 0, 0, 0
	for n := range 25 {
		from, to, half := fmt.Sprint("from", n), fmt.Sprint("to", n), fmt.Sprint("half", n)
		randomLedger(t, v, r, from)
		testdb.User(t, v.s, to)
		testdb.User(t, v.s, half)
		v.move(from, to, kinds...)
		v.move(from, half, "accounts", "categories")
		rows := webRows(v.a.Do(from, "GET", "/api/transactions/export", "").Body.String())
		// 先匯入一部分，轉帳可能只有一半。手續費比原交易先匯入時會是一般支出，所以留到第二次。
		first := slices.DeleteFunc(slices.Clone(rows[:r.IntN(len(rows))+1]), func(row map[string]string) bool { return row["手續費原交易"] != "" })
		if got := send(t, newDeps(v.s), "transactions", half, text(map[string]any{"rows": first})); got.Status != 200 && len(first) > 0 {
			t.Fatal(got)
		}
		v.move(from, half, "transactions")

		facts := v.facts(from)
		want := map[string][]string{"": facts}
		for _, kind := range kinds {
			want[kind] = v.exported(from, kind)
		}
		for _, user := range []string{to, half} {
			for _, kind := range append([]string{""}, kinds...) {
				var got []string
				if kind == "" {
					got = v.facts(user)
					if user == half { // 同帳戶同金額的兩組轉帳各匯入一半時，分不出哪兩筆備註是一組
						notes := func(line string) bool { return strings.HasPrefix(line, "備註 ") }
						got, want[""] = slices.DeleteFunc(got, notes), slices.DeleteFunc(slices.Clone(facts), notes)
					}
				} else {
					got = v.exported(user, kind)
				}
				if !slices.Equal(got, want[kind]) {
					t.Fatalf("%s 的 %s 不同\n原本　 %s\n匯入後 %s", user, kind, missing(want[kind], got), missing(got, want[kind]))
				}
			}
		}
		for _, user := range []string{to, from} {
			for i, got := range v.move(from, user, kinds...) {
				if got.Body["imported"] != 0.0 || len(got.Body["errors"].([]any)) != 0 {
					t.Fatalf("再把 %s 匯入 %s 得到 %v", kinds[i], user, got.Body)
				}
			}
		}
		if !slices.Equal(v.facts(from), facts) {
			t.Fatalf("匯入原本的帳本之後，%s 變了", from)
		}
		for _, line := range facts {
			pairs += strings.Count(line, "轉帳 ")
			fees += strings.Count(line, "手續費 ")
		}
		repeated += len(want["transactions"]) - len(slices.Compact(slices.Clone(want["transactions"])))
	}
	t.Logf("%d 組轉帳、%d 筆手續費、%d 列內容重複", pairs, fees, repeated)
	if math.Min(float64(pairs), math.Min(float64(fees), float64(repeated))) < 100 {
		t.Error("案例不夠多")
	}
}

// missing 列出只在 a 的列。
func missing(a, b []string) string {
	left := map[string]int{}
	for _, line := range b {
		left[line]++
	}
	var out []string
	for _, line := range a {
		if left[line]--; left[line] < 0 {
			out = append(out, line)
		}
	}
	return strings.Join(out, "\n　　　 ")
}

func pick[T any](r *rand.Rand, list ...T) T { return list[r.IntN(len(list))] }
