package invoices

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/keyring"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 兩種放結果的方式都要讀得懂，而且全部頁面都取得才匯入。
func TestSyncImportsEveryPage(t *testing.T) {
	for _, text := range []bool{false, true} {
		s := newSite(t)
		s.provider.text = text
		s.provider.pages = [][]obj{
			{receipt(1, "2026-11-05", 120, item("食材", "100"), item("紙巾", "50")), receipt(2, "2026-11-06", 120, item("食材", "100"))},
			{receipt(3, "2026-11-07", 150), receipt(5, "2026-11-09", 0)},
		}
		s.expense("u1", "paired", "2026-11-05", 120)
		s.connect("u1")

		s.provider.fail = 2
		if got := s.call("u1", "POST", "/api/invoices/sync", obj{}, 502); got["code"] != "InvoiceProviderUnavailable" {
			t.Errorf("第二頁失敗得到 %v", got)
		}
		if n := testdb.One[int](t, s.db, "SELECT count(*) FROM expense_invoices"); n != 0 {
			t.Errorf("只拿到一半時匯入了 %d 張", n)
		}
		s.provider.fail = 0
		if got := s.sync("u1"); got["period"] != "11512" || got["imported"] != 4.0 || got["alreadyImported"] != 0.0 || got["matched"] != 1.0 {
			t.Errorf("文字=%v：第一次同步得到 %v", text, got)
		}
		before := s.provider.calls["get_current_invoice_period"]
		if got := s.call("u1", "POST", "/api/invoices/sync", obj{"period": "11512"}, 200); got["imported"] != 0.0 || got["alreadyImported"] != 4.0 {
			t.Errorf("重新同步得到 %v", got)
		}
		if n := s.provider.calls["get_current_invoice_period"] - before; n != 1 {
			t.Errorf("指定期別時查了 %d 次目前期別", n)
		}
		linked := s.detail(s.invoice(1))
		if linked["transactionId"] != "paired" || linked["allocationStatus"] != "ready" || column(linked, "netAmount") != "[80 40]" {
			t.Errorf("自動配對得到 %v", linked)
		}
		if free := s.detail(s.invoice(5)); free["paidAmount"] != 0.0 || free["bindingStatus"] != "unlinked" {
			t.Errorf("零元發票得到 %v", free)
		}
	}
}

// 發票存摺出錯時分清楚原因，而且一張都不匯入。
func TestProviderFailures(t *testing.T) {
	one := receipt(1, "2026-11-05", 120)
	for name, c := range map[string]struct {
		change func(*invos)
		status int
		code   string
	}{
		"金鑰被拒絕":   {func(f *invos) { f.status = 401 }, 422, "InvoiceProviderAuthorization"},
		"沒有權限":    {func(f *invos) { f.status = 403 }, 422, "InvoiceProviderAuthorization"},
		"查詢太頻繁":   {func(f *invos) { f.status = 429 }, 503, "InvoiceProviderRateLimit"},
		"服務故障":    {func(f *invos) { f.status = 500 }, 502, "InvoiceProviderUnavailable"},
		"轉到別的網址":  {func(f *invos) { f.status = 307 }, 502, "InvoiceProviderUnavailable"},
		"工具回報錯誤":  {func(f *invos) { f.toolError = true }, 502, "InvoiceProviderFormat"},
		"總數比實際多":  {func(f *invos) { f.paging = obj{"total_count": 9} }, 502, "InvoiceProviderFormat"},
		"總數比實際少":  {func(f *invos) { f.paging = obj{"total_count": 1} }, 502, "InvoiceProviderFormat"},
		"頁碼不對":    {func(f *invos) { f.paging = obj{"current_page": 7} }, 502, "InvoiceProviderFormat"},
		"同一張出現兩次": {func(f *invos) { f.pages = [][]obj{{one}, {one}} }, 502, "InvoiceProviderFormat"},
		"有一張看不懂":  {func(f *invos) { f.pages = [][]obj{{one, {"invoice_number": "?"}}} }, 502, "InvoiceProviderFormat"},
		"沒有分頁資訊":  {func(f *invos) { f.paging = obj{"total_pages": nil} }, 502, "InvoiceProviderFormat"},
	} {
		s := newSite(t)
		s.connect("u1")
		s.provider.pages = [][]obj{{one}, {receipt(2, "2026-11-06", 80)}}
		c.change(s.provider)
		if got := s.call("u1", "POST", "/api/invoices/sync", obj{}, c.status); got["code"] != c.code {
			t.Errorf("%s：得到 %v", name, got)
		}
		if n := testdb.One[int](t, s.db, "SELECT count(*) FROM expense_invoices"); n != 0 {
			t.Errorf("%s：仍匯入了 %d 張", name, n)
		}
	}
}

