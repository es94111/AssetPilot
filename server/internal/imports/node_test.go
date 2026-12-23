package imports

import (
	"encoding/json"
	"fmt"
	"maps"
	"math/rand/v2"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func repeat(n int, row func(i int) string) string {
	rows := make([]string, n)
	for i := range rows {
		rows[i] = row(i)
	}
	return `{"rows":[` + strings.Join(rows, ",") + `]}`
}

// nodeCases 依序送給同一個使用者，前一個請求寫入的資料會影響後面。
var nodeCases = []struct {
	name     string
	requests [][2]string // 種類與請求內容
}{
	{"輸入檢查", [][2]string{
		{"accounts", `{}`}, {"accounts", `[]`}, {"accounts", `壞掉`}, {"accounts", `{"rows":{}}`}, {"accounts", `{"rows":[]}`},
		{"categories", `{"rows":"abc"}`}, {"categories", ``}, {"transactions", `{"rows":null}`},
		{"transactions", `{"rows":[{}],"rows":[]}`}, // 重複欄位取最後一個
		{"accounts", repeat(20001, func(int) string { return "1" })},
		{"categories", repeat(20001, func(int) string { return "1" })},
		{"transactions", repeat(20001, func(int) string { return "1" })},
	}},
	{"資料列是 null", [][2]string{
		{"accounts", `{"rows":[{"name":"不會存"},null]}`}, {"categories", `{"rows":[null]}`},
		{"transactions", `{"rows":[null]}`}, {"transactions", `{"autoCreate":true,"rows":[{"category":"不會存","account":"不會存"},null]}`},
		{"transactions", `{"rows":[{"date":"2026-02-01","type":"支出","amount":1},null]}`},
	}},
	{"資料列不是物件", [][2]string{
		{"accounts", `{"rows":["abc",1,true,[],{}]}`}, {"categories", `{"rows":["abc",1,true,[],{}]}`},
		{"transactions", `{"rows":["abc",1,true,[],{}]}`}, {"transactions", `{"rows":[["x","y",{"a":1}]]}`},
	}},
	{"資料庫拒絕", [][2]string{ // 中間某一列含有 PostgreSQL 不接受的字元
		{"accounts", `{"rows":[{"name":"前"},{"name":"壞\u0000"},{"name":"後"}]}`},
		{"categories", `{"rows":[{"name":"前","type":"支出"},{"name":"壞\u0000","type":"支出"},{"name":"後","type":"支出"}]}`},
		{"transactions", `{"rows":[{"date":"2026-02-01","type":"支出","amount":1,"tags":"新標籤"},{"date":"2026-02-02","type":"支出","amount":2,"note":"壞\u0000"},{"date":"2026-02-03","type":"支出","amount":3}]}`},
		{"transactions", `{"autoCreate":true,"rows":[{"date":"2026-02-01","type":"支出","amount":1,"category":"壞\u0000"}]}`},
	}},
	{"帳戶", [][2]string{
		{"accounts", `{"rows":[
			{"name":" 新銀行 ","category":"bank","initialBalance":"1000.50","currency":"usd","icon":"FA-Star"},
			{"帳戶名稱":"信用卡A","類別":"信用卡","連結銀行帳戶":"新銀行","海外手續費率":"1.5","排除總資產":"是","備註":"備註"},
			{"name":"信用卡B","category":"credit_card","linked_bank_name":"後面才有","overseasFeeRate":0},
			{"name":"後面才有","accountType":"銀行"},{"name":"重複"},{"name":"重複","note":"第二筆"},{"name":"現金"},
			{"name":"","initialBalance":"x"},{"name":"壞餘額","initialBalance":"abc"},{"name":"壞費率","overseasFeeRate":101},{"name":"負費率","overseasFeeRate":-0.1},
			{"name":"空白餘額","initialBalance":"  ","overseasFeeRate":" "},{"name":"十六進位","initialBalance":"0x1F"},{"name":"很小","initialBalance":1e-7},
			{"name":"很大","initialBalance":1.5e21},{"name":"負數","initialBalance":-12.345},{"name":"負零","initialBalance":-0},
			{"name":0,"category":false,"note":0,"currency":0,"icon":1},{"name":false,"note":false},{"name":["甲","乙"],"note":{"a":1}},{"name":{},"initialBalance":[5]},
			{"name":"其他類別","category":"不認得","accountType":"虛擬"},{"name":"電子錢包","category":"電子錢包"},{"name":"證券","category":"證券帳戶","account_type":"自訂"},
			{"name":"旗標1","exclude_from_total":1},{"name":"旗標2","exclude_from_total":" YES "},{"name":"旗標3","exclude_from_total":true},{"name":"旗標4","exclude_from_total":"no"},
			{"name":"壞幣別","currency":"台幣"},{"name":"空後備","帳戶名稱":"不用","initialBalance":"","initial_balance":"7"},{"name":"\ud83d\ude00\ud800"}
		]}`},
		{"accounts", `{"rows":[{"name":"新銀行"},{"name":"重複"},{"name":"再一個","linkedBankName":"重複"}]}`},
		{"accounts", repeat(120, func(i int) string {
			return fmt.Sprintf(`{"name":"批次%d","initialBalance":"%s"}`, i, []string{"1", "x"}[i%2])
		})},
	}},
	{"分類", [][2]string{
		{"categories", `{"rows":[
			{"類型":"支出","分類名稱":"小吃","上層分類":"夜市"},{"type":"expense","name":"夜市","color":"#ABCDEF"},{"type":"income","name":"夜市"},
			{"type":"支出","name":"小吃","parent":"夜市"},{"type":"支出","name":"餐飲"},{"type":"支出","name":"消夜","parent":"早餐"},
			{"type":"支出","name":"更深","parent":"消夜"},{"type":"支出","name":"找不到","parent":"沒有"},{"type":"轉出","name":"x"},{"type":1,"name":"x"},
			{"type":["a",null,2],"name":"x"},{"type":{},"name":"x"},{"name":"沒類型"},{"type":"income","name":"  "},{"type":"income","name":"壞色","color":"red"},
			{"type":"income","name":"短色","color":"#fff"},{"type":"income","name":"零色","color":0},{"type":"income","name":7},{"type":"支出","name":"其他","parent":"夜市"},
			{"type":"支出","name":"其他子","parent":"其他"},{"type":"收入","name":"獎金","parent":"薪資"}
		]}`},
		{"categories", `{"rows":[{"type":"支出","name":"小吃","parent":"夜市"},{"type":"支出","name":"夜市"}]}`},
		{"categories", repeat(130, func(i int) string {
			return fmt.Sprintf(`{"type":"%s","name":"批次%d","parent":"%s"}`, []string{"支出", "收入", "壞"}[i%3], i, []string{"", "批次0"}[i%2])
		})},
	}},
	{"交易", [][2]string{
		{"transactions", `{"rows":[
			{"date":"2026-01-02","type":"支出","amount":"12.5","category":"餐飲","account":"主要銀行","note":"已存在","10":1,"2":1,"其他欄":1,"date":"2026-01-02"},
			{"date":"2026-01-03","type":"收入","amount":0.1},{"日期":"20260203","類型":"支出","金額":"100","分類":"餐飲 > 早餐","帳戶":"現金","備註":"子分類"},
			{"date":"2026/2/3","type":"支出","amount":100,"category":"早餐"},{"date":"2026-02-31","type":"支出","amount":1},{"date":"2026/2/31","type":"支出","amount":1},
			{"date":20260204,"type":"支出","amount":[30],"category":"其他"},{"date":"2026-02-04","type":"收入","amount":30,"category":"其他"},
			{"date":"","type":"支出","amount":1},{"date":"2026-02-05","type":"支出","amount":0},{"date":"2026-02-05","type":"支出","amount":"abc"},{"date":"2026-02-05","type":"支出"},
			{"date":"2026-02-05","type":"轉帳","amount":1},{"date":"2026-02-05","amount":1},{"date":"2026-02-05","type":["支出"],"amount":1},{"date":"2026-02-05","type":"expense","amount":1}
		]}`},
		{"transactions", `{"rows":[
			{"date":"2026-03-01","type":"支出","amount":320,"currency":" USD ","originalAmount":"10","fxRate":"32","twdAmount":"320","fxFee":"4.8","tags":"trip|新標籤、停用,ＴＲＩＰ;  兩 個  字 ","excludeFromStats":"是"},
			{"date":"2026-03-02","type":"支出","amount":320,"twdAmount":"320.0009"},{"date":"2026-03-02","type":"支出","amount":320,"twdAmount":"321"},
			{"date":"2026-03-02","type":"支出","amount":5,"originalAmount":-1},{"date":"2026-03-02","type":"支出","amount":5,"originalAmount":"x"},{"date":"2026-03-02","type":"支出","amount":5,"fxFee":-1},
			{"date":"2026-03-02","type":"支出","amount":5,"twdAmount":-5},{"date":"2026-03-02","type":"支出","amount":5,"fxRate":"0"},{"date":"2026-03-02","type":"支出","amount":5,"fxRate":"abc"},
			{"date":"2026-03-02","type":"支出","amount":5,"fxRate":" 1.50 ","originalAmount":" "},{"date":"2026-03-03","type":"支出","amount":1e-7},{"date":"2026-03-03","type":"支出","amount":1.5e21},
			{"date":"2026-03-04","type":"收入","amount":5,"tags":["甲","乙"]},{"date":"2026-03-05","type":"收入","amount":5,"tags":"[\"新標籤\",\"丙\",3,null]"},
			{"date":"2026-03-06","type":"收入","amount":5,"tags":"[壞掉|丁"},{"date":"2026-03-07","type":"轉出","amount":5,"tags":"轉帳不加"},
			{"date":"2026-03-08","type":"支出","amount":5,"tags":"這個標籤的名稱超過三十個字所以會被略過這個標籤的名稱超過三十個字所以會被略過|戊"},
			{"date":"2026-03-09","type":"支出","amount":5,"note":0,"currency":"  "},{"date":"2026-03-09","type":"支出","amount":5,"note":false},{"date":"2026-03-09","type":"支出","amount":6,"note":{"a":1}}
		]}`},
		{"transactions", `{"rows":[
			{"date":"2026-04-01","type":"轉出","amount":50,"account":"現金","transferToAccount":"主要銀行","note":"出1"},{"date":"2026-04-01","type":"轉出","amount":50,"account":"現金","note":"出2"},
			{"date":"2026-04-01","type":"轉入","amount":"50.0","account":"主要銀行","note":"入1"},{"date":"2026-04-02","type":"轉入","amount":7,"note":"入孤"},
			{"date":"2026-04-02","type":"轉入","amount":8,"note":"入2"},{"date":"2026-04-02","type":"轉出","amount":8,"note":"出3"},{"date":"2026-04-02","type":"轉入","amount":8,"note":"入3"}
		]}`},
		{"transactions", `{"autoCreate":1,"rows":[
			{"date":"2026-05-01","type":"支出","amount":1,"category":"餐飲 > 早餐","account":"新帳戶","transfer_to_account":"轉入新帳戶"},{"date":"2026-05-02","type":"收入","amount":1,"category":"新 > 分類","account":" 現金"},
			{"date":"壞","type":"不認得","amount":1,"category":"錯誤列也建立","account":"錯誤列帳戶"},{"date":"2026-05-03","type":"轉出","amount":1,"category":"轉帳不建立","account":"新帳戶"},
			{"date":"2026-05-04","type":"支出","amount":1,"category":5,"account":[1,2]},{"date":"2026-05-05","type":"支出","amount":1,"category":0,"account":false},{"date":"2026-05-06","type":"收入","amount":1,"category":"新 > 分類"}
		]}`},
		{"transactions", `{"autoCreate":true,"rows":[{"date":"2026-05-06","type":"收入","amount":1,"category":"新 > 分類"},{"date":"2026-05-07","type":"收入","amount":1,"category":"新 > 分類","account":"新帳戶"}]}`},
		{"transactions", repeat(130, func(i int) string { return fmt.Sprintf(`{"date":"2026-06-01","type":"支出","amount":%d}`, i%2*(i+1)) })},
	}},
}

// TestImportsMatchNode 讓 Node 路由與 Go 在同一個資料庫各用一個使用者處理相同的請求，
// 回應、寫入的每一列與稽核都要相同。
func TestImportsMatchNode(t *testing.T) {
	cases := slices.Clone(nodeCases)
	random := rand.New(rand.NewPCG(20261223, 19))
	for _, kind := range slices.Sorted(maps.Keys(randomCells)) {
		cases = append(cases, struct {
			name     string
			requests [][2]string
		}{"隨機 " + kind, randomRequests(random, kind)})
	}

	s := testdb.New(t)
	var requests []nodeRequest
	for i, c := range cases {
		seed(t, s, fmt.Sprintf("n%d", i))
		seed(t, s, fmt.Sprintf("g%d", i))
		for _, r := range c.requests {
			requests = append(requests, nodeRequest{fmt.Sprintf("n%d", i), r[0], r[1]})
		}
	}
	want := nodeImports(t, s, requests)
	d, next := newDeps(s), 0
	for i, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			for n, r := range c.requests {
				got := send(t, d, r[0], fmt.Sprintf("g%d", i), r[1])
				if !reflect.DeepEqual(got, want[next]) {
					t.Errorf("第 %d 個請求 %s 的回應不同\nGo   %s\nNode %s", n+1, r[0], text(got), text(want[next]))
				}
				next++
			}
			compareRows(t, snapshot(t, s, fmt.Sprintf("g%d", i)), snapshot(t, s, fmt.Sprintf("n%d", i)))
		})
	}
}

