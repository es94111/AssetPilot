package backup

import (
	"encoding/json"
	"log/slog"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestMegaBackup(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	prepareNote(t, db)
	unset := newSite(t, db, nil)
	w := unset.json("super", "POST", "/api/database/mega-s4", phraseBody)
	if w.Code != 400 || !strings.Contains(w.Body.String(), `"error":"MEGA S4 尚未設定"`) || !strings.Contains(w.Body.String(), "MEGA_S4_BUCKET") {
		t.Error("沒有設定：", w.Code, w.Body)
	}
	want(t, "先檢查密語", unset.json("super", "POST", "/api/database/mega-s4", "{}"), 400, "invalid_passphrase")

	h := newSite(t, db, map[string]string{
		"MEGA_S4_ENDPOINT": "https://s3.eu-central-1.s4.mega.io", "MEGA_S4_BUCKET": "disposable", "MEGA_S4_ACCESS_KEY_ID": "id", "MEGA_S4_SECRET_ACCESS_KEY": "synthetic-secret",
	})
	w = h.json("super", "POST", "/api/database/mega-s4", phraseBody)
	var got struct {
		OK       bool   `json:"ok"`
		Filename string `json:"filename"`
		Bucket   string `json:"bucket"`
		Key      string `json:"key"`
		ETag     string `json:"etag"`
		ByteSize int    `json:"byteSize"`
	}
	if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil || w.Code != 200 || !got.OK || got.Bucket != "disposable" || got.Key != "assetpilot/"+got.Filename || w.Header().Get("Cache-Control") != "no-store" {
		t.Fatal(w.Code, w.Body)
	}
	object := h.s.bucket().objects["/disposable/"+got.Key]
	if len(object) != got.ByteSize || strings.Contains(string(object), "original") {
		t.Error("上傳的內容沒有加密，或大小不符")
	}
	if sql, err := DecryptArchive(object, testPhrase); err != nil || !strings.Contains(sql, "original") {
		t.Error("上傳的備份解不回來：", err)
	}
	h.s.bucket().refuse = true
	want(t, "上傳失敗", h.json("super", "POST", "/api/database/mega-s4", phraseBody), 500, "backup_failed")
	audits := testdb.One[string](t, db, "SELECT string_agg(result || metadata, E'\n' ORDER BY result) FROM data_operation_audit_log WHERE action = 'mega_s4_backup'")
	if !strings.HasPrefix(audits, "failed{\"failure_reason\":\"mega_s4_backup_failed\"}\nsuccess{\"byteSize\":") || strings.Contains(audits, "synthetic-secret") {
		t.Error(audits)
	}
}

func TestMegaSettings(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	path := filepath.Join(t.TempDir(), ".env")
	if err := os.WriteFile(path, []byte("# 保留\nMEGA_S4_REGION=eu-central-2\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	env, err := config.LoadWith(slog.New(slog.DiscardHandler), config.Options{GenerateSecrets: true, Base: config.FromMap(map[string]string{"ENV_PATH": path, "DATABASE_URL": databaseURL(db)})})
	if err != nil {
		t.Fatal(err)
	}
	s := serviceWith(t, db, env)
	h := &site{router(s), t, s}
	for _, body := range []string{"", "{", "{}", `{"bucket":null,"unknown":"x"}`} {
		if w := h.json("admin", "PUT", "/api/database/mega-s4", body); w.Code != 400 || w.Body.String() != `{"error":"未提供任何欄位"}` {
			t.Errorf("%q：%d %s", body, w.Code, w.Body)
		}
	}
	for _, bucket := range []string{`photos\nJWT_SECRET=x`, `photos\rA=1`, `a\u0000b`, `a\u2028b`} {
		if w := h.json("admin", "PUT", "/api/database/mega-s4", `{"region":"r","bucket":"`+bucket+`"}`); w.Code != 400 || w.Body.String() != `{"error":"設定不能包含換行或控制字元"}` {
			t.Errorf("%s 得到 %d %s", bucket, w.Code, w.Body)
		}
	}
	if w := h.json("admin", "PUT", "/api/database/mega-s4", `{"endpoint":"http://127.0.0.1","bucket":"changed"}`); w.Code != 400 {
		t.Error("不安全的端點應拒絕：", w.Code, w.Body)
	}
	w := h.json("admin", "PUT", "/api/database/mega-s4", `{"bucket":" photos ","prefix":"","accessKeyId":"id","secretAccessKey":"synthetic-secret"}`)
	if w.Code != 200 || w.Header().Get("Cache-Control") != "no-store, max-age=0" || !strings.Contains(w.Body.String(), `"bucket":"photos"`) || !strings.Contains(w.Body.String(), `"region":"eu-central-2"`) || strings.Contains(w.Body.String(), "synthetic-secret") {
		t.Error(w.Code, w.Header(), w.Body)
	}
	if again := h.json("readonly", "GET", "/api/database/mega-s4", ""); again.Body.String() != w.Body.String() {
		t.Error("讀到的設定不同：", again.Body)
	}
	saved, err := os.ReadFile(path)
	if err != nil || !strings.HasPrefix(string(saved), "# 保留\n") || !strings.Contains(string(saved), "\nMEGA_S4_BUCKET=photos\n") || strings.Contains(string(saved), "changed") {
		t.Errorf("%v\n%s", err, saved)
	}
	if got := testdb.One[string](t, db, "SELECT string_agg(action || metadata, '|') FROM data_operation_audit_log"); got != `mega_s4_config_update{"bucket":"photos"}` {
		t.Error(got)
	}
}
