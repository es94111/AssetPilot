package userdata_test

import (
	"net/http/httptest"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/userdata"
)

// waitForLock 等到有一條連線卡在鎖上。
func waitForLock(t *testing.T, s *store.Store) {
	t.Helper()
	for i := 0; testdb.Waiting(t, s) == 0; i++ {
		if i == 1000 {
			t.Fatal("請求沒有走到等鎖的地方")
		}
		time.Sleep(10 * time.Millisecond)
	}
}

// 刪除帳號通過登入檢查之後在等鎖，這時本人完成復原，所有登入都已撤銷。
//
// 刪除無法還原，所以和發出憑證一樣，在交易裡用 auth.HoldLogin 再確認一次登入，得到 401，資料都還在。
func TestRevokedSessionCannotDeleteAccount(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testapp.User(t, s, "u1", "")
	a := testapp.New(t, s, testapp.Options{})
	a.Token("u1")
	gate, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = gate.Rollback(t.Context()) }()
	if err := userdata.LockAdmins(t.Context(), gate); err != nil {
		t.Fatal(err)
	}
	done := make(chan *httptest.ResponseRecorder, 1)
	r := a.Request("u1", "POST", "/api/account/delete", map[string]string{"confirmEmail": "u1@example.test"})
	go func() {
		w := httptest.NewRecorder()
		a.Handler.ServeHTTP(w, r)
		done <- w
	}()
	waitForLock(t, s)
	if err := a.Deps.Auth.RevokeAllSessions(t.Context(), s.Pool, "u1"); err != nil { // 復原在提交前做的事
		t.Fatal(err)
	}
	if err := gate.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	w := <-done
	if left := testdb.One[int](t, s, "SELECT count(*) FROM users WHERE id = 'u1'"); w.Code != 401 || left != 1 {
		t.Errorf("得到 %d %s，剩下 %d 個帳號", w.Code, w.Body, left)
	}
}
