package export

import (
	"archive/zip"
	"bytes"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/xuri/excelize/v2"

	"github.com/es94111/AssetPilot/server/internal/audit"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type site struct {
	*testapi.API
	t  *testing.T
	db *store.Store
}

func newSite(t *testing.T) *site {
	t.Helper()
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	testdb.User(t, db, "u2")
	api := testapi.New(t, db, func(rt *httpapi.Router, d *core.Deps) {
		d.Audit = audit.New(audit.Options{Store: db, Env: d.Env, Now: d.Now, Log: d.Log})
		RegisterAccounts(rt, d)
		RegisterCategories(rt, d)
		RegisterTransactions(rt, d)
		RegisterReports(rt, d)
	})
	return &site{api, t, db}
}

func (s *site) get(path, name, contentType string) []byte {
	s.t.Helper()
	w := s.Do("u1", "GET", path, "")
	if w.Code != 200 || w.Header().Get("Content-Type") != contentType || w.Header().Get("Content-Disposition") != `attachment; filename="`+name+`"` {
		s.t.Fatalf("%s 得到 %d %v %.300s", path, w.Code, w.Header(), w.Body)
	}
	return w.Body.Bytes()
}

func (s *site) csv(path, name string) string {
	s.t.Helper()
	body, ok := strings.CutPrefix(string(s.get(path, name+"-20261223.csv", "text/csv; charset=utf-8")), "\ufeff")
	if !ok {
		s.t.Error("CSV 沒有 BOM，Excel 會顯示亂碼")
	}
	return strings.TrimSuffix(strings.ReplaceAll(body, "\r\n", "\n"), "\n")
}

// excel 把每個儲存格寫成顯示的內容，數字與日期前面加上 #。
func (s *site) excel(path, name string) string {
	s.t.Helper()
	body := s.get(path, name+"-20261223.xlsx", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
	book, err := excelize.OpenReader(bytes.NewReader(body))
	if err != nil {
		s.t.Fatal(err)
	}
	defer func() { _ = book.Close() }()
	rows, err := book.GetRows("Data")
	if err != nil {
		s.t.Fatal(err)
	}
	var out []string
	for r, row := range rows {
		cells := make([]string, len(row))
		for c, text := range row {
			at, _ := excelize.CoordinatesToCellName(c+1, r+1)
			kind, err := book.GetCellType("Data", at)
			formula, _ := book.GetCellFormula("Data", at)
			if err != nil || formula != "" {
				s.t.Errorf("%s 是公式：%s %v", at, formula, err)
			}
			if cells[c] = text; text != "" && kind != excelize.CellTypeInlineString {
				cells[c] = "#" + text
			}
		}
		out = append(out, strings.Join(cells, "|"))
	}
	return strings.Join(out, "\n")
}

func (s *site) audits(action string) string {
	s.t.Helper()
	return testdb.One[string](s.t, s.db, "SELECT COALESCE(string_agg(result || ' ' || metadata, chr(10) ORDER BY timestamp), '') FROM data_operation_audit_log WHERE action = $1 AND user_id = 'u1'", action)
}

func (s *site) want(name, got, want string) {
	s.t.Helper()
	if got != want {
		s.t.Errorf("%s\n得到：\n%s\n應為：\n%s", name, got, want)
	}
}

func TestTransactions(t *testing.T) {
	s := newSite(t)
	for _, sql := range []string{
		"INSERT INTO accounts (id, user_id, name) VALUES ('bank', 'u1', '銀行'), ('cash', 'u1', '現金')",
		"INSERT INTO categories (id, user_id, name, type, parent_id) VALUES ('food', 'u1', '飲食', 'expense', ''), ('lunch', 'u1', '午餐', 'expense', 'food')",
		"INSERT INTO transaction_tags (id, user_id, name, name_key, color, is_active, created_at, updated_at) VALUES ('b', 'u1', '乙', '乙', '#112233', 1, 1, 1), ('a', 'u1', 'A', 'a', '#112233', 1, 1, 1)",
		`INSERT INTO transactions (id, user_id, type, amount, currency, original_amount, fx_rate, twd_amount, fx_fee, date, category_id, account_id, transfer_to_account_id, note, tags, exclude_from_stats, created_at)
			VALUES ('1', 'u1', 'expense', 1234.56, 'USD', 40, '30.864', 1234.56, 5, '2026-08-14', 'lunch', 'bank', '', '=cmd|'' /c calc''!A0', '[]', 1, 1),
				('2', 'u1', 'transfer_out', 5, 'TWD', 0, NULL, 0, NULL, '2026-08-15', 'food', 'bank', 'cash', '含"引號,和逗號', '["舊"]', 0, 2),
				('3', 'u1', 'income', 7, NULL, NULL, '1', NULL, 0, '2026-08-01', NULL, NULL, NULL, NULL, NULL, 0, 3),
				('4', 'u2', 'income', 9, 'TWD', 9, '1', 9, 0, '2026-08-01', NULL, NULL, NULL, '別人的', '[]', 0, 4)`,
		"INSERT INTO transaction_tag_links (transaction_id, tag_id, user_id, created_at) VALUES ('1', 'b', 'u1', 1), ('1', 'a', 'u1', 1)",
	} {
		testdb.Exec(t, s.db, sql)
	}
	const path, title = "/api/transactions/export", "日期,類型,分類,金額,幣別,原始金額,匯率,台幣金額,匯兌手續費,帳戶,轉入帳戶,排除統計,標籤,備註,手續費原交易"
	const second = `2026-08-15,轉出,飲食,5,TWD,5,1,5,0,銀行,現金,否,"[""舊""]","含""引號,和逗號",`
	const first = `2026-08-14,支出,飲食 > 午餐,1234.56,USD,40,30.864,1234.56,5,銀行,,是,A|乙,'=cmd|' /c calc'!A0,`
	const third = "2026-08-01,收入,,7,TWD,7,1,7,0,,,否,[],,"
	s.want("CSV", s.csv(path, "transactions"), strings.Join([]string{title, second, first, third}, "\n"))
	s.want("日期範圍", s.csv(path+"?dateFrom=2026-08-14&dateTo=2026-08-14&format=other", "transactions"), title+"\n"+first)
	s.want("忽略看不懂的日期", s.csv(path+"?dateFrom=2026/08/14&dateTo=2026-08-01", "transactions"), title+"\n"+third)
	s.want("Excel", s.excel(path+"?format=xlsx&dateFrom=2026-08-14", "transactions"), strings.ReplaceAll(title, ",", "|")+`
#2026-08-15|轉出|飲食|#5.00|TWD|#5.00|#1.000000|#5.00|#0.00|銀行|現金|否|["舊"]|含"引號,和逗號
#2026-08-14|支出|飲食 > 午餐|#1,234.56|USD|#40.00|#30.864000|#1,234.56|#5.00|銀行||是|A|乙|'=cmd|' /c calc'!A0`)
	size := len("\ufeff"+strings.ReplaceAll(strings.Join([]string{title, second, first, third}, "\n"), "\n", "\r\n")) + 2
	if got, want := strings.SplitN(s.audits("export_transactions"), "\n", 2)[0], fmt.Sprintf(`success {"rows":3,"byteSize":%d,"dateFrom":"","dateTo":"","format":"csv"}`, size); got != want {
		t.Errorf("CSV 稽核 %s，應為 %s", got, want)
	}
	if got := s.audits("export_transactions"); !strings.HasSuffix(got, `success {"rows":2,"filename":"transactions-20261223.xlsx","dateFrom":"2026-08-14","dateTo":"","format":"xlsx"}`) {
		t.Errorf("Excel 稽核 %s", got)
	}
	if w := s.Do("", "GET", path, ""); w.Code != 401 {
		t.Errorf("沒有登入得到 %d", w.Code)
	}
}

func TestAccounts(t *testing.T) {
	s := newSite(t)
	testdb.Exec(t, s.db, `INSERT INTO accounts (id, user_id, name, category, account_type, initial_balance, currency, icon, exclude_from_total, linked_bank_id, overseas_fee_rate, note, created_at, updated_at, sort_order, is_active, statement_closing_day)
		VALUES ('card', 'u1', '信用卡', 'credit_card', '信用卡', 0, 'TWD', 'fa-card', 1, 'bank', 1.5, '@備註', '2026-08-14', 1786797296000, 2, 0, 15),
			('bank', 'u1', '銀行', 'bank', '銀行', -1000.5, NULL, NULL, 0, '', NULL, NULL, '2026-08-14T01:02:03.000Z', 0, 1, NULL, 40), ('x', 'u2', '別人的', '', '', 1, 'TWD', '', 0, '', 0, '', '', 0, 0, 1, NULL)`)
	const path = "/api/accounts/export"
	s.want("CSV", s.csv(path, "accounts"), `帳戶名稱,類別,帳戶類型,初始餘額,幣別,圖示,排除總資產,連結銀行帳戶,海外手續費率,備註,建立時間,更新時間,停用,結帳日
銀行,bank,銀行,-1000.5,TWD,fa-wallet,否,,,,2026-08-14T01:02:03.000Z,,否,
信用卡,credit_card,信用卡,0,TWD,fa-card,是,銀行,1.5,'@備註,2026-08-14,1786797296000,是,15`)
	s.want("Excel", s.excel(path+"?format=xlsx", "accounts"), `帳戶名稱|類別|帳戶類型|初始餘額|幣別|圖示|排除總資產|連結銀行帳戶|海外手續費率|備註|建立時間|更新時間|停用|結帳日
銀行|bank|銀行|#-1,000.50|TWD|fa-wallet|否||||||否
信用卡|credit_card|信用卡|#0.00|TWD|fa-card|是|銀行|#1.5000|'@備註|#2026-08-14|#2026-08-15 12:34:56|是|#15`)
	if got := s.audits("export_accounts"); !strings.Contains(got, `"format":"csv"}`) || !strings.HasSuffix(got, `success {"rows":2,"filename":"accounts-20261223.xlsx","format":"xlsx"}`) {
		t.Errorf("稽核 %s", got)
	}
}

func TestCategories(t *testing.T) {
	s := newSite(t)
	testdb.Exec(t, s.db, `INSERT INTO categories (id, user_id, name, type, color, parent_id, sort_order)
		VALUES ('sub', 'u1', '早餐', 'expense', '#112233', 'food', 0), ('food', 'u1', '飲食', 'expense', '#abc', NULL, 2), ('pay', 'u1', '薪資', 'income', 'red', '', 1),
			('lost', 'u1', '孤兒', 'expense', '', 'theirs', 1), ('theirs', 'u2', '別人的', 'expense', '#000000', '', 0)`)
	const want = "類型,分類名稱,上層分類,顏色\n收入,薪資,,red\n支出,飲食,,#AABBCC\n支出,早餐,飲食,#112233\n支出,孤兒,,"
	const path = "/api/categories/export"
	s.want("CSV", s.csv(path, "categories"), want)
	s.want("Excel", s.excel(path+"?format=xlsx", "categories"), strings.TrimRight(strings.ReplaceAll(want, ",", "|"), "|"))
}

// 報表只列出有金額的分類，由大到小，最後一列是合計。金額要和畫面上選的幣別一致。
func TestReports(t *testing.T) {
	s := newSite(t)
	testdb.Exec(t, s.db, `INSERT INTO categories (id, user_id, name, type, parent_id) VALUES ('food', 'u1', '飲食', 'expense', ''),
		('lunch', 'u1', '午餐, 外帶', 'expense', 'food'), ('bus', 'u1', '=公車', 'expense', ''), ('pay', 'u1', '薪資', 'income', '')`)
	testdb.Exec(t, s.db, `INSERT INTO transactions (id, user_id, type, amount, date, category_id, exclude_from_stats) VALUES
		('a', 'u1', 'expense', 320, '2026-12-01', 'lunch', 0), ('b', 'u1', 'expense', 960, '2026-12-20', 'bus', 0), ('c', 'u1', 'expense', 50, '2026-12-21', NULL, 0),
		('hidden', 'u1', 'expense', 7, '2026-12-21', 'bus', 1), ('d', 'u1', 'income', 1000, '2026-12-05', 'pay', 0),
		('theirs', 'u2', 'expense', 1, '2026-12-05', NULL, 0), ('old', 'u1', 'expense', 8, '2026-11-30', 'bus', 0)`)
	testdb.Exec(t, s.db, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd, is_manual, updated_at) VALUES ('u1', 'USD', 32, 1, 1767225600000)")
	const path, head = "/api/reports/export", "期間起始,期間結束,類型,上層分類,分類,金額,幣別,匯率來源,匯率時間\n"
	table := func(period, tail string, rows ...string) string {
		return head + period + "," + strings.Join(rows, ","+tail+"\n"+period+",") + "," + tail
	}
	s.want("本月支出", s.csv(path, "reports"), table("2026-12-01,2026-12-31,支出", "TWD,TWD（既有基準）,無須換算",
		"'=公車,（其他）,960", `飲食,"午餐, 外帶",320`, "未分類,（其他）,50", ",合計,1330"))
	s.want("美元收入", s.csv(path+"?type=income&baseCurrency=usd&from=2026-12-01&to=2026-12-23", "reports"),
		table("2026-12-01,2026-12-23,收入", "USD,手動輸入匯率,2026-01-01T00:00:00.000Z", "薪資,（其他）,31.25", ",合計,31.25"))
	s.want("看不懂的條件", s.csv(path+"?type=transfer_in&from=2026/11/01&to=x", "reports"), s.csv(path, "reports"))
	s.want("沒有資料", s.csv(path+"?to=2020-02-29", "reports"), table("2020-02-01,2020-02-29,支出", "TWD,TWD（既有基準）,無須換算", ",合計,0"))
	for query, want := range map[string]string{
		"?baseCurrency=x":                `{"error":"不是有效的 ISO 4217 幣別代碼","code":"InvalidCurrency"}`,
		"?baseCurrency=ZMW":              `{"error":"無法取得 ZMW 匯率，請先於匯率設定新增","code":"RateUnavailable","baseCurrency":"ZMW"}`,
		"?from=2026-12-02&to=2026-12-01": `{"error":"起始日不可晚於結束日"}`,
	} {
		if w := s.Do("u1", "GET", path+query, ""); w.Code != 400 || w.Body.String() != want {
			t.Errorf("%s 得到 %d %s", query, w.Code, w.Body)
		}
	}
	size := len("\ufeff") + len(strings.ReplaceAll(s.csv(path+"?baseCurrency=USD", "reports")+"\n", "\n", "\r\n"))
	audits := strings.Split(s.audits("export_reports"), "\n")
	s.want("稽核", audits[len(audits)-1], fmt.Sprintf(`success {"rows":4,"byteSize":%d,"dateFrom":"2026-12-01","dateTo":"2026-12-31","filename":"reports-20261223.csv","scope":"personal","filterParams":{"type":"expense","baseCurrency":"USD","rateSource":"手動輸入匯率"}}`, size))
}

// 超過一頁的資料要完整，而且稽核記錄實際的列數。取消下載時不能記成成功。
func TestLargeExport(t *testing.T) {
	s := newSite(t)
	testdb.Exec(t, s.db, `INSERT INTO transactions (id, user_id, type, amount, date, note, created_at)
		SELECT 'tx-' || lpad(n::text, 5, '0'), 'u1', 'expense', n, '2026-01-01', n::text, 1 FROM generate_series(1, 2500) n`)
	const path = "/api/transactions/export?format=xlsx"
	rows := strings.Split(s.excel(path, "transactions"), "\n")
	if len(rows) != 2501 || !strings.HasSuffix(rows[1], "|2500") || !strings.HasSuffix(rows[2500], "|1") {
		t.Fatalf("有 %d 列，第一筆 %s，最後 %s", len(rows), rows[1], rows[len(rows)-1])
	}
	if got := s.audits("export_transactions"); !strings.HasPrefix(got, `success {"rows":2500,`) {
		t.Errorf("稽核 %s", got)
	}
	s.ServeHTTP(gone{httptest.NewRecorder()}, s.Request("u1", "GET", path, ""))
	if got := s.audits("export_transactions"); strings.Count(got, "success") != 1 || !strings.Contains(got, "cancelled {") {
		t.Errorf("取消後的稽核 %s", got)
	}
}

// gone 模擬使用者已經中斷連線。
type gone struct{ http.ResponseWriter }

func (gone) Write([]byte) (int, error) { return 0, io.ErrClosedPipe }

// 讀到一半失敗時回報錯誤，不能送出缺資料的檔案，也不能留下成功的稽核。
func TestFailureSendsNothing(t *testing.T) {
	s := newSite(t)
	failure := errors.New("資料庫中斷")
	rows := func(yield func([]any, error) bool) { _ = yield([]any{"a"}, nil) && yield(nil, failure) }
	if _, err := writeWorkbook(io.Discard, []Column{{Header: "欄"}}, rows); !errors.Is(err, failure) {
		t.Errorf("得到 %v", err)
	}
	testdb.Exec(t, s.db, "ALTER TABLE transactions RENAME TO gone")
	for _, format := range []string{"csv", "xlsx"} {
		if w := s.Do("u1", "GET", "/api/transactions/export?format="+format, ""); w.Code != 500 || w.Header().Get("Content-Disposition") != "" {
			t.Errorf("%s 得到 %d %v", format, w.Code, w.Header())
		}
	}
	if got := s.audits("export_transactions"); got != "" {
		t.Errorf("失敗仍留下稽核 %s", got)
	}
}

// 對應 xlsxExport.test.ts 的型別轉換。
func TestValues(t *testing.T) {
	for _, c := range []struct {
		in   any
		kind Kind
		want any
	}{
		{"2026-08-14", Date, 46248.0}, {" 1970-01-01 ", Date, 25569.0}, {"2026-02-30", Date, nil}, {"2026-8-4", Date, nil}, {"", Date, nil}, {nil, Date, nil}, {20260814.0, Date, nil}, {"2026-08-14T00:00:00.000Z", Date, nil},
		{int64(1786797296000), DateTime, 46249.524259259255}, {"2026-08-15T12:34:56.000Z", DateTime, 46249.524259259255}, {"2026-08-15T20:34:56+08:00", DateTime, 46249.524259259255}, {"2026-08-14", DateTime, 46248.0}, {"not-a-date", DateTime, nil}, {"", DateTime, nil}, {9e15, DateTime, nil},
		{"1234.56", Number, 1234.56}, {0, Number, 0.0}, {"-5", Number, -5.0}, {"", Number, nil}, {nil, Number, nil}, {"x", Number, nil}, {"Infinity", Number, nil}, {new(2.5), Number, 2.5}, {(*float64)(nil), Number, nil},
		{"=1+1", Text, "'=1+1"}, {"+1", Text, "'+1"}, {"-1", Text, "'-1"}, {"@SUM(A1)", Text, "'@SUM(A1)"}, {"晚餐 -100", Text, "晚餐 -100"}, {"", Text, nil}, {nil, Text, nil}, {12.5, Text, "12.5"}, {new("文字"), Text, "文字"}, {(*string)(nil), Text, nil},
	} {
		if got := value(c.in, c.kind); got != c.want {
			t.Errorf("value(%v, %d) = %v，應為 %v", c.in, c.kind, got, c.want)
		}
	}
}

// 用另一個套件讀回，確認特殊字元、超過 26 欄與完整的數值都沒有走樣。
func TestWorkbookRoundTrip(t *testing.T) {
	texts := []string{"<b>&\"'", " 前後空白 ", "第一行\n第二行", "🌕表情", "]]>", "0012"}
	columns, row := make([]Column, 30), make([]any, 30)
	for i := range columns {
		columns[i] = Column{Header: fmt.Sprint("欄", i)}
		row[i] = texts[i%len(texts)]
	}
	columns[27], row[27] = Column{Header: "數字", Kind: Number, Format: `0.00"元"`}, 46249.524259259255
	var file bytes.Buffer
	n, err := writeWorkbook(&file, columns, func(yield func([]any, error) bool) { yield(row, nil) })
	if err != nil || n != 1 {
		t.Fatal(n, err)
	}
	content := file.Bytes()
	book, err := excelize.OpenReader(bytes.NewReader(content))
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = book.Close() }()
	for i := range columns {
		at, _ := excelize.CoordinatesToCellName(i+1, 2)
		got, err := book.GetCellValue("Data", at)
		want := fmt.Sprint(row[i])
		if i == 27 {
			want = "46249.52元"
		}
		if err != nil || got != want {
			t.Errorf("%s 讀回 %q %v，應為 %q", at, got, err, want)
		}
	}
	// excelize 讀取時也會縮短數字，所以直接看檔案內容。
	z, err := zip.NewReader(bytes.NewReader(content), int64(len(content)))
	if err != nil {
		t.Fatal(err)
	}
	f, err := z.Open("xl/worksheets/sheet1.xml")
	if err != nil {
		t.Fatal(err)
	}
	sheet, err := io.ReadAll(f)
	if err != nil || !strings.Contains(string(sheet), "<v>46249.524259259255</v>") {
		t.Errorf("數值被縮短了 %v", err)
	}
}
