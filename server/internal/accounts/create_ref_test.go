package accounts

import (
	"fmt"
	"net/http"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const newAccount = `{"name":"%s","category":"bank","initialBalance":%d,"clientRef":"%s"}`

// 沒收到回應再送一次：回傳第一次存好的那一個，不會多一個，內容不同時也不會偷偷改掉。
func TestCreateWithRef(t *testing.T) {
	a := newSite(t)
	first := a.ok(201, "POST", "/api/accounts", fmt.Sprintf(newAccount, "旅費", 100, refA))
	if first["inserted"] != true || first["name"] != "旅費" {
		t.Fatalf("第一次新增得到 %v", first)
	}
	again := a.ok(201, "POST", "/api/accounts", fmt.Sprintf(newAccount, "旅費二", 200, refA))
	first["inserted"] = false
	if fmt.Sprint(again) != fmt.Sprint(first) {
		t.Errorf("重送得到 %v，應該和第一次相同：%v", again, first)
	}
	if n := a.count("accounts WHERE user_id = 'jia'"); n != 1 {
		t.Errorf("重送後有 %d 個帳戶，應為 1", n)
	}
	// 不同的識別碼、沒有識別碼、別人用同一個識別碼，都是另一個帳戶。
	a.ok(201, "POST", "/api/accounts", fmt.Sprintf(newAccount, "旅費", 100, refB))
	if out := a.ok(201, "POST", "/api/accounts", `{"name":"旅費"}`); out["inserted"] != nil {
		t.Errorf("沒有送 clientRef 時回應要和以前相同，得到 %v", out)
	}
	if status, _ := a.send(request("yi", "POST", "/api/accounts", fmt.Sprintf(newAccount, "旅費", 100, refA))); status != 201 {
		t.Errorf("別人用同一個識別碼得到 %d", status)
	}
	if jia, yi := a.count("accounts WHERE user_id = 'jia'"), a.count("accounts WHERE user_id = 'yi'"); jia != 3 || yi != 1 {
		t.Errorf("甲有 %d 個、乙有 %d 個帳戶，應為 3 和 1", jia, yi)
	}
	a.want(400, `{"error":"clientRef 須為 32 個小寫十六進位字元","code":"ValidationError","field":"clientRef"}`,
		"POST", "/api/accounts", `{"name":"旅費","clientRef":"abc"}`)

	// 那個帳戶已經刪掉，再送就是重新新增。
	a.ok(200, "DELETE", "/api/accounts/"+first["id"].(string), "")
	if out := a.ok(201, "POST", "/api/accounts", fmt.Sprintf(newAccount, "旅費", 100, refA)); out["inserted"] != true {
		t.Errorf("刪掉後再送得到 %v", out)
	}
}

// 同一個識別碼同時送出 20 次，每次都成功，但只多一個帳戶。
func TestCreateSameRef(t *testing.T) {
	testdb.LockCases(t, []string{"accounts"}, func(t *testing.T, s *store.Store, locked bool) {
		a := contendSite(t, s)
		responses := testdb.Contend(t, s, a.h, func(int) *http.Request {
			return request("jia", "POST", "/api/accounts", fmt.Sprintf(newAccount, "旅費", 100, refA))
		})
		got, inserted := testdb.Statuses(responses), 0
		for _, w := range responses {
			if strings.Contains(w.Body.String(), `"inserted":true`) {
				inserted++
			}
		}
		t.Logf("上鎖=%v：%v，新增 %d 次", locked, got, inserted)
		if n := a.count("accounts"); n != 1 || inserted != 1 { // 沒有鎖時由主鍵擋下，其餘的會失敗，但也不會多一個
			t.Errorf("有 %d 個帳戶、%d 次說是新增，應該都是 1", n, inserted)
		}
		if locked && got[201] != testdb.Workers {
			t.Error("上鎖後每一次重送都要得到第一次的結果")
		}
		if !locked && got[201] == testdb.Workers {
			t.Error("對照組沒有同時寫入，這個測試抓不到問題")
		}
	})
}

const newLoan = `{"name":"%s","principal":%d,"annualRatePercent":2,"periods":12,"startDate":"2026-09-01","clientRef":"%s"}`

// 貸款的重送規則和帳戶相同。
func TestCreatePlanWithRef(t *testing.T) {
	a := newSite(t)
	first := a.ok(201, "POST", plansPath, fmt.Sprintf(newLoan, "房貸", 1000, refA))
	if first["inserted"] != true {
		t.Fatalf("第一次新增得到 %v", first)
	}
	testdb.Exec(t, a.s, "UPDATE repayment_plans SET created_at = 5")
	again := a.ok(201, "POST", plansPath, fmt.Sprintf(newLoan, "車貸", 2000, refA))
	if again["inserted"] != false || again["id"] != first["id"] || fmt.Sprint(again["createdAt"]) != "5" {
		t.Errorf("重送得到 %v", again)
	}
	if n := a.count("repayment_plans WHERE name = '房貸' AND principal = 1000"); n != 1 || a.count("repayment_plans") != 1 {
		t.Error("重送不能多一筆，也不能改到內容")
	}
	if status, _ := a.send(request("yi", "POST", plansPath, fmt.Sprintf(newLoan, "房貸", 1000, refA))); status != 201 {
		t.Errorf("別人用同一個識別碼得到 %d", status)
	}
	a.want(400, `{"error":"clientRef 須為 32 個小寫十六進位字元","code":"ValidationError","field":"clientRef"}`, "POST", plansPath, fmt.Sprintf(newLoan, "房貸", 1000, "abc"))
	a.ok(200, "DELETE", plansPath+"/"+first["id"].(string), "")
	if out := a.ok(201, "POST", plansPath, fmt.Sprintf(newLoan, "房貸", 1000, refA)); out["inserted"] != true {
		t.Errorf("刪掉後再送得到 %v", out)
	}
	if out := a.ok(201, "POST", plansPath, `{"name":"a","principal":1000,"annualRatePercent":2,"periods":12,"startDate":"2026-09-01"}`); out["inserted"] != nil {
		t.Errorf("沒有送 clientRef 時回應要和以前相同，得到 %v", out)
	}
}

func TestCreatePlanSameRef(t *testing.T) {
	testdb.LockCases(t, []string{"repayment_plans"}, func(t *testing.T, s *store.Store, locked bool) {
		a := contendSite(t, s)
		got := testdb.Statuses(testdb.Contend(t, s, a.h, func(int) *http.Request {
			return request("jia", "POST", plansPath, fmt.Sprintf(newLoan, "房貸", 1000, refA))
		}))
		if n := a.count("repayment_plans"); n != 1 || locked != (got[201] == testdb.Workers) {
			t.Errorf("上鎖=%v 時有 %d 筆，回應 %v", locked, n, got)
		}
	})
}
