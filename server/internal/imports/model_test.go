package imports

import (
	"encoding/json"
	"fmt"
	"math"
	"math/rand/v2"
	"slices"
	"sort"
	"strconv"
	"strings"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 這個檔案是獨立寫的模型。帳本與檔案都由這裡產生，不呼叫正式的配對或比對重複的函式。
// 每一筆先決定「應該長什麼樣子」，再改寫成檔案的列；匯入之後從資料庫讀回來比對。

type entry struct {
	date, kind, account, to, category, currency, note string
	amount, original                                  float64
	fee                                               bool
	group                                             int // 同一次轉帳或同一筆國外消費
}

func randomEntries(r *rand.Rand, events int) (list []entry) {
	accounts := []string{"銀行", "現金", "Card", "card", "券商"}[:3+r.IntN(3)]
	dates := []string{"2026-01-01", "2026-01-02", "2026-01-03"}
	notes := []string{"", "", "咖啡", "a, b", "=1+1", "'-3"}
	categories := []string{"餐飲 > 午餐", "餐飲 > 其他", "交通 > 其他", "雜支"}
	for g := range events {
		date, note := pick(r, dates...), pick(r, notes...)
		amount := pick(r, 100.0, 100, 100, 250, 12.34)
		switch r.IntN(4) {
		case 0, 1:
			from := r.IntN(len(accounts))
			to := (from + 1 + r.IntN(len(accounts)-1)) % len(accounts)
			currency, original := "TWD", amount
			if r.IntN(3) == 0 {
				currency, amount = "USD", math.Round(amount*32*100)/100
			}
			list = append(list,
				entry{date, "轉出", accounts[from], accounts[to], "", currency, note, amount, original, false, g},
				entry{date, "轉入", accounts[to], accounts[from], "", currency, note, amount, original, false, g})
		case 2:
			original, category, account := pick(r, 10.0, 20, 10), pick(r, categories...), pick(r, accounts...)
			list = append(list, entry{date, "支出", account, "", category, "USD", note, original * 32, original, false, g})
			if r.IntN(3) > 0 {
				list = append(list, entry{date, "支出", account, "", category, "TWD", "國外刷卡手續費", pick(r, 5.0, 5, 6), 0, true, g})
			}
		default:
			kind := pick(r, "支出", "支出", "收入")
			list = append(list, entry{date, kind, pick(r, accounts...), "", pick(r, categories...), "TWD", note, amount, amount, false, g})
		}
	}
	return list
}

// fileRow 把一列寫成網頁解析後的內容。excel 模擬 Excel 另存：斜線日期、前後空白、省略結尾的 0。
func fileRow(e entry, all []entry, excel bool, r *rand.Rand) map[string]string {
	num := func(f float64) string {
		if excel && f == math.Trunc(f) && r.IntN(4) == 0 {
			return strconv.FormatFloat(f, 'E', -1, 64)
		}
		return fmt.Sprint(f)
	}
	original, rate, feeOf := e.original, "1", ""
	if e.fee {
		original = e.amount
		for _, m := range all {
			if m.group == e.group && !m.fee {
				feeOf = m.currency + " " + fmt.Sprint(m.original)
			}
		}
	} else if e.currency != "TWD" {
		rate = "32"
	}
	row := map[string]string{
		"日期": e.date, "類型": e.kind, "分類": e.category, "金額": num(e.amount), "幣別": e.currency, "原始金額": num(original), "匯率": rate,
		"台幣金額": num(e.amount), "匯兌手續費": "0", "帳戶": e.account, "轉入帳戶": e.to, "排除統計": "否", "標籤": "[]", "備註": e.note, "手續費原交易": feeOf,
	}
	if excel {
		row["日期"] = strings.ReplaceAll(strings.ReplaceAll(e.date, "-0", "-"), "-", "/")
	}
	return row
}

// describeEntries 是模型預期的結果。balances 是每個帳戶，pairs 是轉帳的兩端，fees 是手續費與它的原交易。
func describeEntries(list []entry) []string {
	var out []string
	balance := map[string]float64{}
	for _, e := range list {
		sign := 1.0
		if e.kind == "支出" || e.kind == "轉出" {
			sign = -1
		}
		balance[e.account] += sign * e.amount
		out = append(out, fmt.Sprintf("筆 %s %s %.2f %s %s %s %s %v", e.date, e.kind, e.amount, e.account, e.to, e.category, e.note, e.fee))
		for _, o := range list {
			switch {
			case o.group != e.group:
			case e.kind == "轉出" && o.kind == "轉入":
				out = append(out, fmt.Sprintf("轉帳 %s %.2f %s→%s", e.date, e.amount, e.account, o.account))
			case e.fee && !o.fee:
				out = append(out, fmt.Sprintf("手續費 %s %.2f 屬於 %.2f %s %s", e.date, e.amount, o.original, o.account, o.category))
			}
		}
	}
	for name, v := range balance {
		out = append(out, fmt.Sprintf("餘額 %s %.2f", name, v))
	}
	sort.Strings(out)
	return out
}

// readEntries 把資料庫的內容轉回模型的寫法。group 用連結推回來，沒有連結的各自一組。
func readEntries(v trip, user string) (list []entry) {
	v.t.Helper()
	raw := testdb.One[string](v.t, v.s, `SELECT COALESCE(json_agg(json_build_object('id', t.id, 'linked', COALESCE(t.linked_id, ''), 'date', t.date, 'kind', t.type, 'amount', t.amount, 'original', t.original_amount,
		'currency', t.currency, 'note', t.note, 'fee', t.is_fx_fee = 1, 'account', COALESCE(a.name, ''), 'to', COALESCE(b.name, ''), 'category', concat_ws(' > ', p.name, c.name))), '[]')::text
		FROM transactions t LEFT JOIN accounts a ON a.id = t.account_id LEFT JOIN accounts b ON b.id = t.transfer_to_account_id
		LEFT JOIN categories c ON c.id = t.category_id LEFT JOIN categories p ON p.id = c.parent_id WHERE t.user_id = $1`, user)
	var rows []struct {
		ID       string  `json:"id"`
		Linked   string  `json:"linked"`
		Date     string  `json:"date"`
		Kind     string  `json:"kind"`
		Currency string  `json:"currency"`
		Note     string  `json:"note"`
		Account  string  `json:"account"`
		To       string  `json:"to"`
		Category string  `json:"category"`
		Amount   float64 `json:"amount"`
		Original float64 `json:"original"`
		Fee      bool    `json:"fee"`
	}
	if err := json.Unmarshal([]byte(raw), &rows); err != nil {
		v.t.Fatal(err)
	}
	groups := map[string]int{}
	for i, row := range rows {
		key := row.ID
		if row.Linked != "" && row.Linked < key {
			key = row.Linked
		}
		if _, ok := groups[key]; !ok {
			groups[key] = i
		}
		list = append(list, entry{row.Date, typeNames[row.Kind], row.Account, row.To, row.Category, row.Currency, row.Note, row.Amount, row.Original, row.Fee, groups[key]})
	}
	return list
}

var typeNames = map[string]string{"income": "收入", "expense": "支出", "transfer_out": "轉出", "transfer_in": "轉入"}

func differences(want, got []string) (out []string) {
	count := map[string]int{}
	for _, s := range want {
		count[s]++
	}
	for _, s := range got {
		count[s]--
	}
	for s, n := range count {
		if n != 0 {
			out = append(out, fmt.Sprintf("%+d %s", -n, s))
		}
	}
	slices.Sort(out)
	return out
}

func (v trip) importEntries(user string, list []entry, all []entry, excel bool, r *rand.Rand) map[string]any {
	v.t.Helper()
	rows := make([]map[string]string, len(list))
	for i, e := range list {
		rows[i] = fileRow(e, all, excel, r)
	}
	got := send(v.t, newDeps(v.s), "transactions", user, fileBody(v.t, rows...))
	if got.Status != 200 {
		v.t.Fatalf("匯入失敗：%v", got)
	}
	return got.Body
}
