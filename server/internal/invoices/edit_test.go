package invoices

import (
	"fmt"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func (s *site) patch(id string, body any, status int) obj {
	s.t.Helper()
	return s.call("u1", "PATCH", "/api/invoices/"+id, body, status)
}

// load 連線後匯入一頁發票。
func (s *site) load(rows ...obj) {
	s.t.Helper()
	s.provider.pages = [][]obj{rows}
	s.connect("u1")
	s.sync("u1")
}

func (s *site) candidates(id, query string) string {
	s.t.Helper()
	var out []any
	for _, v := range s.call("u1", "GET", "/api/invoices/"+id+"/candidates"+query, nil, 200)["candidates"].([]any) {
		out = append(out, v.(obj)["id"])
	}
	return fmt.Sprint(out)
}

func (s *site) refuse(id string, body any, status int, code string) {
	s.t.Helper()
	if got := s.patch(id, body, status); got["code"] != code {
		s.t.Errorf("%v 得到 %v，應為 %s", body, got, code)
	}
}

// 一筆支出只能綁一張發票。綁定、解除、修改交易之後，其他發票要跟著重新配對。
func TestBinding(t *testing.T) {
	s := newSite(t)
	s.expense("u1", "pay", "2026-11-08", 120)
	s.expense("u1", "x", "2026-11-07", 150)
	s.expense("u1", "y", "2026-11-07", 150)
	s.expense("u2", "foreign", "2026-11-08", 120)
	for id, change := range map[string]string{
		"usd": "currency = 'USD'", "fee": "is_fx_fee = 1", "income": "type = 'income'", "cents": "amount = 120.5",
	} {
		s.expense("u1", id, "2026-11-08", 999)
		testdb.Exec(t, s.db, "UPDATE transactions SET "+change+" WHERE id = $1", id)
	}
	s.load(receipt(1, "2026-11-08", 150, item("食材", "100"), item("紙巾", "50")), receipt(2, "2026-11-07", 150))
	voucher, twin := s.invoice(1), s.invoice(2)

	if a, b := s.detail(voucher)["matchReason"], s.detail(twin)["matchReason"]; a != "no_match" || b != "multiple_matches" {
		t.Errorf("沒有配對的原因是 %v、%v", a, b)
	}
	if got := s.candidates(voucher, ""); got != "[pay]" {
		t.Errorf("候選支出 %s", got)
	}
	if got := s.candidates(voucher, "?date=2026-11-07"); got != "[y x]" {
		t.Errorf("換一天的候選支出 %s", got)
	}
	s.call("u1", "GET", "/api/invoices/"+voucher+"/candidates?date=2026-11-31", nil, 400)

	for _, id := range []string{"foreign", "usd", "fee", "income", "cents", "missing"} {
		s.refuse(voucher, obj{"transactionId": id}, 404, "NotFound")
	}
	for _, id := range []any{"", 1, strings.Repeat("x", 129)} {
		s.refuse(voucher, obj{"transactionId": id}, 400, "ValidationError")
	}
	s.refuse(voucher, obj{"transactionId": "pay", "voucherAmount": 30}, 400, "ValidationError")
	s.refuse(voucher, obj{"transactionId": "pay", "items": []obj{}}, 400, "ValidationError")
	s.refuse(voucher, obj{"transactionId": nil, "itemCategories": []obj{}}, 400, "ValidationError")
	if d := s.detail(voucher); d["bindingStatus"] != "unlinked" {
		t.Errorf("被拒絕後仍改了綁定：%v", d)
	}

	bound := s.patch(voucher, obj{"transactionId": "pay"}, 200)
	if bound["paidAmount"] != 120.0 || bound["allocationStatus"] != "ready" || column(bound, "netAmount") != "[80 40]" || bound["matchReason"] != nil {
		t.Errorf("綁定得到 %v", bound)
	}
	s.refuse(twin, obj{"transactionId": "pay"}, 409, "InvoiceAlreadyLinked")

	// 金額改變後要重新確認，綁定時的金額才算數。
	testdb.Exec(t, s.db, "UPDATE transactions SET amount = 151 WHERE id = 'pay'")
	if d := s.detail(voucher); d["allocationStatus"] != "pending" || column(d, "netAmount") != "[<nil> <nil>]" {
		t.Errorf("金額改變後得到 %v", d)
	}
	if d := s.patch(voucher, obj{"transactionId": "pay"}, 200); column(d, "netAmount") != "[101 50]" {
		t.Errorf("重新綁定得到 %v", d)
	}
	testdb.Exec(t, s.db, "UPDATE transactions SET amount = 120 WHERE id = 'pay'")
	s.patch(voucher, obj{"transactionId": "pay"}, 200)

	testdb.Exec(t, s.db, "UPDATE transactions SET amount = 149 WHERE id = 'y'")
	if d := s.detail(twin); d["transactionId"] != "x" {
		t.Errorf("只剩一筆符合時沒有自動配對：%v", d)
	}
	testdb.Exec(t, s.db, "UPDATE transactions SET type = 'income' WHERE id = 'x'")
	if d := s.detail(twin); d["bindingStatus"] != "unlinked" {
		t.Errorf("改成收入後仍綁定：%v", d)
	}

	s.load(receipt(3, "2026-11-08", 120))
	if d := s.detail(s.invoice(3)); d["matchReason"] != "no_match" {
		t.Errorf("支出已被綁走，卻得到 %v", d)
	}
	if d := s.patch(voucher, obj{"transactionId": nil}, 200); d["matchReason"] != "released" || d["paidAmount"] != nil {
		t.Errorf("解除綁定得到 %v", d)
	}
	if d := s.detail(s.invoice(3)); d["transactionId"] != "pay" {
		t.Errorf("空出來的支出沒有配給另一張：%v", d)
	}
}

// 全額禮券折抵的發票沒有支出可綁，取消後才重新配對。
func TestFullyCoveredByVoucher(t *testing.T) {
	s := newSite(t)
	s.category("u1", "food", "食品", "expense")
	s.load(receipt(2, "2026-11-06", 120, item("食材", "100")), receipt(5, "2026-11-09", 0, item("贈品", "0")))
	id := s.invoice(2)
	edit := func(voucher any, covered any) obj {
		line := s.detail(id)["items"].([]any)[0].(obj)
		out := obj{"allocationMethod": "proportional", "voucherAmount": voucher, "items": []obj{{"id": line["id"], "categoryId": "food", "manualAmount": nil}}}
		if covered != nil {
			out["fullyVoucherCovered"] = covered
		}
		return out
	}
	if d := s.patch(id, edit(120, nil), 200); d["paidAmount"] != nil || d["voucherAmount"] != 120.0 {
		t.Errorf("只填折抵金額得到 %v", d)
	}
	s.refuse(id, edit(119, true), 400, "ValidationError")
	s.refuse(id, edit(nil, true), 400, "ValidationError")
	d := s.patch(id, edit(120, true), 200)
	if d["paidAmount"] != 0.0 || d["matchReason"] != "fully_covered" || d["allocationStatus"] != "ready" || column(d, "netAmount") != "[0]" {
		t.Errorf("全額折抵得到 %v", d)
	}
	s.expense("u1", "late", "2026-11-06", 120)
	s.expense("u1", "again", "2026-11-06", 120)
	if d := s.patch(id, edit(120, nil), 200); d["matchReason"] != "fully_covered" { // 沒有傳就維持原本的設定
		t.Errorf("之後新增支出得到 %v", d)
	}
	s.refuse(id, obj{"transactionId": "late"}, 409, "InvoiceFullyVoucherCovered")
	if got := s.candidates(id, ""); got != "[]" {
		t.Errorf("全額折抵仍有候選支出 %s", got)
	}
	if d := s.patch(id, edit(120, false), 200); d["matchReason"] != "multiple_matches" {
		t.Errorf("取消折抵得到 %v", d)
	}
	testdb.Exec(t, s.db, "DELETE FROM transactions WHERE id = 'again'")
	if d := s.detail(id); d["transactionId"] != "late" || d["allocationStatus"] != "pending" || d["unallocatedAmount"] != 120.0 {
		t.Errorf("只剩一筆後得到 %v", d)
	}
	s.refuse(id, edit(120, true), 400, "ValidationError") // 已經綁定支出就不能標成全額折抵

	free := s.detail(s.invoice(5))
	if free["allocationStatus"] != "ready" || column(free, "netAmount") != "[0]" {
		t.Errorf("零元發票得到 %v", free)
	}
}

// 手動分攤要剛好等於實付金額。只改分類時，其他設定都不能變。
func TestManualAllocation(t *testing.T) {
	s := newSite(t)
	for _, name := range []string{"food", "home"} {
		s.category("u1", name, name, "expense")
	}
	s.category("u1", "salary", "薪資", "income")
	s.category("u2", "theirs", "他人分類", "expense")
	s.expense("u1", "pay", "2026-11-08", 120)
	s.load(receipt(4, "2026-11-08", 150, item("食材", "100"), item("紙巾", "50")))
	id := s.invoice(4)
	items := s.detail(id)["items"].([]any)
	a, b := items[0].(obj)["id"], items[1].(obj)["id"]
	line := func(id, category, amount any) obj {
		return obj{"id": id, "categoryId": category, "manualAmount": amount}
	}
	edit := func(rows ...obj) obj { return obj{"allocationMethod": "manual", "voucherAmount": 30, "items": rows} }
	pick := func(id, category any) obj { return obj{"id": id, "categoryId": category} }
	pay := func(amount int) {
		t.Helper()
		testdb.Exec(t, s.db, "UPDATE transactions SET amount = $1 WHERE id = 'pay'", amount)
	}

	s.refuse(id, edit(line(a, "food", 90), line(b, "home", 30)), 400, "InvoiceAllocationTotal") // 還沒綁定
	if d := s.patch(id, edit(line(a, "food", nil), line(b, "home", nil)), 200); d["allocationStatus"] != "unlinked" {
		t.Errorf("綁定前只填分類得到 %v", d)
	}
	s.patch(id, obj{"transactionId": "pay"}, 200)
	s.refuse(id, edit(line(a, "food", 99), line(b, "home", 30)), 400, "InvoiceAllocationTotal")
	s.refuse(id, edit(line(a, "food", 120), line(b, "home", nil)), 400, "InvoiceAllocationTotal")
	d := s.patch(id, edit(line(a, "food", 90), line(b, "home", 30)), 200)
	if d["allocationStatus"] != "ready" || d["voucherAmount"] != 30.0 || column(d, "netAmount") != "[90 30]" {
		t.Errorf("手動分攤得到 %v", d)
	}

	pay(151)
	d = s.patch(id, obj{"itemCategories": []obj{pick(b, "food")}}, 200)
	if d["allocationStatus"] != "pending" || column(d, "netAmount") != "[<nil> <nil>]" || column(d, "categoryId") != "[food food]" {
		t.Errorf("只改分類卻接受了新的金額：%v", d)
	}
	pay(120)
	d = s.patch(id, obj{"itemCategories": []obj{pick(b, "home")}}, 200)
	if d["allocationStatus"] != "ready" || column(d, "manualAmount") != "[90 30]" {
		t.Errorf("金額改回來後得到 %v", d)
	}

	// 同一個請求只能改一種設定，內容有問題就整個拒絕。
	for _, body := range []any{
		obj{}, obj{"allocationMethod": "manual"}, edit()["items"],
		obj{"itemCategories": []obj{}}, obj{"itemCategories": "x"}, obj{"itemCategories": []any{nil}},
		obj{"itemCategories": []obj{pick(a, "food"), pick(a, "home")}}, obj{"itemCategories": []obj{{"id": a}}},
		obj{"itemCategories": []obj{line(a, "food", 1)}}, obj{"itemCategories": []obj{pick("", "food")}},
		obj{"itemCategories": []obj{pick(a, "")}}, obj{"itemCategories": []obj{pick(a, "salary")}},
		obj{"itemCategories": []obj{pick(a, "theirs")}}, obj{"itemCategories": []obj{pick(a, "food")}, "voucherAmount": 0},
		edit(line(a, "salary", 90), line(b, "home", 30)), edit(line(a, "food", -1), line(b, "home", 121)),
		edit(line(a, "food", 89.5), line(b, "home", 30.5)), edit(line(a, "food", "90"), line(b, "home", 30)),
		obj{"allocationMethod": "manual", "items": []obj{line(a, nil, 90), line(b, nil, 30)}},
		obj{"allocationMethod": "manual", "voucherAmount": -1, "items": []obj{line(a, nil, 90), line(b, nil, 30)}},
		obj{"allocationMethod": "other", "voucherAmount": nil, "items": []obj{line(a, nil, 90), line(b, nil, 30)}},
		obj{"allocationMethod": "manual", "voucherAmount": nil, "fullyVoucherCovered": 1, "items": []obj{line(a, nil, 90), line(b, nil, 30)}},
	} {
		s.patch(id, body, 400)
	}
	for _, body := range []obj{
		{"itemCategories": []obj{pick("missing", "food")}}, edit(line(a, "food", 120)),
		edit(line(a, "food", 90), line(a, "home", 30)), edit(line(a, "food", 90), line("missing", "home", 30)),
	} {
		s.refuse(id, body, 409, "InvoiceItemsChanged")
	}
	d = s.detail(id)
	if column(d, "categoryId") != "[food home]" || column(d, "manualAmount") != "[90 30]" || d["voucherAmount"] != 30.0 {
		t.Errorf("被拒絕的修改留下了痕跡：%v", d)
	}

	// 解除綁定後保留填好的金額，原封不動送回來時不必重填。
	s.patch(id, obj{"transactionId": nil}, 200)
	if d := s.patch(id, edit(line(a, "home", 90), line(b, "home", 30)), 200); column(d, "manualAmount") != "[90 30]" || d["bindingStatus"] != "unlinked" {
		t.Errorf("解除綁定後得到 %v", d)
	}
	s.refuse(id, edit(line(a, "home", 80), line(b, "home", 40)), 400, "InvoiceAllocationTotal")
}

// 報表依品項的分類統計。只有分攤完成、計入統計的台幣支出才拆開。
func TestCategoryShares(t *testing.T) {
	s := newSite(t)
	s.category("u1", "food", "食品", "expense")
	s.expense("u1", "pay", "2026-11-08", 120)
	s.expense("u1", "partial", "2026-11-09", 120)
	s.load(receipt(1, "2026-11-08", 120, item("食材", "100"), item("紙巾", "50")), receipt(2, "2026-11-09", 120, item("食材", "100")))
	first := s.detail(s.invoice(1))["items"].([]any)[0].(obj)["id"]
	s.patch(s.invoice(1), obj{"itemCategories": []obj{{"id": first, "categoryId": "food"}}}, 200)

	shares := func(from, to string) string {
		t.Helper()
		out, err := CategoryShares(t.Context(), s.db.Pool, "u1", from, to)
		if err != nil {
			t.Fatal(err)
		}
		text := ""
		for id, rows := range out {
			text += id
			for _, r := range rows {
				text += fmt.Sprintf(" %s=%d", deref(r.CategoryID), r.Amount)
			}
		}
		return text
	}
	const split = "pay food=80 =40"
	for _, c := range [][3]string{
		{"", "", split}, {"2026-11-08", "2026-11-08", split}, {"2026-11-09", "", ""}, {"", "2026-11-07", ""},
	} {
		if got := shares(c[0], c[1]); got != c[2] {
			t.Errorf("%s 到 %s 得到 %q，應為 %q", c[0], c[1], got, c[2])
		}
	}
	for _, change := range [][2]string{
		{"UPDATE transactions SET exclude_from_stats = 1", "UPDATE transactions SET exclude_from_stats = 0"},
		{"UPDATE transactions SET amount = 100", "UPDATE transactions SET amount = 120"}, // 和綁定時的金額不同
	} {
		testdb.Exec(t, s.db, change[0]+" WHERE id = 'pay'")
		if got := shares("", ""); got != "" {
			t.Errorf("%s 之後仍拆成 %q", change[0], got)
		}
		testdb.Exec(t, s.db, change[1]+" WHERE id = 'pay'")
	}
	testdb.Exec(t, s.db, "UPDATE categories SET type = 'income' WHERE id = 'food'") // 不再是支出分類，沿用交易的分類
	if got := shares("", ""); got != "pay =80 =40" {
		t.Errorf("分類改成收入後得到 %q", got)
	}
}

// 發票只屬於本人的個人帳本。
func TestInvoicesArePersonal(t *testing.T) {
	s := newSite(t)
	s.load(receipt(1, "2026-11-08", 150), receipt(2, "2026-11-07", 150))
	id := s.invoice(1)
	s.call("u2", "GET", "/api/invoices/"+id, nil, 404)
	s.call("u2", "PATCH", "/api/invoices/"+id, obj{"transactionId": nil}, 404)
	s.call("u2", "GET", "/api/invoices/"+id+"/candidates", nil, 404)
	if got := s.call("u2", "GET", "/api/invoices", nil, 200)["counts"]; fmt.Sprint(got) != "map[linked:0 pending:0 total:0 unlinked:0]" {
		t.Errorf("別人的清單得到 %v", got)
	}

	testdb.User(t, s.db, "shared-data")
	testdb.Exec(t, s.db, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at)
		VALUES ('shared', '共用', 'u1', 'shared-data', 'Asia/Taipei', 1, 1)`)
	testdb.Exec(t, s.db, "INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ('shared', 'u1', 'owner', 1)")
	for _, c := range [][2]string{
		{"GET", "/api/invoices"}, {"GET", "/api/invoices/" + id}, {"PATCH", "/api/invoices/" + id}, {"POST", "/api/invoices/sync"},
		{"GET", "/api/invoices/settings"}, {"PUT", "/api/invoices/settings"}, {"DELETE", "/api/invoices/settings"},
		{"GET", "/api/invoices/" + id + "/candidates"},
	} {
		if w := s.Do("u1", c[0], c[1], `{}`, "X-Ledger-Id", "shared"); w.Code != 403 || !strings.Contains(w.Body.String(), "PersonalLedgerRequired") {
			t.Errorf("共用帳本 %s %s 得到 %d %s", c[0], c[1], w.Code, w.Body)
		}
		if w := s.Do("", c[0], c[1], `{}`); w.Code != 401 {
			t.Errorf("沒有登入 %s %s 得到 %d", c[0], c[1], w.Code)
		}
	}
	for _, c := range [][2]string{{"PATCH", "settings"}, {"GET", "sync"}, {"PATCH", "sync"}} {
		if w := s.Do("u1", c[0], "/api/invoices/"+c[1], `{}`); w.Code != 405 || w.Body.Len() > 0 {
			t.Errorf("%s %s 得到 %d %s", c[0], c[1], w.Code, w.Body)
		}
	}
}

func TestList(t *testing.T) {
	s := newSite(t)
	s.expense("u1", "a", "2026-11-05", 10)
	s.load(receipt(1, "2026-11-05", 10), receipt(2, "2026-11-07", 20), receipt(3, "2026-11-06", 30))
	for query, want := range map[string]string{
		"": "[2 3 1]", "?bindingStatus=linked": "[1]", "?bindingStatus=unlinked": "[2 3]",
		"?limit=2": "[2 3]", "?limit=2&page=2": "[1]", "?page=9": "[]", "?limit=%201e2%20": "[2 3 1]",
	} {
		got := s.call("u1", "GET", "/api/invoices"+query, nil, 200)
		order := []string{}
		for _, v := range got["invoices"].([]any) {
			order = append(order, strings.TrimLeft(v.(obj)["invoiceNumber"].(string), "AB0"))
		}
		if fmt.Sprint(order) != want || fmt.Sprint(got["counts"]) != "map[linked:1 pending:2 total:3 unlinked:2]" {
			t.Errorf("%q 得到 %v %v，應為 %s", query, order, got["counts"], want)
		}
	}
	for _, query := range []string{"bindingStatus=", "bindingStatus=x", "page=0", "page=100001", "page=1.5", "page=", "limit=0", "limit=101", "limit=x"} {
		s.call("u1", "GET", "/api/invoices?"+query, nil, 400)
	}
}
