package routes_test

import (
	"archive/zip"
	"bytes"
	"encoding/json"
	"fmt"
	"net/http"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 這個檔案是第 47 號審查找到的問題。每個測試描述「應該怎樣」，修正之前會失敗。

type review47Rows map[string]any

// review47Bundle 自製一份完整備份檔，任何登入的人都能上傳。
func review47Bundle(t testing.TB, tables map[string]any) []byte {
	t.Helper()
	var out bytes.Buffer
	z := zip.NewWriter(&out)
	add := func(name string, content []byte) {
		f, err := z.Create(name)
		if err == nil {
			_, err = f.Write(content)
		}
		if err != nil {
			t.Fatal(err)
		}
	}
	add("manifest.json", []byte(`{"format":"assetpilot-user-bundle","version":1}`))
	for name, rows := range tables {
		content, raw := rows.([]byte)
		if !raw {
			var err error
			if content, err = json.Marshal(rows); err != nil {
				t.Fatal(err)
			}
		}
		add("data/"+name+".json", content)
	}
	if err := z.Close(); err != nil {
		t.Fatal(err)
	}
	return out.Bytes()
}

const review47Restore = "/api/account/data-bundle"

// 還原只檢查發票與標籤，其他資料列可以指向別人的帳戶、分類與股票。
// 交易、股票與匯出的查詢用識別碼接上名稱時沒有核對擁有者，所以讀得到別人目前的名稱。
func TestReview47BundleReadsOtherNames(t *testing.T) {
	t.Parallel()
	v := review47New(t)
	before := review47Victim(t, v.s)
	w := v.Do("jia", "POST", review47Restore, review47Bundle(t, map[string]any{
		"transactions": []review47Rows{{"id": "r47-tx", "type": "expense", "amount": 1, "twd_amount": 1, "currency": "TWD", "date": "2026-12-21", "created_at": 1,
			"exclude_from_stats": 0, "is_fx_fee": 0, "category_id": "categories-id-yi", "account_id": "accounts-id-yi", "transfer_to_account_id": "accounts-broker-yi"}},
		"stock_transactions": []review47Rows{{"id": "r47-trade", "stock_id": "stocks-id-yi", "type": "buy", "shares": 1, "price": 1, "date": "2026-12-21"}},
		"stock_dividends":    []review47Rows{{"id": "r47-dividend", "stock_id": "stocks-id-yi", "date": "2026-12-21", "cash_dividend": 1}},
		"stock_recurring":    []review47Rows{{"id": "r47-plan", "stock_id": "stocks-id-yi", "frequency": "monthly", "start_date": "2026-12-31"}},
	}))
	if w.Code != 200 {
		t.Fatalf("還原沒有成功：%d %s", w.Code, w.Body)
	}
	leaked := 0
	for _, op := range review47Operations(t) {
		_, path, _ := strings.Cut(op, " ")
		if !strings.HasPrefix(op, "GET ") || strings.Contains(path, "{") {
			continue
		}
		body := v.send("jia", op, path, "").Body.String()
		// 自己放進去的識別碼會原樣回來，只看其他欄位。
		names := slices.DeleteFunc(review47Leaks(body, ""), func(s string) bool { return strings.Contains(s, "-id-") || strings.Contains(s, "-broker-") })
		if len(names) > 0 {
			leaked++
			t.Errorf("%s 讓甲看到乙的 %q", op, names)
		}
	}
	if gone, added := review47Diff(before, review47Victim(t, v.s)); len(gone)+len(added) > 0 {
		t.Errorf("乙的資料改變：%q %q", gone, added)
	}
	t.Logf("%d 個讀取操作外洩", leaked)
}

// 欄位名稱不分大小寫，檢查卻只看小寫的 transaction_id。寫成 TRANSACTION_ID 就能把自己的發票
// 綁到別人的交易。transaction_id 有唯一限制，乙之後就不能替自己的交易綁定發票。
func TestReview47BundleTakesOtherTransaction(t *testing.T) {
	t.Parallel()
	for _, name := range []string{"transaction_id", "TRANSACTION_ID"} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			v := review47New(t)
			w := v.Do("jia", "POST", review47Restore, review47Bundle(t, map[string]any{"expense_invoices": []review47Rows{{
				"id": "r47-invoice", "invoice_number": "AB12345678", "issue_date": "2026-12-01", "issued_at": "2026-12-01", "period": "11512", "seller_name": "s",
				"seller_id": "1", "invoice_total": 1, "allocation_method": "proportional", name: "transactions-free-yi",
			}}}))
			if w.Code != 200 {
				t.Fatalf("還原沒有成功：%d %s", w.Code, w.Body)
			}
			if n := testdb.One[int](t, v.s, "SELECT count(*) FROM expense_invoices WHERE user_id = 'jia' AND transaction_id = 'transactions-free-yi'"); n != 0 {
				t.Error("甲的發票綁到了乙的交易")
			}
			w = v.Do("yi", "PATCH", "/api/invoices/expense_invoices-id-yi", []byte(`{"transactionId":"transactions-free-yi"}`))
			if w.Code != 200 {
				t.Errorf("乙不能替自己的交易綁定發票：%d %s", w.Code, w.Body)
			}
		})
	}
}