func text(v any) string { b, _ := json.Marshal(v); return string(b) }

func compareRows(t *testing.T, got, want []string) {
	t.Helper()
	if len(want) < 10 {
		t.Fatalf("Node 只有 %d 列，測試資料沒有建立", len(want))
	}
	if len(got) != len(want) {
		t.Errorf("Go 有 %d 列，Node 有 %d 列", len(got), len(want))
	}
	for i := range min(len(got), len(want)) {
		if got[i] != want[i] {
			t.Fatalf("第 %d 列不同\nGo   %s\nNode %s", i, got[i], want[i])
		}
	}
}

// randomCells 是隨機案例的欄位與可能的值。
var randomCells = map[string]map[string][]string{
	"accounts": {
		"name": {`"甲"`, `"乙"`, `" 丙 "`, `"現金"`, `""`, `1.5`, `null`}, "帳戶名稱": {`"丁"`, `"戊"`},
		"category": {`"bank"`, `"銀行"`, `"虛擬"`, `"xx"`, `""`}, "accountType": {`"信用卡"`, `"自訂"`, `""`},
		"initialBalance": {`"1,000"`, `"1e3"`, `0.1`, `"-5"`, `"Infinity"`, `" 12 "`, `""`}, "overseas_fee_rate": {`"1.5"`, `100`, `"100.01"`, `"x"`, `""`},
		"linkedBankName": {`"甲"`, `"主要銀行"`, `"丁"`, `"無"`}, "currency": {`"jpy"`, `"US"`, `null`}, "excludeFromTotal": {`"true"`, `0`, `"Y"`, `true`},
		"停用": {`"是"`, `"否"`, `""`, `1`}, "結帳日": {`"15"`, `31`, `"0"`, `"2.5"`, `"x"`, `""`, `""`},
	},
	"categories": {
		"type": {`"收入"`, `"支出"`, `"income"`, `"expense"`, `"expense"`, `"x"`}, "name": {`"甲"`, `"乙"`, `"丙"`, `"丁"`, `"餐飲"`, `"其他"`, `" "`, `3`},
		"上層分類": {`"甲"`, `"乙"`, `"餐飲"`, `"無"`, `""`, `""`, `""`}, "color": {`"#123456"`, `"#12345G"`, `""`, `null`},
	},
	"transactions": {
		"date": {`"2026-07-01"`, `"2026-07-02"`, `"20260702"`, `"2026/7/1"`, `"2026-13-01"`, `" 2026-07-01"`}, "type": {`"收入"`, `"支出"`, `"支出"`, `"轉出"`, `"轉入"`, `"轉入"`, `"x"`},
		"amount": {`"10"`, `10`, `"20.00"`, `20.005`, `"0"`, `-1`}, "category": {`"餐飲"`, `"餐飲 > 早餐"`, `"其他"`, `"沒有"`, `""`}, "帳戶": {`"現金"`, `"主要銀行"`, `"沒有帳戶"`, `""`},
		"note": {`"a"`, `"b"`, `""`}, "currency": {`"USD"`, `""`}, "original_amount": {`"1.10"`, `""`, `"-1"`}, "fxRate": {`"32.5"`, `""`, `""`, `"-1"`},
		"台幣金額": {`""`, `""`, `"10"`}, "tags": {`"a|b"`, `"B，c"`, `"停用"`, `"[]"`, `"[\"x\"]"`}, "轉入帳戶": {`"現金"`, `"主要銀行"`, `"新的"`, `""`}, "手續費原交易": {`"USD 1.1"`, `"twd 10"`, `"是"`, `""`, `""`, `""`, `"x"`},
	},
}

