package routes_test

import (
	"errors"
	"io/fs"
	"net/http/httptest"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

// photoFiles 數 owner 的本機照片資料夾裡有幾個檔案。
func photoFiles(t testing.TB, root, owner string) (n int) {
	t.Helper()
	err := filepath.WalkDir(filepath.Join(root, owner), func(_ string, e fs.DirEntry, err error) error {
		if errors.Is(err, fs.ErrNotExist) {
			return nil
		}
		if err == nil && !e.IsDir() {
			n++
		}
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	return n
}

// 掃過所有資料表：刪除共用帳本以後不留下任何一列，別人的資料一列都不少，乙自己的稽核寫著是誰刪的。
func TestDeleteLedgerLeavesNothingBehind(t *testing.T) {
	t.Parallel()
	v := goneNew(t)
	owner, other := v.ledger(), v.ledger()
	r := v.deletion(owner) // 先登入，登入紀錄才不會算成多出來的資料
	before := v.everything()

	// 只屬於使用者本人的表，不會用帳本的擁有者寫入。
	personal := []string{"users", "login_sessions", "notification_capture_grants", "passkey_credentials", "account_recovery_codes",
		"account_recovery_sessions", "api_tokens", "data_operation_audit_log", "login_attempt_logs", "apple_grants"}
	personal = append(personal, v.usersOnly()...)
	for _, columns := range isoColumns(t, v.s) {
		table := columns[0].Table
		if !slices.Contains(personal, table) && !slices.ContainsFunc(before, func(line string) bool {
			return strings.HasPrefix(line, table+" ") && strings.Contains(line, owner)
		}) {
			t.Errorf("%s 沒有這本帳本的測試資料，無法確認會不會留下", table)
		}
	}

	w := httptest.NewRecorder()
	v.Handler.ServeHTTP(w, r)
	if w.Code != 200 || w.Body.String() != `{"success":true}` {
		t.Fatalf("得到 %d %s", w.Code, w.Body)
	}
	for _, line := range v.leftovers(owner) {
		t.Errorf("留下 %s", line)
	}
	gone, added := isoDiff(before, v.everything())
	for _, line := range gone {
		if !strings.Contains(line, owner) {
			t.Errorf("刪掉別的資料：%s", line)
		}
	}
	if len(added) != 1 || !strings.Contains(added[0], `"action": "ledger.delete"`) || !strings.Contains(added[0], `"user_id": "yi"`) ||
		!strings.Contains(added[0], isoLedger(owner)) {
		t.Errorf("多出來的資料：%q", added)
	}
	if len(v.leftovers(other)) == 0 {
		t.Error("另一本帳本也不見了")
	}
	if left := photoFiles(t, v.photos, owner); left > 0 {
		t.Errorf("還有 %d 個照片檔案", left)
	}
	if photoFiles(t, v.photos, "yi") == 0 {
		t.Error("乙個人帳本的照片不見了")
	}
}
