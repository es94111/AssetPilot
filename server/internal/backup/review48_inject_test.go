package backup

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 48 號審查：上傳的備份檔能不能夾帶指令。測試失敗代表問題存在。

func review48Backup(statements ...string) string {
	return backupHeader + "\nBEGIN;\n" + strings.Join(statements, "\n") + "\nCOMMIT;\n"
}

const review48Table = `CREATE TABLE "carrier" ("note" text);`

// 每一種夾帶方式都應該在檢查時就被拒絕，資料庫完全不變。
// 拋棄式測試庫的帳號是最高權限，和 docker-compose.yml 的 assetpilot 帳號相同。
func TestReview48BackupCarriesCommands(t *testing.T) {
	t.Parallel()
	for name, statements := range map[string][]string{
		// E'\'' 對 PostgreSQL 是一個引號，檢查程式卻以為字串還沒結束，後面整段都被當成資料。
		"E 字串後面接其他指令": {review48Table, `INSERT INTO "carrier" ("note") VALUES (E'\'');CREATE FUNCTION review48() RETURNS int LANGUAGE sql AS 'SELECT 48';--');`},
		"VALUES 裡的函式":  {review48Table, `INSERT INTO "carrier" ("note") VALUES (pg_read_file('PG_VERSION'));`},
		"VALUES 裡的子查詢": {review48Table, `INSERT INTO "carrier" ("note") VALUES ((SELECT string_agg(usename, ',') FROM pg_user));`},
		"建表時查詢":         {`CREATE TABLE "carrier" ("note") AS (SELECT pg_ls_tmpdir()::text UNION ALL SELECT version());`},
		"約束裡用跳脫的函式名稱": {
			`CREATE TABLE "carrier" ("note" text);`, `INSERT INTO "carrier" ("note") VALUES ('PG_VERSION');`,
			`ALTER TABLE "carrier" ADD CONSTRAINT "c" CHECK (U&"pg\005fread\005ffile"("note") IS NOT NULL);`,
		},
		"約束後面接其他動作": {
			`CREATE TABLE "carrier" ("note" text);`, `INSERT INTO "carrier" ("note") VALUES ('PG_VERSION');`,
			`ALTER TABLE "carrier" ADD CONSTRAINT "c" CHECK (true), ALTER COLUMN "note" TYPE text USING query_to_xml('select 1', true, false, '')::text;`,
		},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			s := testdb.New(t)
			err := newService(t, s, nil).RestoreSQL(t.Context(), SQLText(review48Backup(statements...)), RestoreOptions{})
			var invalid *ValidationError
			if errors.As(err, &invalid) {
				return
			}
			got := ""
			if testdb.One[bool](t, s, "SELECT to_regclass('carrier') IS NOT NULL") {
				got = testdb.One[string](t, s, "SELECT coalesce(string_agg(note, '|'), '') FROM carrier")
			}
			t.Errorf("沒有被拒絕，錯誤=%v，讀到的內容=%q", err, got)
			if name == "E 字串後面接其他指令" {
				if testdb.One[bool](t, s, "SELECT EXISTS (SELECT 1 FROM pg_proc WHERE proname = 'review48')") {
					t.Error("備份檔成功建立了函式，任何 SQL 都能執行")
				}
			}
		})
	}
}

// 夾帶 COMMIT 之後再失敗：程式以為整個交易都還原了，回報「已回復」，也不重播回復副本。
// 使用者的資料其實已經被刪掉。
func TestReview48EmbeddedCommitDefeatsRollback(t *testing.T) {
	t.Parallel()
	h := newSite(t, testdb.New(t), nil)
	db := h.s.d.Store
	prepareNote(t, db)
	file := review48Backup(review48Table,
		`INSERT INTO "carrier" ("note") VALUES (E'\'');DROP TABLE fixture;COMMIT;SELECT 1/0;--');`)
	w := h.do(upload(t, []byte(file), testPhrase), "super")
	var got reply
	_ = json.Unmarshal(w.Body.Bytes(), &got)
	left := testdb.One[bool](t, db, "SELECT to_regclass('fixture') IS NOT NULL")
	if w.Code == 422 && !left {
		t.Errorf("回應 %d %s，但原本的資料表已經不見了", w.Code, got.Error)
	}
	if got.Before != "" {
		_, err := os.Stat(filepath.Join(filepath.Dir(h.folder()), got.Before))
		t.Log("回復副本還在：", err == nil)
	}
}

// 對照組：Node 也接受同一份備份。
func TestReview48NodeCarriesCommands(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	sql := review48Backup(review48Table,
		`INSERT INTO "carrier" ("note") VALUES (E'\'');INSERT INTO carrier VALUES (pg_read_file('PG_VERSION'));--');`)
	b, err := EncryptArchive(sql, testPhrase)
	if err != nil {
		t.Fatal(err)
	}
	file := filepath.Join(t.TempDir(), "evil.apb")
	if err := os.WriteFile(file, b, 0o600); err != nil {
		t.Fatal(err)
	}
	node(t, s, "import", file)
	t.Errorf("Node 沒有拒絕，讀到伺服器檔案：%q", testdb.One[string](t, s, "SELECT string_agg(note, '|') FROM carrier"))
}
