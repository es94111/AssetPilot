package routes_test

import (
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 還原備份到正在刪除的帳本：整份都不寫入，照片檔案也不留。
func TestRestoreWhileDeleting(t *testing.T) {
	t.Parallel()
	v := goneNew(t)
	owner := v.ledger()
	const path = "/api/account/data-bundle"
	saved := v.Do("yi", "GET", path, nil, "X-Ledger-Id", isoLedger(owner))
	if saved.Code != 200 {
		t.Fatalf("匯出得到 %d %s", saved.Code, saved.Body)
	}
	bundle := saved.Body.Bytes()
	testdb.Exec(t, v.s, "DELETE FROM transactions WHERE user_id = $1", owner)
	testdb.Exec(t, v.s, "DELETE FROM transaction_attachments WHERE user_id = $1", owner)
	r := v.Request("yi", "POST", path+"?ledgerId="+isoLedger(owner), bundle)
	w := httptest.NewRecorder()
	deleted := v.during(owner, func() { v.Handler.ServeHTTP(w, r) })
	if deleted.Code != 200 || w.Code < 400 {
		t.Errorf("刪除 %d，還原 %d %s", deleted.Code, w.Code, w.Body)
	}
	for _, line := range v.leftovers(owner) {
		t.Errorf("留下 %s", line)
	}
	if n := photoFiles(t, v.photos, owner); n > 0 {
		t.Errorf("留下 %d 張照片", n)
	}
	alive := v.ledger() // 對照組：同一份備份還原到還在的帳本會成功
	if w := v.Do("yi", "POST", path+"?ledgerId="+isoLedger(alive), bundle); w.Code != 200 {
		t.Fatalf("還原得到 %d %s", w.Code, w.Body)
	}
}

// AI 工具不經過網頁的帳本檢查，也不能寫進正在刪除的帳本。
func TestMCPWhileDeleting(t *testing.T) {
	t.Parallel()
	v := goneNew(t)
	testdb.Exec(t, v.s, `INSERT INTO mcp_credentials (id, user_id, name, token_hash, created_at, last_used_at, expires_at, revoked_at, allow_create, allow_update_note)
		VALUES ('mcp-yi', 'yi', 'x', encode(sha256('ap_mcp_yi'), 'hex'), 1, 0, 0, 0, 1, 1)`)
	create := func(owner string) *httptest.ResponseRecorder {
		body := `{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"create_transaction","arguments":{"type":"expense","amount":1,"note":"午餐","idempotencyKey":"key-1",
			"accountId":"accounts-id-` + owner + `","categoryId":"categories-id-` + owner + `","ledgerId":"` + isoLedger(owner) + `"}}}`
		return v.send("", "POST /api/mcp", "/api/mcp", body, "Origin", "", "Authorization", "Bearer ap_mcp_yi", "Accept", "application/json, text/event-stream", "Content-Type", "application/json")
	}
	count := func(owner string) int {
		return testdb.One[int](t, v.s, "SELECT count(*) FROM transactions WHERE user_id = $1 AND note = '午餐'", owner)
	}
	alive := v.ledger()
	if w := create(alive); count(alive) != 1 { // 對照組：帳本還在時真的會寫入
		t.Fatalf("沒有新增：%d %s", w.Code, w.Body)
	}
	owner := v.ledger()
	var w *httptest.ResponseRecorder
	deleted := v.during(owner, func() { w = create(owner) })
	if deleted.Code != 200 || !strings.Contains(w.Body.String(), "找不到帳本或沒有存取權") {
		t.Errorf("刪除得到 %d，AI 工具得到 %s", deleted.Code, w.Body)
	}
	for _, line := range v.leftovers(owner) {
		t.Errorf("留下 %s", line)
	}
}
