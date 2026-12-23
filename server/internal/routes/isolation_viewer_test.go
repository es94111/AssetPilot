package routes_test

import (
	"net/http"
	"slices"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 甲是乙共用帳本的檢視者：看得到內容，但任何寫入都不能改到帳本的資料。
// 被移除之後，同樣的請求全部當成外人。
func TestViewerCannotWrite(t *testing.T) {
	t.Parallel()
	v := review47New(t)
	testdb.Exec(t, v.s, "INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES ('ledger-yishared', 'jia', 'viewer', 1)")
	data := func() []string { // 唯讀成員被拒絕時會留下帳本稽核，不算改到資料
		return slices.DeleteFunc(review47Victim(t, v.s), func(line string) bool { return strings.HasPrefix(line, "ledger_audit_log ") })
	}
	before, tried, refused := data(), 0, 0
	run := func(member bool) {
		for _, op := range review47Operations(t) {
			c, _, ok := review47Find(op)
			if !ok || strings.HasPrefix(op, "GET ") || op == "POST /api/ledgers/{ledgerId}/leave" {
				continue
			}
			target, body := c.fill(op, func(int) string { return "yishared" })
			w := v.send("jia", op, target, body, "X-Ledger-Id", "ledger-yishared")
			tried++
			if w.Code == http.StatusForbidden || w.Code == http.StatusNotFound {
				refused++
			}
			if !member && len(review47Leaks(w.Body.String(), target+body)) > 0 {
				t.Errorf("被移除後 %s 仍看得到 %s", op, w.Body)
			}
			if after := data(); !slices.Equal(before, after) {
				gone, added := review47Diff(before, after)
				t.Errorf("%s（成員 %v）改到帳本\n原本 %q\n變成 %q", op, member, gone, added)
				before = after
			}
		}
	}
	run(true)
	if w := v.send("jia", "GET /api/accounts", "/api/accounts", "", "X-Ledger-Id", "ledger-yishared"); w.Code != 200 || len(review47Leaks(w.Body.String(), "")) == 0 {
		t.Errorf("檢視者應該讀得到帳本：%d %s", w.Code, w.Body)
	}
	testdb.Exec(t, v.s, "DELETE FROM ledger_members WHERE user_id = 'jia' AND ledger_id = 'ledger-yishared'")
	before = data()
	run(false)
	t.Logf("寫入請求 %d 個，403 或 404 有 %d 個", tried, refused)
}
