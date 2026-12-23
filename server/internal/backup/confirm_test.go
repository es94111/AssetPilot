package backup_test

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const needPasskey = `{"error":"為了安全，請重新登入，並在五分鐘內再操作一次","reauthRequired":true,"reauth":"passkey"}`

func send(a *testapp.App, r *http.Request) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	a.Handler.ServeHTTP(w, r)
	return w
}

// oldAdmin 建立一位有 Passkey、登入超過五分鐘的超級管理員。
func oldAdmin(t *testing.T, env map[string]string) (*testapp.App, *store.Store) {
	t.Helper()
	s := testdb.New(t)
	testapp.User(t, s, "root", "super")
	testdb.Exec(t, s, "INSERT INTO passkey_credentials (credential_id, user_id, public_key, algorithm, created_at) VALUES ('p', 'root', 'k', 'ES256', '2026-12-24')")
	a := testapp.New(t, s, testapp.Options{Env: env})
	a.Token("root")
	testdb.Exec(t, s, "UPDATE login_sessions SET login_at = login_at - 300001")
	return a, s
}

// 偷到超級管理員舊登入的人不能帶走或換掉整個資料庫。拒絕要在查看內容以前，也不能快取。
func TestWholeDatabaseNeedsConfirmation(t *testing.T) {
	t.Parallel()
	a, s := oldAdmin(t, nil)
	export := func() *http.Request {
		return a.Request("root", "POST", "/api/database/export", map[string]string{"passphrase": "correct horse battery"}, "Content-Type", "application/json")
	}
	// 超過上限的檔案若先看內容會得到 413。
	restore := a.Request("root", "POST", "/api/database/import", []byte("--b"), "Content-Type", "multipart/form-data; boundary=b")
	restore.ContentLength = 300 << 20
	for path, r := range map[string]*http.Request{"匯出": export(), "還原": restore} {
		w := send(a, r)
		if w.Code != http.StatusForbidden || w.Body.String() != needPasskey || w.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("%s：得到 %d %s %v", path, w.Code, w.Body, w.Header())
		}
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM data_operation_audit_log WHERE action IN ('download_backup', 'restore_backup')"); n != 0 {
		t.Errorf("被拒絕卻有 %d 筆成功的稽核", n)
	}

	// 沒有任何登入方式的人沒有東西可以確認，照舊可以使用。
	testdb.Exec(t, s, "DELETE FROM passkey_credentials")
	if w := send(a, export()); w.Code != 200 {
		t.Errorf("沒有登入方式的人：得到 %d %s", w.Code, w.Body)
	}
	testdb.Exec(t, s, "INSERT INTO passkey_credentials (credential_id, user_id, public_key, algorithm, created_at) VALUES ('p', 'root', 'k', 'ES256', '2026-12-24')")
	testdb.Exec(t, s, "UPDATE login_sessions SET login_at = login_at + 1")
	if w := send(a, export()); w.Code != 200 {
		t.Errorf("五分鐘內登入過：得到 %d %s", w.Code, w.Body)
	}
}

// 換成自己的儲存桶再按備份，等於整庫匯出。只改前綴，或送回和現在相同的位置時不用確認。
func TestMovingMegaBackupsNeedsConfirmation(t *testing.T) {
	t.Parallel()
	a, _ := oldAdmin(t, map[string]string{"MEGA_S4_BUCKET": "ours", "MEGA_S4_ACCESS_KEY_ID": "id", "MEGA_S4_SECRET_ACCESS_KEY": "not-real"})
	const path = "/api/database/mega-s4"
	for _, body := range []string{
		`{"bucket":"theirs"}`, `{"region":"eu-central-2"}`, `{"endpoint":"https://s3.evil.example"}`, `{"accessKeyId":"id"}`, `{"secretAccessKey":"not-real"}`,
		`{"bucket":""}`, `{"prefix":"x","bucket":"theirs"}`,
	} {
		if w := a.Do("root", "PUT", path, []byte(body)); w.Code != 403 || w.Body.String() != needPasskey {
			t.Errorf("%s：得到 %d %s", body, w.Code, w.Body)
		}
	}
	for _, body := range []string{`{"prefix":"archive"}`, `{"bucket":" ours ","region":"eu-central-1","prefix":"again"}`} {
		// 這個網站沒有設定檔可以寫，通過確認之後會在寫入時失敗。寫入的結果見 TestMegaSettings。
		if w := a.Do("root", "PUT", path, []byte(body)); w.Code != 500 {
			t.Errorf("%s：得到 %d %s", body, w.Code, w.Body)
		}
	}
}
