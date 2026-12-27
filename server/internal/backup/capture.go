package backup

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json/v2"
	"errors"
	"io"
	"io/fs"
	"net/http"
	"os"
	"path/filepath"
	"reflect"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/attachments"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/objectstore"
	"github.com/es94111/AssetPilot/server/internal/store"
)

// 把資料庫、設定與附件收進一個暫存資料夾，再交給 restic。對應 lib/resticBackupCapture.ts。

const (
	gapMissing = "missing_file"
	gapDecrypt = "decrypt_failed"
	// gapDeleted 是匯出資料庫之後才被使用者刪除的附件。還原後資料庫會有這一筆，但沒有檔案，不算缺件。
	gapDeleted = "deleted"
	dumpLimit  = 30 * time.Minute
)

// knownGaps 對應 knownAttachmentGaps：管理員逐筆確認過找不回來的附件。
func knownGaps(env config.Env) (map[string]string, error) {
	input := env.Get("ASSETPILOT_RESTIC_KNOWN_GAPS")
	if input == "" {
		return nil, nil
	}
	var gaps map[string]string
	err := json.Unmarshal([]byte(input), &gaps)
	valid := err == nil && gaps != nil
	for id, reason := range gaps {
		valid = valid && id != "" && (reason == gapMissing || reason == gapDecrypt)
	}
	if !valid {
		return nil, resticError("invalid_known_gaps")
	}
	return gaps, nil
}

type manifestDatabase struct {
	File   string `json:"file"`
	SHA256 string `json:"sha256"`
}

type manifestAttachment struct {
	ID        string  `json:"id"`
	Storage   string  `json:"storage"`
	LocalPath *string `json:"localPath"`
	ObjectKey *string `json:"objectKey"`
	Bucket    *string `json:"bucket"`
	Endpoint  *string `json:"endpoint"`
	File      string  `json:"file,omitzero"`
	Bytes     *int    `json:"bytes,omitzero"`
	SHA256    string  `json:"sha256,omitzero"`
	Gap       string  `json:"gap,omitzero"`
}

type manifest struct {
	Format      int                  `json:"format"`
	RunID       string               `json:"runId"`
	Database    manifestDatabase     `json:"database"`
	KnownGaps   int64                `json:"knownGaps"`
	Attachments []manifestAttachment `json:"attachments"`
}

// capture 對應 captureResticBackup，回傳 manifest.json 的內容。watch 監看 conn，斷線時取消 ctx。
func (s *Service) capture(ctx context.Context, conn *pgx.Conn, watch func() (stop func()), dir, runID string) ([]byte, error) {
	gaps, err := knownGaps(s.d.Env)
	if err != nil {
		return nil, err
	}
	rows, sum, err := s.captureDatabase(ctx, conn, watch, dir)
	if err != nil {
		s.d.Log.Warn("Restic 備份匯出資料庫失敗", "err", err)
		return nil, resticError("database_export_failed")
	}
	defer watch()()
	if err := captureDeployment(ctx, s.d.Env, dir); errors.Is(err, errBackupRecipient) {
		return nil, err
	} else if err != nil {
		return nil, resticError("app_data_read_failed")
	}
	if err := os.Mkdir(filepath.Join(dir, "attachments"), 0o700); err != nil {
		return nil, err
	}
	m := manifest{Format: 1, RunID: runID, Database: manifestDatabase{"database.dump", sum}, Attachments: []manifestAttachment{}}
	for _, row := range rows {
		if err := ctx.Err(); err != nil {
			return nil, err
		}
		a, err := s.captureAttachment(ctx, row, dir, gaps[row.ID])
		if err != nil {
			return nil, err
		}
		if a.Gap == gapMissing || a.Gap == gapDecrypt {
			m.KnownGaps++
		}
		m.Attachments = append(m.Attachments, a)
	}
	b, err := json.Marshal(m)
	if err != nil {
		return nil, err
	}
	return b, os.WriteFile(filepath.Join(dir, "manifest.json"), b, 0o600)
}

// captureDatabase 用同一個快照讀附件清單與執行 pg_dump，兩者才不會對不起來。
func (s *Service) captureDatabase(ctx context.Context, conn *pgx.Conn, watch func() (stop func()), dir string) (rows []attachments.Row, sum string, err error) {
	err = pgx.BeginTxFunc(ctx, conn, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly}, func(tx pgx.Tx) error {
		if err := pin(ctx, tx); err != nil { // 等 pg_dump 時這個交易是閒置的，中斷的話快照就失效
			return err
		}
		var snapshot string
		var version int
		if err := tx.QueryRow(ctx, "SELECT pg_export_snapshot(), current_setting('server_version_num')::int").Scan(&snapshot, &version); err != nil {
			return err
		}
		found, err := tx.Query(ctx, `SELECT id, user_id, transaction_id, storage, local_path, object_key, bucket, endpoint,
			filename, mime_type, byte_size, created_at FROM public.transaction_attachments ORDER BY id`)
		if err != nil {
			return err
		}
		if rows, err = pgx.CollectRows(found, pgx.RowToStructByPos[attachments.Row]); err != nil {
			return err
		}
		defer watch()()
		return s.pgDump(ctx, conn.Config(), dir, snapshot, version)
	})
	if err != nil {
		return nil, "", err
	}
	sum, err = hashFile(filepath.Join(dir, "database.dump"))
	return rows, sum, err
}

