package ledger

import (
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 改名的規則和建立時相同。只有擁有者能改，操作紀錄寫下新舊名稱。
func TestLedgerRename(t *testing.T) {
	t.Parallel()
	s, _, h, _ := management(t)
	const body = `{"name":" 我們家 "}`
	expect(t, call(h, "stranger", "PATCH", "/api/ledgers/A", body), 404, message("找不到帳本或沒有存取權"))
	expect(t, call(h, "yi", "PATCH", "/api/ledgers/missing", body), 404, message("找不到帳本或沒有存取權"))
	expect(t, call(h, "jia", "PATCH", "/api/ledgers/A", body), 403, message("沒有管理此帳本的權限"))
	expect(t, call(h, "jia", "PATCH", "/api/ledgers/B", body), 403, message("沒有管理此帳本的權限"))
	call(h, "jia", "GET", "/api/ledgers", "") // 建立個人帳本
	expect(t, call(h, "jia", "PATCH", "/api/ledgers/personal:jia", body), 400, message("個人帳本不能改名或刪除"))
	for _, bad := range []string{``, `{}`, `{"name":"  "}`, `{"name":"` + strings.Repeat("字", 81) + `"}`} {
		expect(t, call(h, "yi", "PATCH", "/api/ledgers/A", bad), 400, message("帳本名稱必須為 1 至 80 個字元"))
	}
	if n := len(auditRows(t, s)); n != 0 {
		t.Errorf("沒有改成功卻留下 %d 筆紀錄", n)
	}

	expect(t, call(h, "yi", "PATCH", "/api/ledgers/A", body), 200, `{"id":"A","name":"我們家"}`)
	expect(t, call(h, "yi", "PATCH", "/api/ledgers/A", body), 200, `{"id":"A","name":"我們家"}`) // 沒有變，不重複記錄
	if got := testdb.One[string](t, s, "SELECT string_agg(name, '|' ORDER BY id) FROM financial_ledgers WHERE id IN ('A', 'B')"); got != "我們家|帳本 B" {
		t.Errorf("名稱是 %s", got)
	}
	got := auditRows(t, s)
	if len(got) != 1 || got[0][1] != "yi" || got[0][4] != "ledger.renamed" || got[0][10] != `{"name":"我們家","previousName":"帳本 A"}` {
		t.Errorf("稽核 %q", got)
	}
}
