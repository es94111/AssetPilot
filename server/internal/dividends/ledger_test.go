package dividends_test

import (
	"encoding/json"
	"fmt"
	"math/rand/v2"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func choose[T any](r *rand.Rand, list ...T) T { return list[r.IntN(len(list))] }

// oldGift 是舊帳的一次配股：股利紀錄與單價 0 的買進各在哪一天、幾股。買進 0 股代表沒有買進。
type oldGift struct {
	kind                    string
	paidOn, boughtOn        string
	paid, bought            int
	linked, marked, noPaper bool // marked 是備註由系統寫的；noPaper 是贈股，沒有股利紀錄
}

func randomGift(r *rand.Rand, kinds []string) oldGift {
	v := oldGift{kind: choose(r, kinds...), paidOn: choose(r, "2026-02-02", "2026-03-02", "2026-04-01", "2026-05-04"), paid: choose(r, 50, 100, 230)}
	v.boughtOn, v.bought = v.paidOn, v.paid
	switch v.kind {
	case "有連結":
		v.linked, v.marked = true, true
	case "沒有連結":
		v.marked = true
	case "只有股利紀錄":
		v.bought = 0
	case "有連結但股數不同":
		v.linked, v.marked, v.bought = true, true, v.paid-20
	case "贈股":
		v.noPaper = true
	case "買進的日期被改過":
		v.marked, v.boughtOn = true, choose(r, "2026-01-20", "2026-06-10", "2026-08-10")
	case "買進的股數被改過":
		v.marked, v.bought = true, v.paid-20
	}
	return v
}

func (v oldGift) String() string {
	return fmt.Sprintf("%s（股利 %s %d 股，買進 %s %d 股）", v.kind, v.paidOn, v.paid, v.boughtOn, v.bought)
}

func (v oldGift) add(t *testing.T, s *store.Store, stock, key string) {
	if !v.noPaper {
		testdb.Exec(t, s, `INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, note, created_at) VALUES ($1, 'u', $2, $3, 0, $4, '', 1)`,
			"d"+key, stock, v.paidOn, v.paid)
	}
	if v.bought > 0 {
		trade(t, s, "t"+key, stock, v.boughtOn, "buy", float64(v.bought), 0)
		testdb.Exec(t, s, `UPDATE stock_transactions SET note = $2, linked_dividend_id = $3 WHERE id = $1`, "t"+key,
			map[bool]string{true: "[SYNTH] 股票股利配發 | 舊", false: "自己寫的"}[v.marked], map[bool]string{true: "d" + key, false: ""}[v.linked])
	}
}

func addListed(t *testing.T, s *store.Store, id, symbol string) {
	testdb.Exec(t, s, `INSERT INTO stocks (id, user_id, symbol, name, market, stock_type, currency, current_price) VALUES ($1, 'u', $2, '', 'TW', 'stock', 'TWD', 10)`, id, symbol)
}

var heldText = regexp.MustCompile(`當下持有 \((-?[\d.]+) 股\)`)

func sellOn(stock, date, shares string) request {
	return request{"u", "POST", "/api/stock-transactions", fmt.Sprintf(`{"stockId":%q,"date":%q,"type":"sell","shares":%s,"price":10}`, stock, date, shares)}
}

// 同一份舊帳在同一天的收盤持股，下面四個地方要相同：
//   - 同步股利（每股 1 元，入帳金額就是前一天的股數）
//   - 新增賣出時顯示的「當下持有」
//   - 照這個股數賣出要能成功
//   - find-old-errors.sql 不能說剛同步的股利是錯的
func TestOldGiftsAgreeOnSameDay(t *testing.T) {
	for _, c := range []struct {
		name  string
		kinds []string
	}{
		{"原樣", []string{"有連結", "沒有連結", "只有股利紀錄", "有連結但股數不同", "贈股"}},
		{"改過股數", []string{"有連結", "只有股利紀錄", "買進的股數被改過"}},
		{"改過日期", []string{"有連結", "只有股利紀錄", "買進的日期被改過"}},
	} {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			oldGiftsAgree(t, c.kinds)
		})
	}
}