func randomRequests(r *rand.Rand, kind string) [][2]string {
	columns := slices.Sorted(maps.Keys(randomCells[kind]))
	var out [][2]string
	for range 12 {
		body := repeat(40, func(int) string {
			var cells []string
			for _, name := range columns {
				if values := randomCells[kind][name]; r.IntN(8) > 0 {
					cells = append(cells, `"`+name+`":`+values[r.IntN(len(values))])
				}
			}
			return "{" + strings.Join(cells, ",") + "}"
		})
		if r.IntN(2) == 0 {
			body = `{"autoCreate":true,` + body[1:]
		}
		out = append(out, [2]string{kind, body})
	}
	return out
}

// 從舊版升級的資料庫預設值可能不同，所以拿掉所有預設值後，寫入的內容仍要一樣。
func TestImportsIgnoreColumnDefaults(t *testing.T) {
	s := testdb.New(t)
	d := newDeps(s)
	seed(t, s, "u1")
	seed(t, s, "u2")
	run := func(user string) {
		for _, c := range nodeCases {
			for _, r := range c.requests {
				if len(r[1]) < 10000 { // 略過只檢查筆數上限的大請求
					send(t, d, r[0], user, r[1])
				}
			}
		}
	}
	run("u1")
	testdb.Exec(t, s, `DO $$ DECLARE c record; BEGIN
		FOR c IN SELECT table_name, column_name FROM information_schema.columns WHERE table_schema = 'public' AND column_default IS NOT NULL
			AND table_name IN ('accounts', 'categories', 'transactions', 'transaction_tags', 'transaction_tag_links') LOOP
			EXECUTE format('ALTER TABLE %I ALTER COLUMN %I DROP DEFAULT', c.table_name, c.column_name);
		END LOOP; END $$`)
	run("u2")
	compareRows(t, snapshot(t, s, "u2"), snapshot(t, s, "u1"))
}
