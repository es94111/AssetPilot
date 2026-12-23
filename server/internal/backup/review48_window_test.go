package backup

import (
	"context"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 48 號審查：還原的結果不明時，會用回復副本再還原一次。兩次還原之間服務已經重新開放，
// 這時存成功的資料會被第二次還原蓋掉，而且不在任何副本裡。測試失敗代表問題存在。
func TestReview48WriteBetweenRestoreAndRecovery(t *testing.T) {
	t.Parallel()
	real := testdb.New(t)
	testdb.User(t, real, "u1")
	sql := dumpText(t, newService(t, real, nil), SQLOptions{})
	c := real.Pool.Config().ConnConfig
	cut := cutAfterCommit(t, net.JoinHostPort(c.Host, fmt.Sprint(c.Port)))
	through, err := store.OpenTimeout(t.Context(), fmt.Sprintf("postgres://%s:%s@%s/%s", c.User, c.Password, cut.addr, c.Database), 5, 10*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(through.Pool.Close)
	h := newSite(t, through, map[string]string{"DATABASE_URL": databaseURL(real)})
	rounds := 0
	h.s.d.Pause = func() func(context.Context) {
		return func(context.Context) {
			if rounds++; rounds > 1 {
				return
			}
			// 正式程式這時會檢查結構，通過就把 ready 打開。使用者的下一個請求就會寫進來。
			if _, err := real.VerifySchema(t.Context()); err != nil {
				t.Error("這時結構檢查應該通過：", err)
			}
			testdb.Exec(t, real, "INSERT INTO accounts (id, user_id, name) VALUES ('between', 'u1', '兩次還原之間新增的帳戶')")
		}
	}
	cut.armed.Store(true)
	want(t, "COMMIT 的回覆遺失", h.do(upload(t, []byte(sql), testPhrase), "super"), 422, "RESTORE_FAILED_ROLLED_BACK")
	if rounds != 2 {
		t.Fatalf("應該還原兩次，得到 %d", rounds)
	}
	if testdb.One[int](t, real, "SELECT count(*) FROM accounts WHERE id = 'between'") != 1 {
		t.Error("使用者看到存檔成功的帳戶不見了，回復副本裡也沒有")
	}
}

// 寫回復副本時程式被強制結束（停電、OOM），留下的 .tmp 永遠不會被清掉。每次最多約 200 MB。
func TestReview48LeftoverSnapshotIsNeverRemoved(t *testing.T) {
	t.Parallel()
	h := newSite(t, testdb.New(t), nil)
	prepareNote(t, h.s.d.Store)
	if err := os.MkdirAll(h.folder(), 0o700); err != nil {
		t.Fatal(err)
	}
	old := filepath.Join(h.folder(), "before-restore-20250101000000-00000000-0000-4000-8000-000000000000.apb.tmp")
	if err := os.WriteFile(old, []byte("寫到一半"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.Chtimes(old, fixedNow.AddDate(-1, 0, 0), fixedNow.AddDate(-1, 0, 0)); err != nil {
		t.Fatal(err)
	}
	w := h.do(upload(t, []byte(dumpText(t, h.s, SQLOptions{})), testPhrase), "super")
	if w.Code != 200 {
		t.Fatal(w.Code, w.Body)
	}
	var left []string
	for _, f := range h.copies() {
		if strings.HasSuffix(f.Name(), ".tmp") {
			left = append(left, f.Name())
		}
	}
	if len(left) > 0 {
		t.Errorf("一年前中斷的副本還在：%q", left)
	}
}