// 連線金鑰只存密文、先確認有效才儲存，換了加密金鑰要重新輸入。
func TestConnectionSettings(t *testing.T) {
	const path = "/api/invoices/settings"
	s := newSite(t)
	put := func(body any, status int) obj { t.Helper(); return s.call("u1", "PUT", path, body, status) }
	s.Want("u1", "GET", path, "", 200, `{"configured":true,"connected":false,"allocationMethod":"proportional"}`)
	if got := s.call("u1", "POST", "/api/invoices/sync", obj{}, 409); got["code"] != "InvoiceConnectionRequired" {
		t.Errorf("還沒連線就同步得到 %v", got)
	}
	for _, body := range []obj{
		{}, {"allocationMethod": "other"}, {"allocationMethod": "manual", "token": nil}, {"allocationMethod": "manual", "token": 1},
		{"allocationMethod": "manual", "token": ""}, {"allocationMethod": "manual", "token": "bad"}, {"allocationMethod": "manual", "token": "inv_a b"},
	} {
		if got := put(body, 400); got["code"] != "ValidationError" {
			t.Errorf("%v 得到 %v", body, got)
		}
	}
	if got := put(obj{"allocationMethod": "manual", "token": "inv_wrong"}, 422); got["code"] != "InvoiceProviderAuthorization" {
		t.Errorf("無效的金鑰得到 %v", got)
	}
	s.Want("u1", "GET", path, "", 200, `{"configured":true,"connected":false,"allocationMethod":"proportional"}`)

	s.Want("u1", "PUT", path, `{"allocationMethod":"proportional","token":"  `+goodToken+` "}`, 200, `{"configured":true,"connected":true,"allocationMethod":"proportional"}`)
	// 衍生金鑰由 Node 算出，兩邊才能互相解開已儲存的連線。
	const derived = "502cbb726e52fa68ad723f78687dbbfd4cf482d56c9e6101f610e794426659d0"
	stored := testdb.One[string](t, s.db, "SELECT token_ciphertext FROM invos_connections WHERE user_id = 'u1'")
	if token, err := keyring.DecryptSecret(stored, derived); err != nil || token != goodToken {
		t.Errorf("用 Node 的衍生金鑰解不開連線：%v", err)
	}
	s.Want("u1", "PUT", path, `{"allocationMethod":"manual"}`, 200, `{"configured":true,"connected":true,"allocationMethod":"manual"}`)

	for _, key := range []string{"", "not-base64", "c2hvcnQ="} {
		other := open(t, s.db, map[string]string{"INVOS_CONNECTION_ENCRYPTION_KEY": key})
		other.Want("u1", "GET", path, "", 200, `{"configured":false,"connected":false,"allocationMethod":"manual"}`)
		if got := other.call("u1", "POST", "/api/invoices/sync", obj{}, 503); got["code"] != "InvoiceIntegrationNotConfigured" {
			t.Errorf("加密金鑰 %q 得到 %v", key, got)
		}
	}
	changed := open(t, s.db, map[string]string{"INVOS_CONNECTION_ENCRYPTION_KEY": "CAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAg="})
	changed.Want("u1", "GET", path, "", 200, `{"configured":true,"connected":false,"allocationMethod":"manual"}`)
	if got := changed.call("u1", "POST", "/api/invoices/sync", obj{}, 409); got["code"] != "InvoiceConnectionRequired" {
		t.Errorf("換了加密金鑰得到 %v", got)
	}

	for _, period := range []any{"11511", "115", "", nil, 11512} {
		if got := s.call("u1", "POST", "/api/invoices/sync", obj{"period": period}, 400); got["code"] != "ValidationError" {
			t.Errorf("期別 %v 得到 %v", period, got)
		}
	}
	for range 2 { // 重複中斷連線不算錯誤
		s.Want("u1", "DELETE", path, "", 200, `{"configured":true,"connected":false,"allocationMethod":"manual"}`)
	}
}

// 同步途中連線被換掉時不能匯入，同一個人也不能同時同步兩次。
func TestConnectionChangesDuringSync(t *testing.T) {
	s := newSite(t)
	s.provider.pages = [][]obj{{receipt(1, "2026-11-05", 120)}}
	s.connect("u1")
	s.connect("u2")
	s.provider.hold = func() {
		s.provider.hold = nil
		if got := s.call("u1", "POST", "/api/invoices/sync", obj{}, 409); got["code"] != "InvoiceSyncInProgress" {
			t.Errorf("同時同步得到 %v", got)
		}
		if got := s.sync("u2"); got["imported"] != 1.0 {
			t.Errorf("別人的同步受到影響：%v", got)
		}
		s.connect("u1") // 換成新的連線
	}
	if got := s.call("u1", "POST", "/api/invoices/sync", obj{}, 409); got["code"] != "InvoiceConnectionChanged" {
		t.Errorf("連線改變後得到 %v", got)
	}
	if n := testdb.One[int](t, s.db, "SELECT count(*) FROM expense_invoices WHERE user_id = 'u1'"); n != 0 {
		t.Errorf("用舊連線的資料匯入了 %d 張", n)
	}
	if got := s.sync("u1"); got["imported"] != 1.0 {
		t.Errorf("失敗後不能再同步：%v", got)
	}
}

