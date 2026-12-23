package app

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"mime/multipart"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/backup"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 前一次暫停留下的背景重試，不能在下一次暫停期間把服務打開。
func TestRetryDoesNotReopenNextPause(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	a := start(t, "", s, nil)
	if err := a.Check(t.Context()); err != nil {
		t.Fatal(err)
	}
	first := a.Deps.Pause()
	testdb.Exec(t, s, "ALTER TABLE users RENAME COLUMN timezone TO old_timezone") // 代表資料庫剛好連不上，檢查不過
	first(t.Context())
	second := a.Deps.Pause()
	testdb.Exec(t, s, "ALTER TABLE users RENAME COLUMN old_timezone TO timezone")
	first(t.Context()) // 舊的 resume 再呼叫一次也沒有作用
	for range 20 {     // retry 是 20 毫秒
		if err := a.verify(t.Context()); err != nil {
			t.Fatal(err)
		}
		if a.ready() == nil {
			t.Fatal("第二次還沒結束就放行")
		}
		time.Sleep(5 * time.Millisecond)
	}
	second(t.Context())
	if a.ready() != nil {
		t.Error("結束後沒有恢復")
	}
}

const restorePhrase = "restore tests passphrase only"

// boss 啟動一個可以登入的網站，回傳超級管理員的登入憑證。
func boss(t *testing.T, s *store.Store, env map[string]string) (a *App, token, data string) {
	t.Helper()
	data = t.TempDir()
	all := map[string]string{"GO_ROUTES": "all", "ENV_PATH": filepath.Join(data, ".env"), "API_TOKEN_ENCRYPTION_KEY": strings.Repeat("0", 64)}
	for k, v := range env {
		all[k] = v
	}
	testdb.User(t, s, "boss")
	testdb.Exec(t, s, "UPDATE users SET is_admin = 1, admin_role = 'super'")
	a = start(t, "", s, all)
	if err := a.Check(t.Context()); err != nil {
		t.Fatal(err)
	}
	return a, signIn(t, a, "boss"), data
}

func exportSQL(t *testing.T, a *App) []byte {
	t.Helper()
	var sql bytes.Buffer
	if _, err := backup.From(a.Deps).CreateSQL(t.Context(), &sql, backup.SQLOptions{}); err != nil {
		t.Fatal(err)
	}
	return sql.Bytes()
}

type restoreReply struct {
	Error   string `json:"error"`
	Message string `json:"message"`
	Before  string `json:"beforeRestorePath"`
}

func importBackup(t *testing.T, a *App, file []byte, token string) (int, restoreReply) {
	t.Helper()
	var b bytes.Buffer
	form := multipart.NewWriter(&b)
	_ = form.WriteField("passphrase", restorePhrase)
	part, err := form.CreateFormFile("file", "backup.apb")
	if err != nil {
		t.Fatal(err)
	}
	_, _ = part.Write(file)
	_ = form.Close()
	r := httptest.NewRequestWithContext(t.Context(), "POST", "/api/database/import", &b)
	r.Header.Set("Content-Type", form.FormDataContentType())
	r.Header.Set("Origin", "http://"+r.Host)
	r.Header.Set("Cookie", auth.CookieName+"="+token)
	w := httptest.NewRecorder()
	a.Handler.ServeHTTP(w, r)
	var reply restoreReply
	if err := json.Unmarshal(w.Body.Bytes(), &reply); err != nil {
		t.Fatal(w.Code, w.Body)
	}
	return w.Code, reply
}

// 還原後網站會停用的備份要整個拒絕，說明原因，而且之後照常服務、也能再還原一次。
func TestRefusedRestoreKeepsSiteRunning(t *testing.T) {
	root := func(b byte) map[string]string {
		return map[string]string{"KEYRING_ENABLE": "true", "KEYRING_ROOT_KEK": base64.StdEncoding.EncodeToString(bytes.Repeat([]byte{b}, 32))}
	}
	for _, c := range []struct {
		name   string
		env    map[string]string
		backup func(t *testing.T, a *App) []byte
		want   []string
	}{
		{"版本較舊", nil, func(t *testing.T, a *App) []byte {
			testdb.Exec(t, a.Deps.Store, "ALTER TABLE user_settings DROP COLUMN push_dividend")
			sql := exportSQL(t, a)
			testdb.Exec(t, a.Deps.Store, "ALTER TABLE user_settings ADD COLUMN push_dividend bigint DEFAULT 1 NOT NULL")
			return sql
		}, []string{"版本較舊", "再升級"}},
		{"根金鑰不同", root(1), func(t *testing.T, _ *App) []byte {
			other, _, _ := boss(t, testdb.New(t), root(2))
			return exportSQL(t, other)
		}, []string{"另一把根金鑰", "KEYRING_ROOT_KEK", "搬遷包"}},
		{"有金鑰環，這裡卻沒有設定根金鑰", nil, func(t *testing.T, _ *App) []byte {
			other, _, _ := boss(t, testdb.New(t), root(2))
			return exportSQL(t, other)
		}, []string{"另一把根金鑰"}},
	} {
		t.Run(c.name, func(t *testing.T) {
			a, token, data := boss(t, testdb.New(t), c.env)
			code, reply := importBackup(t, a, c.backup(t, a), token)
			if code != 422 || reply.Error != "RESTORE_FAILED_ROLLED_BACK" {
				t.Fatal(code, reply)
			}
			for _, text := range c.want {
				if !strings.Contains(reply.Message, text) {
					t.Errorf("說明少了「%s」：%s", text, reply.Message)
				}
			}
			if w := get(a, "/api/accounts/app-test", token); w.Code != 200 {
				t.Errorf("拒絕之後網站停用了：%d %s", w.Code, w.Body)
			}
			snapshot, err := os.ReadFile(filepath.Join(data, reply.Before))
			if err != nil {
				t.Fatal(err)
			}
			if code, reply := importBackup(t, a, snapshot, token); code != 200 {
				t.Errorf("不能再還原一次：%d %+v", code, reply)
			}
			if w := get(a, "/api/accounts/app-test", token); w.Code != 200 {
				t.Errorf("還原成功後網站停用了：%d %s", w.Code, w.Body)
			}
		})
	}
}