func (s *Service) pgDump(ctx context.Context, cfg *pgx.ConnConfig, dir, snapshot string, version int) (err error) {
	env := s.d.Env
	name := "pg_dump"
	// pg_dump 不能匯出比自己新的伺服器，映像裡只有 17 與 19 版，所以 PostgreSQL 18 也用 19 版。
	if version >= 180000 {
		name = orDefault(env.Get("ASSETPILOT_PG_DUMP_19"), name)
	}
	// 密碼只經由環境變數傳遞。HOME 換成暫存資料夾，pg_dump 才不會讀到家目錄的連線設定。
	variables := store.PgDumpEnv(cfg, env)
	variables = append(variables, "HOME="+dir)
	if needsSystemCAs(variables) {
		roots := filepath.Join(dir, "pg-dump-ca.pem")
		defer func() { err = errors.Join(err, removeIfExists(roots)) }()
		if err := writeSystemCAs(env, roots); err != nil {
			return err
		}
		variables = append(variables, "PGSSLROOTCERT="+roots)
	}
	_, err = runTool(ctx, tool{
		name: name, path: env.Get("PATH"), env: variables, limit: dumpLimit,
		args: []string{
			"--format=custom", "--compress=0", "--schema=public", "--no-owner", "--no-privileges",
			"--no-password", "--lock-wait-timeout=15s", "--snapshot", snapshot, "--file", filepath.Join(dir, "database.dump"),
		},
	})
	return err
}

func hashFile(file string) (string, error) {
	f, err := os.Open(file)
	if err != nil {
		return "", err
	}
	defer func() { _ = f.Close() }()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

// captureAttachment 保存原本的加密內容，同時確認目前的金鑰解得開、大小相符。
func (s *Service) captureAttachment(ctx context.Context, row attachments.Row, dir, expected string) (manifestAttachment, error) {
	saved := manifestAttachment{
		ID: row.ID, Storage: row.Storage, LocalPath: row.LocalPath, ObjectKey: row.ObjectKey, Bucket: row.Bucket, Endpoint: row.Endpoint,
	}
	files := attachments.From(s.d)
	stored, err := files.ReadStored(ctx, row, true)
	if err != nil {
		var remote *objectstore.ReadError
		missing := errors.Is(err, fs.ErrNotExist) || errors.As(err, &remote) && remote.Status == http.StatusNotFound
		switch {
		case missing && expected == gapMissing:
			saved.Gap = gapMissing
			return saved, nil
		case missing:
			return s.recheck(ctx, row, saved, resticError("attachment_missing"))
		}
		return saved, resticError("attachment_read_failed")
	}
	plain, err := files.DecryptPhoto(ctx, row.UserID, stored.Body)
	switch {
	case err != nil && expected != gapDecrypt:
		return saved, resticError("attachment_decryption_failed")
	case err != nil:
		saved.Gap = gapDecrypt
	case row.ByteSize != nil && *row.ByteSize > 0 && int64(len(plain)) != *row.ByteSize:
		return s.recheck(ctx, row, saved, resticError("attachment_size_changed"))
	}
	if stored.Location != nil {
		saved.Bucket, saved.Endpoint = &stored.Location.Bucket, &stored.Location.Endpoint
	}
	size := len(stored.Body)
	saved.File, saved.Bytes, saved.SHA256 = "attachments/"+hexSum([]byte(row.ID)), &size, hexSum(stored.Body)
	return saved, os.WriteFile(filepath.Join(dir, saved.File), stored.Body, 0o600)
}

// errAttachmentMoved 表示附件在匯出資料庫之後換了位置或內容，例如重新壓縮。
//
// 這份資料庫匯出檔記的是舊的位置、大小與格式，只換上新的檔案，還原後就對不起來，所以整次備份要重新開始。
var errAttachmentMoved = errors.New("附件在備份途中改變")

// recheck 在找不到檔案或大小不符時重新讀一次資料庫。已經刪除就略過，和匯出時相同才是真的有問題。
// 刪除與壓縮都是先更新資料庫再刪檔案，所以這時一定看得到。
func (s *Service) recheck(ctx context.Context, row attachments.Row, saved manifestAttachment, problem error) (manifestAttachment, error) {
	now, err := optional(s.queries().BackupAttachment(ctx, row.ID))
	switch {
	case err != nil:
		return saved, err
	case now == nil:
		saved.Gap = gapDeleted
		return saved, nil
	case !reflect.DeepEqual(attachments.Row(*now), row):
		return saved, errAttachmentMoved
	}
	return saved, problem
}

func removeIfExists(file string) error {
	if err := os.Remove(file); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	return nil
}
