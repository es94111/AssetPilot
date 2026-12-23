package accounts

import (
	"fmt"
	"testing"
)

// 甲讀到版本 V 之後，乙在同一毫秒先改了帳戶。甲再拿 V 送出修改必須得到 409。
func TestAccountVersionAdvances(t *testing.T) {
	a := newSite(t)
	v := testNow.UnixMilli()
	a.account("jia", "bank", "銀行", 100, "2026-01-01", fmt.Sprintf("updated_at = %d", v))
	body := `{"name":"%s","initialBalance":%d,"expectedUpdatedAt":%d}`
	a.ok(200, "PUT", "/api/accounts/bank", fmt.Sprintf(body, "乙", 5000, v))
	status, out := a.call("PUT", "/api/accounts/bank", fmt.Sprintf(body, "甲", 100, v))
	if status != 409 {
		t.Errorf("甲拿舊版本修改得到 %d %v，應為 409。乙設定的初始餘額 5000 被改回 100", status, out)
	}
}
