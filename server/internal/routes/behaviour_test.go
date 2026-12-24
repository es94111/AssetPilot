package routes_test

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 從正式的入口逐項核對 server/PARITY.md 最前面的表格。每一項另外寫，不沿用各套件的測試。
func TestBehaviourTable(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testapp.User(t, s, "root", "super")
	testapp.User(t, s, "u", "")
	a := testapp.New(t, s, testapp.Options{})
	exec := func(sql string, args ...any) { t.Helper(); testdb.Exec(t, s, sql, args...) }
	exec(`INSERT INTO accounts (id, user_id, name, currency, category, account_type, is_active) VALUES ('bank', 'u', '銀行', 'TWD', 'bank', '銀行', 1), ('cash', 'u', '現金', 'TWD', 'cash', '現金', 1),
		('usd', 'u', '美元', 'USD', 'bank', '銀行', 1), ('off', 'u', '停用卡', 'TWD', 'credit_card', '信用卡', 0)`)
	exec(`INSERT INTO categories (id, user_id, name, type, parent_id) VALUES ('food', 'u', '餐飲', 'expense', ''), ('lunch', 'u', '午餐', 'expense', 'food'), ('pay', 'u', '薪水', 'income', '')`)
	exec(`INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, account_id, category_id, note, updated_at) VALUES
		('onoff', 'u', 'expense', 9, 9, 9, 'TWD', '1', '2026-01-02', 'off', 'lunch', '', 1), ('neg', 'u', 'expense', 7, 7, 7, 'TWD', '1', '2026-01-03', 'bank', 'lunch', '-5', 1),
		('tab', 'u', 'expense', 6, 6, 6, 'TWD', '1', '2026-01-03', 'bank', 'lunch', E'\t=1+1', 1)`)
	read := func(user, method, path string, body any) (int, map[string]any, string) {
		t.Helper()
		w := a.Do(user, method, path, body, "Content-Type", "application/json")
		var out map[string]any
		_ = json.Unmarshal(w.Body.Bytes(), &out)
		return w.Code, out, w.Body.String()
	}
	raw := func(text string) []byte { return []byte(text) }
	check := func(name string, ok bool, got ...any) {
		t.Helper()
		if !ok {
			t.Errorf("%s：得到 %.300s", name, fmt.Sprint(got...))
		}
	}
	const tx = "/api/transactions"

	code, _, text := read("", "POST", "/api/auth/apple", raw(`{}`))
	check("Apple 登入回 410", code == 410, code, text)
	code, _, text = read("", "POST", "/api/auth/google", raw(strings.Repeat("x", 65<<10)))
	check("不必登入的端點 64 KiB", code == 413, code, text)
	code, _, text = read("u", "POST", tx, raw(`{"x":"`+strings.Repeat("x", 11<<20)+`"}`))
	check("其他 10 MiB", code == 413, code, text)
	code, _, text = read("u", "POST", tx, raw(`null`))
	check("本文是 null", code == 400, code, text)
	code, _, text = read("u", "POST", tx, raw(`{"type":"expense","amount":1,"date":"2026-01-02","note":"a\u0000b"}`))
	check("內容含空字元", code == 400, code, text)
	r := a.Request("u", "GET", tx, nil)
	r.URL.Path, r.URL.RawPath, r.RequestURI = "/api/%zz", "/api/%zz", "/api/%zz"
	bad := serve(a, r)
	check("網址編碼錯誤", bad.Code == 400, bad.Code, bad.Body)

	code, _, text = read("u", "POST", "/api/user/api-tokens", raw(`{"name":"x"}`))
	check("API Token 沒有權限", code == 400, code, text)
	code, _, text = read("u", "POST", "/api/user/api-tokens", raw(`{"name":"x","scopes":["accounts:read"],"expiresAt":"2027/1/2"}`))
	check("API Token 到期時間只接受 ISO", code == 400, code, text)
	code, _, text = read("u", "POST", "/api/user/api-tokens", raw(`{"name":"x","scopes":["accounts:read"],"expiresAt":"2027-01-02"}`))
	check("對照：ISO 格式可以建立", code == 201 || code == 200, code, text)

	code, pair, text := read("u", "POST", tx+"/transfer", raw(`{"fromId":"bank","toId":"cash","amount":500,"date":"2026-01-02"}`))
	check("建立轉帳", code == 201, code, text)
	out, _ := pair["transferOut"].(map[string]any)
	in, _ := pair["transferIn"].(map[string]any)
	o, i := fmt.Sprint(out["id"]), fmt.Sprint(in["id"])
	code, first, text := read("u", "PUT", tx+"/"+o, raw(`{"type":"transfer_out","amount":81,"date":"2026-01-09","accountId":"bank","note":"改"}`))
	check("修改轉帳", code == 200, code, text)
	got := testdb.One[string](t, s, "SELECT date || ' ' || trim_scale(amount) || ' ' || (linked_id = $2) FROM transactions WHERE id = $1", i, o)
	check("另一筆的日期與金額一起改，連結還在", got == "2026-01-09 81 true", got)
	_, second, _ := read("u", "PUT", tx+"/"+o, raw(`{"type":"transfer_out","amount":81,"date":"2026-01-09","accountId":"bank","note":"再改"}`))
	check("同一毫秒的版本號也前進", fmt.Sprint(second["updatedAt"]) > fmt.Sprint(first["updatedAt"]), first, second)
	for name, body := range map[string]string{
		"兩個帳戶相同": `{"type":"transfer_out","amount":81,"date":"2026-01-09","accountId":"cash"}`, "幣別不同": `{"type":"transfer_out","amount":81,"date":"2026-01-09","accountId":"usd"}`,
		"清空帳戶": `{"type":"transfer_out","amount":81,"date":"2026-01-09","accountId":""}`, "改成支出": `{"type":"expense","amount":81,"date":"2026-01-09","accountId":"bank"}`,
	} {
		code, _, text = read("u", "PUT", tx+"/"+o, raw(body))
		check("轉帳："+name+"要拒絕", code >= 400 && code < 500, code, text)
	}
	code, _, text = read("u", "PUT", tx+"/neg", raw(`{"type":"transfer_out","amount":7,"date":"2026-01-03","accountId":"bank"}`))
	check("收支不能改成轉帳", code == 422, code, text)
	code, _, text = read("u", "POST", tx, raw(`{"type":"transfer_out","amount":7,"date":"2026-01-03","accountId":"bank"}`))
	check("不能只新增一半的轉帳", code >= 400 && code < 500, code, text)
	code, _, text = read("u", "POST", tx+"/batch-update", raw(`{"ids":["`+o+`"],"patch":{"categoryId":"lunch"}}`))
	check("只選轉帳改分類", code == 400, code, text)
	code, body, text := read("u", "POST", tx+"/batch-update", raw(`{"ids":["`+o+`","neg"],"patch":{"categoryId":"food"}}`))
	check("改分類略過轉帳並列在 skippedIds", code == 200 && strings.Contains(fmt.Sprint(body["skippedIds"]), o), code, text)

	code, _, text = read("u", "POST", tx, raw(`{"type":"expense","amount":7,"date":"2026-01-03","accountId":"off","categoryId":"lunch"}`))
	check("停用的信用卡不能新增消費", code >= 400 && code < 500, code, text)
	code, _, text = read("u", "PUT", tx+"/onoff", raw(`{"type":"expense","amount":8,"date":"2026-01-02","accountId":"off","categoryId":"lunch"}`))
	check("停用的卡上原有的消費可以修改", code == 200, code, text)

	w := a.Do("u", "GET", tx+"/export", nil)
	check("CSV：負數備註與 Tab 公式", strings.Contains(w.Body.String(), "\t=1+1") && strings.Contains(w.Body.String(), "'\t=1+1") && !strings.Contains(w.Body.String(), ",'-81"), w.Body)
	var rows []string
	for n := range 60 {
		rows = append(rows, fmt.Sprintf(`{"日期":"2026-02-%d","類型":"支出","金額":"1"}`, 30+n%2))
	}
	code, body, text = read("u", "POST", tx+"/import", raw(`{"rows":[`+strings.Join(rows, ",")+`]}`))
	list, _ := body["errors"].([]any)
	check("不存在的日期列為錯誤，回應列出全部", code == 200 && len(list) == 60, code, len(list), text)
	code, _, text = read("u", "POST", tx+"/import", raw(`{"rows":[{"日期":"2026-02-01","類型":"支出","金額":"1"},{"日期":"2026-02-01","類型":"支出","金額":"1","備註":"\u0000"}]}`))
	check("空字元說明第幾列", code == 400 && strings.Contains(text, "第 3 列"), code, text)

	code, made, text := read("u", "POST", "/api/recurring", raw(`{"type":"expense","amount":5,"frequency":"monthly","startDate":"2027-01-31","categoryId":"lunch","accountId":"bank"}`))
	check("建立固定收支", code == 201 || code == 200, code, text)
	for _, method := range []string{"PATCH", "POST"} {
		code, _, text = read("u", method, fmt.Sprintf("/api/recurring/%v/toggle", made["id"]), nil)
		check("固定收支的切換 "+method, code == 200, code, text)
	}
	code, _, text = read("root", "DELETE", "/api/account/settings/delete", raw(`{}`))
	check("最後一位超級管理員不能刪除", code >= 400 && code < 500, code, text)
	before := testdb.One[int](t, s, "SELECT count(*) FROM data_operation_audit_log")
	code, _, text = read("root", "PUT", "/api/admin/data-audit/retention", raw(`{"days":90,"retentionDays":90,"retention_days":90}`))
	check("修改保留天數留下稽核", code == 200 && testdb.One[int](t, s, "SELECT count(*) FROM data_operation_audit_log") == before+1, code, text)
	code, _, text = read("root", "PUT", "/api/database/mega-s4", raw(`{"prefix":"a\nJWT_SECRET=x"}`))
	check("設定值不能含換行", code == 400, code, text)
	code, _, text = read("u", "POST", "/api/account/data-bundle", raw(`not a zip`))
	check("個人備份內容不對回 400", code == http.StatusBadRequest, code, text)
	code, _, text = read("u", "GET", "/api/admin/users", nil)
	check("一般使用者不能看使用者清單", code == 403, code, text)
}

func serve(a *testapp.App, r *http.Request) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	a.Handler.ServeHTTP(w, r)
	return w
}