// 重新同步只補上缺少的內容，已經填好的品項維持同一個 ID。
func TestResyncFillsMissingDetails(t *testing.T) {
	s := newSite(t)
	s.category("u1", "food", "食品", "expense")
	s.expense("u1", "a", "2026-11-05", 120)
	s.connect("u1")
	resync := func(want string, items ...obj) obj {
		t.Helper()
		s.provider.pages = [][]obj{{receipt(1, "2026-11-05", 120, items...)}}
		s.sync("u1")
		d := s.detail(s.invoice(1))
		if got := column(d, "netAmount"); got != want {
			t.Errorf("分攤結果 %s，應為 %s", got, want)
		}
		return d
	}
	first := resync("[<nil> <nil>]", item("食材", ""), item("紙巾", "50"))
	if first["allocationStatus"] != "pending" {
		t.Errorf("缺少小計時得到 %v", first)
	}
	id := first["items"].([]any)[0].(obj)["id"].(string)
	s.call("u1", "PATCH", "/api/invoices/"+s.invoice(1), obj{"itemCategories": []obj{{"id": id, "categoryId": "food"}}}, 200)

	filled := resync("[80 40]", item("食材", "100"), item("紙巾", "50"))
	if top := filled["items"].([]any)[0].(obj); top["id"] != id || top["categoryId"] != "food" || top["subtotal"] != "100" {
		t.Errorf("補上小計後得到 %v", top)
	}
	food, off := item("食材", "100"), item("食材折扣", "-30")
	food["id"], off["applies_to_item_id"] = "food", "food"
	resync("[70 50]", food, item("紙巾", "50"), off)
	resync("[70 50]", item("食材", "100"), item("紙巾", "50")) // 這次沒帶折扣，沿用已知的
	resync("[70 50]", item("別的東西", "1"))                   // 品項對不起來就整張略過
}

// 每次拿到的折扣可能不完整，合併後不能超過整張發票已知的折扣。
func TestResyncCombinesDiscounts(t *testing.T) {
	s := newSite(t)
	svc := From(s.d)
	line := func(name, subtotal, adjusted string) providerItem {
		return providerItem{Name: name, Subtotal: subtotal, AdjustedSubtotal: adjusted}
	}
	load := func(n int, total int64, discount string, items ...providerItem) {
		t.Helper()
		err := svc.write(t.Context(), "u1", func(q *dbq.Queries) error {
			_, err := importInvoices(t.Context(), q, "u1", "11512", []providerInvoice{{
				InvoiceNumber: number(n), IssueDate: "2026-11-03", IssuedAt: "2026-11-03T12:00:00+08:00",
				SellerName: "測試店家", InvoiceTotal: total, DetailsDiscountTotal: discount, Items: items,
			}})
			return err
		})
		if err != nil {
			t.Fatal(err)
		}
	}
	s.expense("u1", "a", "2026-11-03", 110)
	for _, c := range []struct {
		discount string
		items    []providerItem
		want     string
	}{
		{"40", []providerItem{line("食材", "100", "80"), line("紙巾", "50", "50")}, "[68 42]"},
		{"40", []providerItem{line("食材", "100", "100"), line("紙巾", "50", "30")}, "[80 30]"},
		{"60", []providerItem{line("食材", "120", "60"), line("紙巾", "50", "50")}, "[80 30]"},
	} {
		load(115, 110, c.discount, c.items...)
		if got := column(s.detail(s.invoice(115)), "netAmount"); got != c.want {
			t.Errorf("折扣 %s 得到 %s，應為 %s", c.discount, got, c.want)
		}
	}

	// 先知道折扣、後來才有品項。扣掉折扣後不夠支付總額，手動填好也不算完成。
	s.expense("u1", "b", "2026-11-03", 120)
	load(116, 120, "30")
	load(116, 120, "0", line("食材", "100", "100"), line("紙巾", "40", "40"))
	id := s.invoice(116)
	d := s.detail(id)
	edits := []obj{}
	for i, v := range d["items"].([]any) {
		edits = append(edits, obj{"id": v.(obj)["id"], "categoryId": nil, "manualAmount": 120 * (1 - i)})
	}
	after := s.call("u1", "PATCH", "/api/invoices/"+id, obj{"allocationMethod": "manual", "voucherAmount": nil, "items": edits}, 200)
	if d["allocationStatus"] != "pending" || after["allocationStatus"] != "pending" || column(after, "manualAmount") != "[120 0]" {
		t.Errorf("得到 %v\n手動填好後 %v", d, after)
	}
}
