package stocks

import (
	"fmt"
	"math/rand/v2"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 隨機新增賣出、修改與刪除，一半的股票本來就有負持股。三分之二的股票有配股：有些只有股利紀錄，有些已經有買進，只能算一次。
// 測試自己用整數（千分之一股）逐日加總：
// 有一天是負的而且比原本更少就要拒絕，並指出第一個這樣的日子，否則要成功。Go 與 Node 都要和這份答案相同。
func TestHoldingRuleAgainstOwnCount(t *testing.T) {
	t.Parallel()
	const count, rounds = 40, 8
	type lot struct {
		id, date, kind string
		milli          int
	}
	r := rand.New(rand.NewPCG(54, 7))
	days := []string{"2025-12-30", "2025-12-31", "2026-01-02", "2026-01-05", "2026-01-06", "2026-01-07"}
	closing := func(lots []lot, day string) (sum int) {
		for _, v := range lots {
			if v.date <= day {
				sum += map[string]int{"buy": 1, "sell": -1, "only": 1, "booked": 1, "old": 1}[v.kind] * v.milli
			}
		}
		return sum
	}
	worse := func(before, after []lot) (string, int) {
		for _, day := range days {
			if now := closing(after, day); now < 0 && now < closing(before, day) {
				return day, now
			}
		}
		return "", 0
	}
	quantity := func(i int) int {
		if i%3 == 0 { // 美股
			return pick(r, 100, 200, 300, 1, 1500)
		}
		return 1000 * pick(r, 1, 2, 3, 1000)
	}
	books := map[string][]lot{}
	for i := range count {
		var lots []lot
		for n := range 3 + r.IntN(6) {
			v := lot{fmt.Sprintf("h%02d-%d", i, n), pick(r, days...), pick(r, "buy", "sell"), quantity(i)}
			if day, _ := worse(lots, append(slices.Clone(lots), v)); i%2 == 0 && day != "" {
				v.kind = "buy" // 這一半從沒有負持股開始
			}
			lots = append(lots, v)
		}
		// only 只有股利紀錄；booked 有連結的買進；old 是沒有連結的舊版買進。只能從股利頁修改，所以沒有識別碼。
		for range i % 3 {
			lots = append(lots, lot{"", pick(r, days...), pick(r, "only", "only", "booked", "old"), quantity(i)})
		}
		books[fmt.Sprintf("h%02d", i)] = lots
	}
	seed := func(s *store.Store) {
		for i := range count {
			id := fmt.Sprintf("h%02d", i)
			addStock(t, s, "u", id, map[bool]string{true: "US", false: "TW"}[i%3 == 0], "stock")
			for n, v := range books[id] {
				if v.id == "" {
					dividend, shares, linked := fmt.Sprintf("%s-d%d", id, n), float64(v.milli)/1000, ""
					testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares) VALUES ($1, 'u', $2, $3, 0, $4)`, dividend, id, v.date, shares)
					if v.kind == "booked" {
						linked = dividend
					}
					if v.kind != "only" {
						addTrades(t, s, "u", row{id: dividend + "-buy", stock: id, date: v.date, kind: "buy", shares: shares, note: "[SYNTH] 股票股利配發", linked: linked, created: n})
					}
					continue
				}
				addTrades(t, s, "u", row{id: v.id, stock: id, date: v.date, kind: v.kind, shares: float64(v.milli) / 1000, price: 10, created: n})
			}
		}
	}
	// 先記下起始的帳，之後 books 會隨著成功的請求改變。
	start := map[string][]lot{}
	for id, lots := range books {
		start[id] = slices.Clone(lots)
	}
	var requests []nodeRequest
	var want []string
	refused := 0
	for range rounds {
		for i := range count {
			id := fmt.Sprintf("h%02d", i)
			lots := books[id]
			if len(lots) == 0 {
				continue
			}
			at := r.IntN(len(lots))
			next, q, action := slices.Clone(lots), nodeRequest{Path: tradesAPI + "/" + lots[at].id}, "修改"
			switch r.IntN(4) {
			case 0:
				q.Method, action, next = "DELETE", "刪除", slices.Delete(next, at, at+1)
			case 1: // 新增賣出。成功的那一筆之後不再修改，因為識別碼是新的
				v := lot{date: pick(r, days...), kind: "sell", milli: quantity(i)}
				q = nodeRequest{"POST", tradesAPI, fmt.Sprintf(`{"stockId":%q,"date":%q,"type":"sell","shares":%v,"price":10}`, id, v.date, float64(v.milli)/1000)}
				action, next = "此交易", append(next, v)
				if held := closing(lots, v.date); held < v.milli {
					requests, want = append(requests, q), append(want, fmt.Sprintf(`400 {"error":"賣出股數不可超過 %s 當下持有 (%s 股)"}`, v.date, jsText(float64(held)/1000)))
					refused++
					continue
				}
			default:
				v := &next[at]
				v.date, v.kind, v.milli = pick(r, v.date, pick(r, days...)), pick(r, v.kind, v.kind, "buy", "sell"), pick(r, v.milli, quantity(i))
				q.Method, q.Body = "PUT", fmt.Sprintf(`{"date":%q,"type":%q,"shares":%v,"price":10,"note":"改"}`, v.date, v.kind, float64(v.milli)/1000)
			}
			if q.Method != "POST" && lots[at].id == "" {
				continue
			}
			requests = append(requests, q)
			switch day, held := worse(lots, next); {
			case day != "":
				refused++
				text := action + "會造成 " + day + " 持有量為負"
				if q.Method == "POST" {
					text += " (預期 " + jsText(float64(held)/1000) + " 股)"
				}
				want = append(want, `400 {"error":"`+text+`"}`)
			case q.Method == "POST":
				want, books[id] = append(want, "201"), next
			default:
				want, books[id] = append(want, `200 {"ok":true}`), next
			}
		}
	}
	final := books
	books = start
	got, s := sendBoth(t, seed, requests...)
	for i := range requests {
		if !strings.HasPrefix(got[i], want[i]) {
			t.Fatalf("第 %d 個請求 %v 得到 %s，應為 %s", i, requests[i], got[i], want[i])
		}
	}
	for id, lots := range final {
		lots = slices.DeleteFunc(lots, func(v lot) bool { return v.kind == "only" }) // 不在交易裡
		for _, day := range days {
			held := testdb.One[float64](t, s, `SELECT COALESCE(SUM(CASE WHEN type = 'buy' THEN shares ELSE -shares END), 0)::float8 FROM stock_transactions WHERE stock_id = $1 AND date <= $2`, id, day)
			if mine := float64(closing(lots, day)) / 1000; held != mine {
				t.Errorf("%s 在 %s 的持股是 %v，應為 %v", id, day, held, mine)
			}
		}
	}
	t.Logf("%d 個請求，其中 %d 個應拒絕", len(requests), refused)
	if refused < 40 || len(requests)-refused < 100 {
		t.Error("放行與拒絕的案例都要夠多")
	}
}