// 沒有登入的人要能走完 Apple 登入。入口的公開清單只有 Google，Apple 一律被擋成「請先登入」。
func TestReview47AppleLoginIsPublic(t *testing.T) {
	t.Parallel()
	v := review47New(t)
	if w := v.Do("", "GET", "/api/auth/google/state", nil); w.Code != 200 {
		t.Errorf("Google（對照）得到 %d %s", w.Code, w.Body)
	}
	for _, op := range [][2]string{{"GET", "/api/auth/apple/state"}, {"POST", "/api/auth/apple"}, {"GET", "/api/app/integrity/nonce"}} {
		if w := v.Do("", op[0], op[1], nil); w.Code == http.StatusUnauthorized {
			t.Errorf("%s %s 沒有登入時得到 %d %s", op[0], op[1], w.Code, w.Body)
		}
	}
}

// 登入端點每個來源 15 分鐘 20 次。Apple 不在清單內，隨便帶一個 Cookie 就能一直試到全站的 600 次。
func TestReview47AppleLoginLimit(t *testing.T) {
	t.Parallel()
	v := review47New(t)
	for _, path := range []string{"/api/auth/google", "/api/auth/apple"} {
		limited := 0
		for range 25 {
			if v.Do("", "POST", path, []byte(`{}`), "Cookie", "authToken=x", "X-Forwarded-For", "198.51.100.9").Code == http.StatusTooManyRequests {
				limited++
			}
		}
		if limited != 5 {
			t.Errorf("%s 送 25 次，被限流 %d 次，應為 5 次", path, limited)
		}
	}
}

// 登出所有裝置（復原帳號時也是）之後，兩分鐘內還能用先前發出的 App 票券換到新的登入。
func TestReview47TicketAfterRevocation(t *testing.T) {
	t.Parallel()
	v := review47New(t)
	var made struct {
		Ticket string `json:"ticket"`
	}
	w := v.Do("yi", "POST", "/api/app/auth-ticket?deviceNonce=attacker", nil)
	if err := json.Unmarshal(w.Body.Bytes(), &made); err != nil || made.Ticket == "" {
		t.Fatalf("沒有拿到票券：%d %s", w.Code, w.Body)
	}
	if err := v.Deps.Auth.RevokeAllSessions(t.Context(), v.s.Pool, "yi"); err != nil {
		t.Fatal(err)
	}
	if w := v.Do("yi", "GET", "/api/auth/me", nil); w.Code != 401 {
		t.Fatalf("原本的登入應該失效：%d", w.Code)
	}
	w = v.Do("", "POST", "/api/app/auth-ticket/exchange", map[string]string{"ticket": made.Ticket, "deviceNonce": "attacker"}, "Content-Type", "application/json", "Origin", "")
	if w.Code == 200 {
		t.Errorf("登入全部撤銷後，票券仍換到新的登入：%s", w.Body)
	}
}

// SEC-07：公開 API 寫入失敗時，不能把資料庫的原文送出去。
func TestReview47DatabaseMessage(t *testing.T) {
	t.Parallel()
	v := review47New(t)
	w := v.send("jia", "POST /api/v1/transactions", "/api/v1/transactions", `{"type":"expense","amount":1,"date":"2026-12-20","note":"a\u0000b"}`)
	if strings.Contains(w.Body.String(), "encoding") {
		t.Errorf("回應是資料庫的原文：%d %s", w.Code, w.Body)
	}
}

// SEC-07：任何登入的人都看得到照片在伺服器上的完整路徑。
func TestReview47StoragePath(t *testing.T) {
	t.Parallel()
	v := review47New(t)
	root := v.Deps.Env.Get("TRANSACTION_PHOTO_LOCAL_DIR")
	if w := v.Do("jia", "GET", "/api/transactions/attachments/storage", nil); strings.Contains(w.Body.String(), root) {
		t.Errorf("一般使用者看到伺服器路徑：%s", w.Body)
	}
}

// 推播端點可以從別人名下改綁過來，這是刻意的設計（同一台裝置換人登入）。
// 這裡只記錄行為：知道完整端點的人，可以讓乙收不到通知。端點不會出現在任何回應裡。
func TestReview47PushEndpointTakeover(t *testing.T) {
	t.Parallel()
	v := review47New(t)
	const endpoint = "https://fcm.googleapis.com/fcm/send/yi-device"
	testdb.Exec(t, v.s, "UPDATE web_push_subscriptions SET endpoint = $1 WHERE user_id = 'yi'", endpoint)
	w := v.Do("jia", "POST", "/api/push/subscriptions", []byte(fmt.Sprintf(`{"endpoint":%q,"keys":{"p256dh":%q,"auth":%q}}`, endpoint, strings.Repeat("A", 87), strings.Repeat("A", 22))))
	owner := testdb.One[string](t, v.s, "SELECT user_id FROM web_push_subscriptions WHERE endpoint = $1", endpoint)
	t.Logf("甲登記乙的端點得到 %d %s，端點現在屬於 %s", w.Code, w.Body, owner)
	if list := v.Do("yi", "GET", "/api/push/subscriptions", nil).Body.String(); strings.Contains(list, "yi-device") {
		t.Errorf("清單不應出現完整端點：%s", list)
	}
}
