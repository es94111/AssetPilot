package reconciliation

import (
	"encoding/json/jsontext"
	"fmt"
	"reflect"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/golden"
	"github.com/es94111/AssetPilot/server/internal/imports"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const mapping = `{"columns":{"date":"日期","amount":"金額","description":"摘要"}}`

func csvBody(content, more string) string {
	return fmt.Sprintf(`{"format":"csv","filename":"a.csv","content":%s,"profile":%s%s}`, text(content), mapping, more)
}

func ofxBody(content string) string {
	return fmt.Sprintf(`{"format":"ofx","filename":"a.ofx","content":%s}`, text(content))
}

func badLines(n int) string {
	return "日期,金額,摘要\n2026-09-10,-1,好\n" + strings.Repeat("2026-13-01,1,壞\n", n)
}

const broker = `<OFX><INVSTMTRS><CURDEF>USDOLLARS</CURDEF><INVACCTFROM><ACCTID>1</ACCTID></INVACCTFROM><INVTRANLIST>
<TRANSFER></TRANSFER><CLOSUREOPT></CLOSUREOPT><MARGININTEREST></MARGININTEREST><TRANSFER></TRANSFER>
<INVBANKTRAN><STMTTRN><TRNTYPE>CREDIT</TRNTYPE><DTPOSTED>20260907</DTPOSTED><TRNAMT>500</TRNAMT><FITID>B1</FITID><NAME>薪資</NAME></STMTTRN></INVBANKTRAN>
</INVTRANLIST></INVSTMTRS></OFX>`

func bank(tag, rows string) string {
	return "OFXHEADER:100\nVERSION:102\n\n<OFX><" + tag + "><CURDEF>TWD\n<BANKTRANLIST><DTSTART>20260901<DTEND>20260930" + rows + "</BANKTRANLIST></" + tag + "></OFX>"
}

func trn(date, amount string) string {
	return "<STMTTRN><TRNTYPE>DEBIT<DTPOSTED>" + date + "<TRNAMT>" + amount + "<FITID>R1<NAME>午餐</STMTTRN>"
}

const statementCSV = "日期,金額,摘要\n2026-09-10,-320.5,外幣\n2026/09/10,-100,甲\n20260911,-100,乙\n2026-09-10,-95,丙\n2026-09-10,500,薪資\n2026-09-13,-70.01,丁\n2026-09-13,-88,戊\n2026-09-12,60,轉入"

// nodeCases 每一組依序送給同一個使用者，前面寫入的資料會影響後面。
var nodeCases = []struct {
	name     string
	requests [][3]string // 方法、路徑、內容
}{
	{"輸入檢查", [][3]string{
		{"POST", "import", ``}, {"POST", "import", `壞掉`}, {"POST", "import", `[]`}, {"POST", "import", `{}`}, {"POST", "import", `{"content":" \n"}`},
		{"POST", "import", `{"content":0,"filename":7}`}, {"POST", "import", `{"content":"a","filename":"` + strings.Repeat("長", 300) + `"}`},
		{"POST", "import", `{"content":"a","profile":0}`}, {"POST", "import", `{"content":"a","profile":"文字"}`}, {"POST", "import", `{"content":"a","profile":[]}`},
		{"POST", "import", `{"content":"a","profile":{"columns":{}}}`}, {"POST", "import", `{"content":"a","profile":{"columns":{"date":"日期"}}}`},
		{"POST", "import", `{"content":"a","profile":{"columns":{"date":"日期","amount":"金額","debit":"支出"}}}`},
		{"POST", "import", `{"content":"日期","profile":` + mapping + `}`}, {"POST", "import", `{"content":"\n\n,\n","profile":{"skipRows":9,"columns":{"date":"日期","amount":"金額"}}}`},
		{"POST", "import", `{"content":"a","profileId":"沒有"}`}, {"POST", "import", `{"content":"a","profileId":5}`}, {"POST", "import", `{"content":["日期,金額","2026-09-10"],"profile":` + mapping + `}`},
		{"POST", "import", csvBody("日期,金額,摘要", "")}, {"POST", "import", csvBody(badLines(3), "")}, {"POST", "import", csvBody(badLines(70), "")},
		{"POST", "import", csvBody(statementCSV, `,"accountId":"別人的"`)}, {"POST", "import", `{"content":"x","content":" "}`},
	}},
	{"OFX", [][3]string{
		{"POST", "import", ofxBody("not an ofx file")}, {"POST", "import", ofxBody("<OFX></OFX>")}, {"POST", "import", ofxBody(bank("STMTRS", trn("20261301", "-5")))},
		{"POST", "import", ofxBody(bank("STMTRS", trn("20260910", "-320.5")+trn("20260910", "-95")+trn("20260913", "-70")+trn("20260907", "500")+trn("20260910", "0")))},
		{"GET", "sessions/{{session}}", ""},
		{"POST", "import", ofxBody(bank("CCSTMTRS", trn("20260910", "320.5")+trn("20260910", "-95")))}, {"GET", "sessions/{{session}}", ""},
		{"POST", "import", ofxBody(broker)}, {"GET", "sessions/{{session}}", ""}, {"GET", "sessions", ""},
	}},
	{"日期窗口", [][3]string{
		{"POST", "import", csvBody(statementCSV, "")}, {"GET", "sessions/{{session}}", ""},
		{"POST", "import", csvBody(statementCSV, `,"dateWindowDays":0`)}, {"GET", "sessions/{{session}}", ""},
		{"POST", "import", csvBody(statementCSV, `,"dateWindowDays":"4"`)}, {"GET", "sessions/{{session}}", ""},
		{"POST", "import", csvBody(statementCSV, `,"dateWindowDays":1.5`)}, {"GET", "sessions/{{session}}", ""},
		{"POST", "import", csvBody(statementCSV, `,"dateWindowDays":-3`)}, {"POST", "import", csvBody(statementCSV, `,"dateWindowDays":"abc"`)},
		{"POST", "import", csvBody(statementCSV, `,"dateWindowDays":null`)}, {"POST", "import", csvBody(statementCSV, `,"dateWindowDays":[2]`)},
		{"POST", "import", csvBody(statementCSV, `,"dateWindowDays":800000`)}, {"POST", "import", csvBody(statementCSV, `,"dateWindowDays":3000000`)},
		{"POST", "import", csvBody(statementCSV, `,"dateWindowDays":1e300`)}, {"POST", "import", csvBody(statementCSV, `,"dateWindowDays":"Infinity"`)},
	}},
	{"帳戶、來源與重送", [][3]string{
		{"POST", "import", csvBody(statementCSV, `,"accountId":"USERbank","sourceKind":"credit_card"`)}, {"GET", "sessions/{{session}}", ""},
		{"POST", "import", csvBody(statementCSV, `,"accountId":"USERcash","sourceKind":"自訂"`)}, {"GET", "sessions/{{session}}", ""},
		{"POST", "import", csvBody(statementCSV, `,"sourceKind":5`)}, {"POST", "import", csvBody(statementCSV, `,"sourceKind":0`)},
		{"POST", "import", csvBody(statementCSV, "")}, {"POST", "import", csvBody(statementCSV, "")}, // 重送會再建立一筆
		{"POST", "import", csvBody("日期,金額,摘要\n2026-09-10,-320.5,好\n2026-09-10,-1,壞\x00", "")}, // 寫入時被資料庫拒絕
		{"POST", "import", csvBody(statementCSV, `,"format":"xls"`)},
		{"GET", "sessions", ""}, {"GET", "sessions?limit=2", ""}, {"GET", "sessions?limit=0", ""}, {"GET", "sessions?limit=-5", ""}, {"GET", "sessions?limit=999", ""},
		{"GET", "sessions?limit=", ""}, {"GET", "sessions?limit=%20", ""}, {"GET", "sessions?limit=abc", ""}, {"GET", "sessions?limit=1.5", ""}, {"GET", "sessions?limit=0.5", ""},
		{"GET", "sessions/missing", ""},
	}},
	{"欄位設定", [][3]string{
		{"GET", "profiles", ""}, {"POST", "profiles", ``}, {"POST", "profiles", `{"name":"  "}`}, {"POST", "profiles", `{"name":"a"}`}, {"POST", "profiles", `{"name":"a","profile":"x"}`},
		{"POST", "profiles", `{"name":"a","profile":[]}`}, {"POST", "profiles", `{"name":"a","profile":{"columns":null}}`}, {"POST", "profiles", `{"name":"a","profile":{"columns":{"amount":"x"}}}`},
		{"POST", "profiles", `{"name":"a","profile":{"skipRows":3,"columns":{"date":"d","amount":"x"}}}`}, {"POST", "profiles", `{"name":"a","profile":{"skipRows":2,"columns":{"date":"d","amount":"x"}}}`},
		{"POST", "profiles", `{"name":" 銀行 ","profile": { "columns" : {"amount":"金額","date":"日期","2":"摘要","1":null}, "備註":[1.50,1e21,{"b":true}], "skipRows":0 }}`},
		{"POST", "import", `{"content":"日期,金額,摘要\n2026-09-10,-100,x","profileId":"{{profile}}","profile":1}`},
		{"POST", "profiles", `{"name":"銀行","profile":{"amountSign":"credit_card","columns":{"date":"日期","amount":"金額"}}}`},
		{"POST", "import", `{"content":"日期,金額\n2026-09-10,100","profileId":"{{profile}}"}`}, {"GET", "sessions/{{session}}", ""},
		{"POST", "profiles", `{"name":7,"profile":` + mapping + `}`}, {"POST", "profiles", `{"name":"` + strings.Repeat("長", 120) + `","profile":` + mapping + `}`},
		{"POST", "profiles", `{"name":"壞\u0000","profile":` + mapping + `}`}, {"GET", "profiles", ""},
		{"DELETE", "profiles", ""}, {"DELETE", "profiles?id=", ""}, {"DELETE", "profiles?id=missing", ""}, {"DELETE", "profiles?id={{profile}}", ""}, {"DELETE", "profiles?id={{profile}}", ""}, {"GET", "profiles", ""},
	}},
}

// TestRoutesMatchNode 讓 Node 路由與 Go 在同一個資料庫各用一個使用者處理相同的請求，
// 回應、寫入的每一列與稽核都要相同。
func TestRoutesMatchNode(t *testing.T) {
	s := testdb.New(t)
	user := func(site string, i int) string { return fmt.Sprintf("%s-user-%d-", site, i) }
	var requests []nodeRequest
	for i, c := range nodeCases {
		seed(t, s, user("node", i))
		seed(t, s, user("go", i))
		for _, r := range c.requests {
			requests = append(requests, nodeRequest{user("node", i), r[0], r[1], strings.ReplaceAll(r[2], "USER", user("node", i))})
		}
	}
	want := nodeAnswers(t, s, requests)
	e, next := newSite(t, s), 0
	statuses := map[int]int{}
	for i, c := range nodeCases {
		t.Run(c.name, func(t *testing.T) {
			me := user("go", i)
			saved := strings.NewReplacer("{{profile}}", "none", "{{session}}", "none")
			ids := map[string]any{"profile": "none", "session": "none"}
			for n, r := range c.requests {
				got := e.send(me, r[0], saved.Replace(r[1]), saved.Replace(strings.ReplaceAll(r[2], "USER", me)))
				if p, ok := got.Body["profile"].(obj); ok {
					ids["profile"] = p["id"]
				}
				if id, ok := got.Body["sessionId"]; ok {
					ids["session"] = id
				}
				saved = strings.NewReplacer("{{profile}}", ids["profile"].(string), "{{session}}", ids["session"].(string))
				node := want[next]
				next++
				statuses[got.Status]++
				if len(node.Body) == 0 && node.Status == 500 && got.Status == 500 {
					continue // 沒有攔截的錯誤，內容由框架決定
				}
				a, b := comparable(got.Body, me), comparable(node.Body, user("node", i))
				if got.Status != node.Status || !reflect.DeepEqual(a, b) {
					t.Errorf("第 %d 個請求 %s %s 不同\nGo   %d %s\nNode %d %s", n+1, r[0], r[1], got.Status, text(a), node.Status, text(b))
				}
			}
			got, node := snapshot(t, s, me), snapshot(t, s, user("node", i))
			if len(node) == 0 || len(got) != len(node) {
				t.Errorf("Go 存了 %d 列，Node 存了 %d 列", len(got), len(node))
			}
			for i := range min(len(got), len(node)) {
				if got[i] != node[i] {
					t.Fatalf("第 %d 列不同\nGo   %s\nNode %s", i, got[i], node[i])
				}
			}
		})
	}
	for _, status := range []int{200, 201, 400, 404, 500} {
		if statuses[status] == 0 {
			t.Errorf("沒有測到狀態碼 %d", status)
		}
	}
}

func TestProfileGolden(t *testing.T) {
	const csv = "日期,金額,摘要,支出,收入,1\n2026-09-01,-5,午餐,5,,x\n2026/09/02,7,\"a;b\",,7,y\n02/09/2026,(3),z,,,"
	parsed, refused := 0, 0
	for i, c := range golden.Load[struct {
		Source, Stored string
		Config         jsontext.Value
		Result         struct {
			Error *string
			Out   *struct {
				Rows    []imports.CSVRow
				Errors  []imports.CSVRowError
				Headers []string
			}
		}
	}](t, "reconciliation-profile") {
		v, err := parseJSON([]byte(c.Source))
		if (err != nil) != (c.Stored == "") {
			t.Fatalf("第 %d 筆 %s 是否為合法 JSON 的判斷不同：%v", i, c.Source, err)
		}
		if err == nil && string(appendJSON(nil, v)) != c.Stored {
			t.Fatalf("第 %d 筆 %s\nGo   %s\nNode %s", i, c.Source, appendJSON(nil, v), c.Stored)
		}
		config := "null"
		if o := profileConfig(c.Source); o != nil {
			config = string(appendJSON(nil, o))
		}
		if want, _ := parseJSON(c.Config); config != string(appendJSON(nil, want)) {
			t.Fatalf("第 %d 筆 %s 的設定\nGo   %s\nNode %s", i, c.Source, config, c.Config)
		}
		if c.Result.Error == nil && c.Result.Out == nil {
			continue
		}
		got, err := imports.ParseReconciliationCSV(csv, csvProfile(v))
		if c.Result.Error != nil {
			refused++
			if err == nil || err.Error() != *c.Result.Error {
				t.Fatalf("第 %d 筆 %s\nGo   %v\nNode %s", i, c.Source, err, *c.Result.Error)
			}
			continue
		}
		parsed++
		want := c.Result.Out
		if err != nil || show([]any{got.Rows, got.Errors, got.Headers}) != show([]any{want.Rows, want.Errors, want.Headers}) {
			t.Fatalf("第 %d 筆 %s\nGo   %v %s\nNode %s", i, c.Source, err, show(got), show(want))
		}
	}
	if parsed < 300 || refused < 300 {
		t.Errorf("案例不夠平均：可解析 %d 筆，拒絕 %d 筆", parsed, refused)
	}
}