func oldGiftsAgree(t *testing.T, kinds []string) {
	const count, day, exDay = 100, "2026-07-14", "2026-07-15"
	r := rand.New(rand.NewPCG(54, 2))
	goDB, nodeDB := testdb.New(t), testdb.New(t)
	stores := []*store.Store{goDB, nodeDB}
	for _, s := range stores {
		testdb.User(t, s, "u")
		testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, account_type) VALUES ('sec', 'u', '元大', 'securities', '證券帳戶')`)
	}
	var events []payout
	gifts := make([][]oldGift, count)
	requests := []request{syncNow}
	id, symbol := func(i int) string { return fmt.Sprintf("s%03d", i) }, func(i int) string { return fmt.Sprint(1000 + i) }
	for i := range count {
		events = append(events, payout{symbol: symbol(i), date: exDay, kind: "息", cash: "1", per1000: "0", shown: "1"})
		for range 1 + r.IntN(3) {
			gifts[i] = append(gifts[i], randomGift(r, kinds))
		}
		bought, sold := choose(r, 1000.0, 2000), choose(r, 0.0, 0, 300)
		for _, s := range stores {
			addListed(t, s, id(i), symbol(i))
			trade(t, s, id(i)+"b", id(i), "2026-01-05", "buy", bought, 10)
			if sold > 0 {
				trade(t, s, id(i)+"s", id(i), "2026-06-20", "sell", sold, 11)
			}
			for k, v := range gifts[i] {
				v.add(t, s, id(i), fmt.Sprint(id(i), "-", k))
			}
		}
		requests = append(requests, sellOn(id(i), day, "100000000"))
	}
	market := exchange(events...)
	site := goSite(t, goDB, market)
	for n, name := range []string{"Go", "Node"} {
		s := stores[n]
		run := func(requests []request) (out []response) {
			if n == 1 {
				return node(t, s, market, requests)
			}
			for _, q := range requests {
				w := site.Do(q.User, q.Method, q.Path, q.Body)
				out = append(out, response{w.Code, w.Body.String()})
			}
			return out
		}
		first, wrong := run(requests), 0
		report := func(i int, format string, args ...any) {
			if wrong++; wrong <= 4 {
				t.Errorf("%s：%s\n    舊帳：%v", name, fmt.Sprintf(format, args...), gifts[i])
			}
		}
		listed := testdb.OldErrors(t, s)
		var sells []request
		for i := range count {
			m := heldText.FindStringSubmatch(first[i+1].Text)
			if m == nil {
				t.Fatal(first[i+1])
			}
			if synced := testdb.One[string](t, s, `SELECT COALESCE(max(trim_scale(cash_dividend)::text), '沒有') FROM stock_dividends WHERE stock_id = $1 AND date = $2`, id(i), exDay); synced != m[1] {
				report(i, "同步認定 %s 股，賣出檢查 %s 股", synced, m[1])
			}
			if at := slices.IndexFunc(listed, func(line string) bool {
				return strings.HasPrefix(line, "股利和前一天的持股不符") && strings.Contains(line, " "+symbol(i)+" ")
			}); at >= 0 {
				report(i, "SQL 說剛同步的股利是錯的：%s", listed[at])
			}
			sells = append(sells, sellOn(id(i), day, m[1]))
		}
		for i, a := range run(sells) {
			if a.Status != 201 {
				report(i, "持有 %s，照數賣出卻被拒絕：%s", sells[i].Body, a.Text)
			}
		}
		if wrong > 0 {
			t.Errorf("%s 在 %d 檔裡有 %d 個不一致", name, count, wrong)
		}
	}
}

// 每一頁對同一份舊帳要算出相同的市值，包含曾經賣超、後來又買回來的，和現在仍然賣超的。股價一律是 10 元。
//   - 現在：持股頁、儀表板、報表信、資訊看板的本月、績效頁的期末
//   - 7 月 14 日：賣出檢查顯示的持股、績效頁的期末、資訊看板的 7 月
//
// 報表信只問 Node，Go 的報表信由共用案例 stats-email 和 Node 逐字比對。
func TestOldGiftsAgreeOnEveryPage(t *testing.T) {
	const count, day = 40, "2026-07-14"
	r := rand.New(rand.NewPCG(54, 21))
	goDB, nodeDB := testdb.New(t), testdb.New(t)
	for _, s := range []*store.Store{goDB, nodeDB} {
		testdb.User(t, s, "u")
		testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name, category, account_type) VALUES ('sec', 'u', '元大', 'securities', '證券帳戶')`)
	}
	performance := func(from, to string) request {
		return request{"u", "GET", "/api/stock-performance?from=" + from + "&to=" + to, ""}
	}
	requests := []request{{"u", "GET", "/api/stocks", ""}, {"u", "GET", "/api/dashboard", ""}, {"u", "GET", "/api/reports?include=infoBoard", ""},
		performance("2026-12-01", "2026-12-20"), performance("2026-07-01", day)}
	fixed := len(requests)
	for i := range count {
		id := fmt.Sprintf("s%02d", i)
		var gifts []oldGift
		for range r.IntN(3) {
			gifts = append(gifts, randomGift(r, []string{"有連結", "沒有連結", "只有股利紀錄", "有連結但股數不同", "贈股", "買進的日期被改過", "買進的股數被改過"}))
		}
		for _, s := range []*store.Store{goDB, nodeDB} {
			addListed(t, s, id, fmt.Sprint(1000+i))
			if i%4 == 0 {
				trade(t, s, id+"n", id, "2025-01-02", "sell", 5, 10)
			}
			trade(t, s, id+"b", id, "2026-01-05", "buy", 1000, 10)
			if i%3 == 0 { // 成本不同的兩批，賣掉一部分
				trade(t, s, id+"b2", id, "2026-01-06", "buy", 500, 20)
				trade(t, s, id+"s", id, "2026-06-20", "sell", 300, 11)
			}
			for k, v := range gifts {
				v.add(t, s, id, fmt.Sprint(id, "-", k))
			}
		}
		requests = append(requests, sellOn(id, day, "100000000"))
	}
	for i, shares := range []float64{5, 1500} { // 仍然賣超的沒有市值，哪一頁都不能扣掉
		id := fmt.Sprint("x", i)
		for _, s := range []*store.Store{goDB, nodeDB} {
			addListed(t, s, id, fmt.Sprint(2000+i))
			trade(t, s, id, id, "2025-01-02", "sell", shares, 10)
		}
	}
	market := func(address string) (int, string) {
		m := regexp.MustCompile(`[?&]date=(\d{6})01\b.*stockNo=|stockNo=.*[?&]date=(\d{6})01\b`).FindStringSubmatch(address)
		if m == nil {
			return 404, ""
		}
		rows := [][]string{}
		first, _ := time.Parse("200601", m[1]+m[2])
		for d := first; d.Month() == first.Month(); d = d.AddDate(0, 0, 1) {
			rows = append(rows, []string{fmt.Sprintf("%d/%s", d.Year()-1911, d.Format("01/02")), "1", "1", "10", "10", "10", "10"})
		}
		b, _ := json.Marshal(object{"stat": "OK", "data": rows})
		return 200, string(b)
	}
	check := func(name string, answers []response) {
		var page struct {
			Summary struct {
				Value float64 `json:"totalMarketValue"`
				Cost  float64 `json:"totalCost"`
			} `json:"portfolioSummary"`
		}
		var home struct {
			Value float64 `json:"stockMarketValue"`
		}
		var board struct {
			InfoBoard struct {
				Sections []struct {
					Rows []struct {
						Group  string      `json:"group"`
						Values [12]float64 `json:"values"`
					} `json:"rows"`
				} `json:"sections"`
			} `json:"infoBoard"`
		}
		var now, july struct {
			Summary struct {
				Value string `json:"endValue"`
			} `json:"summary"`
		}
		for i, to := range []any{&page, &home, &board, &now, &july} {
			if err := json.Unmarshal([]byte(answers[i].Text), to); err != nil || answers[i].Status != 200 {
				t.Fatalf("%s %s：%d %.300s", name, requests[i].Path, answers[i].Status, answers[i].Text)
			}
		}
		var months [12]float64
		for _, row := range board.InfoBoard.Sections[0].Rows {
			for m, v := range row.Values {
				if row.Group == "投資" {
					months[m] += v
				}
			}
		}
		held := 0.0
		for _, a := range answers[fixed : fixed+count] {
			n, _ := strconv.ParseFloat(heldText.FindStringSubmatch(a.Text)[1], 64)
			held += n
		}
		want := page.Summary.Value
		if want < 10*count*900 || home.Value != want || months[11] != want || now.Summary.Value != fmt.Sprintf("%.2f", want) {
			t.Errorf("%s 現在：持股頁 %v，儀表板 %v，資訊看板 %v，績效頁 %s", name, want, home.Value, months[11], now.Summary.Value)
		}
		if july.Summary.Value != fmt.Sprintf("%.2f", held*10) || months[6] != held*10 {
			t.Errorf("%s 七月：賣出檢查 %v 股，績效頁 %s 元，資訊看板 %v 元", name, held, july.Summary.Value, months[6])
		}
		if len(answers) > fixed+count {
			var mail struct {
				Value float64 `json:"stockMarketValueTwd"`
				Cost  float64 `json:"stockCostTwd"`
			}
			if err := json.Unmarshal([]byte(answers[fixed+count].Text), &mail); err != nil || mail.Value != want || mail.Cost != page.Summary.Cost {
				t.Errorf("報表信的市值 %v、成本 %v，持股頁是 %v、%v（%v）", mail.Value, mail.Cost, want, page.Summary.Cost, err)
			}
		}
	}
	site := goSite(t, goDB, market)
	var answers []response
	for _, q := range requests {
		w := site.Do(q.User, q.Method, q.Path, q.Body)
		answers = append(answers, response{w.Code, w.Body.String()})
	}
	check("Go", answers)
	check("Node", node(t, nodeDB, market, requests, "u"))
}
