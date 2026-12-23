package app

import (
	"bytes"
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
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 48 號審查：還原期間的暫停是不是真的有效。測試失敗代表問題存在。

// 第一次還原的結果不明時，resume 會檢查失敗並在背景每秒重試，接著自動回復馬上又暫停一次。
// 背景重試不知道又暫停了，資料庫一恢復就把服務打開，回復的途中請求全部放行。
func TestReview48RetryReopensDuringSecondRestore(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	a := start(t, "", s, nil)
	if err := a.Check(t.Context()); err != nil {
		t.Fatal(err)
	}
	token := signIn(t, a, "u1")
	first := a.Deps.Pause()
	testdb.Exec(t, s, "ALTER TABLE users RENAME COLUMN timezone TO old_timezone") // 代表資料庫剛好連不上，檢查不過
	first(t.Context())
	second := a.Deps.Pause() // 自動回復開始
	defer func() { second(t.Context()) }()
	testdb.Exec(t, s, "ALTER TABLE users RENAME COLUMN old_timezone TO timezone")
	for deadline := time.Now().Add(3 * time.Second); time.Now().Before(deadline); time.Sleep(10 * time.Millisecond) {
		if a.ready() == nil {
			w := get(a, "/api/accounts/app-test", token)
			t.Fatalf("第二次還原還沒結束就放行，請求得到 %d", w.Code)
		}
	}
}

// 還原一份較舊的備份：回應「還原成功，請重新登入」，之後整個網站都是 503。
// 還原的 API 自己也被擋住，管理員連換回還原前的副本都做不到。
func TestReview48OldBackupLocksEverybodyOut(t *testing.T) {
	const phrase = "review 48 passphrase only"
	s := testdb.New(t)
	testdb.User(t, s, "boss")
	testdb.Exec(t, s, "UPDATE users SET is_admin = 1, admin_role = 'super'")
	data := t.TempDir()
	a := start(t, "", s, map[string]string{"GO_ROUTES": "all", "ENV_PATH": filepath.Join(data, ".env")})
	if err := a.Check(t.Context()); err != nil {
		t.Fatal(err)
	}
	token := signIn(t, a, "boss")

	// 舊版的備份少一個欄位。
	testdb.Exec(t, s, "ALTER TABLE user_settings DROP COLUMN push_dividend")
	var sql strings.Builder
	if _, err := backup.From(a.Deps).CreateSQL(t.Context(), &sql, backup.SQLOptions{}); err != nil {
		t.Fatal(err)
	}
	testdb.Exec(t, s, "ALTER TABLE user_settings ADD COLUMN push_dividend bigint DEFAULT 1 NOT NULL")
	if err := a.verify(t.Context()); err != nil {
		t.Fatal("還原前要正常：", err)
	}

	w := importBackup(t, a, []byte(sql.String()), phrase, token)
	var reply struct {
		Message string `json:"message"`
		Before  string `json:"beforeRestorePath"`
	}
	_ = json.Unmarshal(w.Body.Bytes(), &reply)
	if w.Code != 200 {
		t.Fatal("還原：", w.Code, w.Body)
	}
	t.Log("管理員看到：", reply.Message)
	time.Sleep(500 * time.Millisecond) // retry 是 20 毫秒，已經重試很多次
	if w := get(a, "/api/accounts/app-test", token); w.Code != 200 {
		t.Errorf("回報成功之後，一般 API 得到 %d %s", w.Code, w.Body)
	}
	snapshot, err := os.ReadFile(filepath.Join(data, reply.Before))
	if err != nil {
		t.Fatal(err)
	}
	if w := importBackup(t, a, snapshot, phrase, token); w.Code != 200 {
		t.Errorf("想換回還原前的副本，得到 %d %s", w.Code, w.Body)
	}
}

func importBackup(t *testing.T, a *App, file []byte, phrase, token string) *httptest.ResponseRecorder {
	t.Helper()
	var b bytes.Buffer
	form := multipart.NewWriter(&b)
	_ = form.WriteField("passphrase", phrase)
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
	return w
}
