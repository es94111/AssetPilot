package backup

import (
	"context"
	"errors"
	"io"
	"net/http"
	"os"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/store"
)

type handlers struct{ *Service }

// Register 登記整庫備份、還原、MEGA S4 與 Restic 的操作。
func Register(rt *httpapi.Router, d *core.Deps) {
	h := handlers{From(d)}
	super := func(next access.Handler) httpapi.Handler { return neverCached(d.Access.SuperAdmin(next)) }
	rt.API("admin", "POST /api/database/export", super(h.export))
	rt.API("admin", "POST /api/database/import", super(h.restoreUpload))
	rt.API("admin", "GET /api/database/mega-s4", d.Access.Admin(h.megaStatus))
	rt.API("admin", "POST /api/database/mega-s4", super(h.megaBackup))
	rt.API("admin", "PUT /api/database/mega-s4", d.Access.Admin(h.megaSettings))
	rt.API("admin", "GET /api/database/restic", super(h.resticStatus))
	rt.API("admin", "PUT /api/database/restic", super(h.resticSettings))
	rt.API("admin", "POST /api/database/restic", super(h.resticRequest))
}

// neverCached 對應 noStoreBackupResponse：登入或權限不足的回應也不能快取。
func neverCached(next httpapi.Handler) httpapi.Handler {
	return func(r *http.Request) (*httpapi.Response, error) {
		resp, err := next(r)
		var reject *httpapi.RejectError
		if errors.As(err, &reject) {
			denied := *reject.Response
			denied.Header = denied.Header.Clone()
			denied.Header.Set("Cache-Control", "no-store")
			return &denied, nil
		}
		return resp, err
	}
}

// encryptedFile 把整個資料庫加密寫到暫存檔，位置在檔案開頭，回傳大小。
//
// 驗證標籤在檔案前面，要全部讀完才算得出來，所以先寫到磁碟再送出。磁碟上只有密文，
// 檔案一打開就先移除名稱，程式中途結束也不會留下來。
func (s *Service) encryptedFile(ctx context.Context, phrase string) (f *os.File, size int64, err error) {
	key, err := newArchiveKey(phrase)
	if err != nil {
		return nil, 0, err
	}
	if f, err = os.CreateTemp("", "assetpilot-backup-*"); err != nil {
		return nil, 0, err
	}
	defer func() {
		if err != nil {
			_ = f.Close()
		}
	}()
	if err = os.Remove(f.Name()); err != nil {
		return nil, 0, err
	}
	if err = key.encrypt(f, func(w io.Writer) error {
		_, err := restorable(s.CreateSQL(ctx, w, SQLOptions{LimitSize: true}))
		return err
	}); err != nil {
		return nil, 0, err
	}
	if size, err = f.Seek(0, io.SeekCurrent); err != nil {
		return nil, 0, err
	}
	_, err = f.Seek(0, io.SeekStart)
	return f, size, err
}

type exportAudit struct {
	ByteSize int64  `json:"byteSize"`
	Filename string `json:"filename"`
	Format   string `json:"format"`
}

func (h handlers) export(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	fail := func(err error) (*httpapi.Response, error) {
		var input *InputError
		if errors.As(err, &input) {
			return input.Response(), nil
		}
		h.d.Log.Error("無法建立加密資料庫備份", "event", "database_backup_download_failed", "err", err)
		return noStore(500, map[string]any{"error": "無法建立加密資料庫備份。", "code": "backup_failed"}), nil
	}
	phrase, err := readPassphrase(r)
	if err != nil {
		return fail(err)
	}
	f, size, err := h.encryptedFile(r.Context(), phrase)
	if err != nil {
		return fail(err)
	}
	name := archiveName("assetpilot-postgres-backup", h.d.Now())
	h.d.Audit.SensitiveAction(r, id, "download_backup", "success", exportAudit{size, name, "apb"})
	return &httpapi.Response{
		Status: http.StatusOK,
		Header: http.Header{
			"Cache-Control":       {"no-store"},
			"Content-Type":        {"application/octet-stream"},
			"Content-Disposition": {`attachment; filename="` + name + `"`},
		},
		// 和 Next.js 一樣用分段傳輸，不帶 Content-Length。所以沒送完時一定要中斷連線，
		// 正常結束的話，瀏覽器會把不完整的備份當成下載成功。
		Stream: func(w http.ResponseWriter) error {
			defer func() { _ = f.Close() }()
			if _, err := io.Copy(w, f); err != nil {
				h.d.Log.Warn("備份檔沒有完整送出", "event", "database_backup_download_interrupted", "err", err)
				panic(http.ErrAbortHandler)
			}
			return nil
		},
	}, nil
}

type restoreAudit struct {
	Format        string `json:"format,omitzero"`
	ByteSize      int    `json:"byteSize,omitzero"`
	FailureStage  string `json:"failure_stage,omitzero"`
	FailureReason string `json:"failure_reason,omitzero"`
	BeforeRestore string `json:"before_restore_path,omitzero"`
}

func (h handlers) restoreUpload(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	resp, err := h.restoreFile(r, id)
	if err == nil {
		return resp, nil
	}
	reason := "restore_failed"
	var input *InputError
	if errors.As(err, &input) {
		reason = input.Code
	}
	h.d.Audit.SensitiveAction(r, id, "restore_failed", "failed", restoreAudit{FailureStage: "pre_validation", FailureReason: reason})
	if input != nil {
		return input.Response(), nil
	}
	h.d.Log.Error("無法還原資料庫備份", "event", "database_restore_failed", "err", err)
	return noStore(500, map[string]any{"error": "無法還原資料庫備份。", "code": "restore_failed"}), nil
}

func (h handlers) restoreFile(r *http.Request, id auth.Identity) (resp *httpapi.Response, err error) {
	file, phrase, err := readRestore(r)
	if err != nil {
		return nil, err
	}
	source, encrypted, err := uploaded(file, phrase)
	if err != nil {
		return nil, err
	}
	key, err := newArchiveKey(phrase)
	if err != nil {
		return nil, err
	}
	format := "sql"
	if encrypted {
		format = "apb"
	}
	// 從這裡開始，使用者關掉頁面也要做完，並留下結果的稽核。
	r = r.WithContext(context.WithoutCancel(r.Context()))
	err = h.WithRestoreLock(r.Context(), func(ctx context.Context) (err error) {
		resp, err = h.replaceDatabase(ctx, r, id, source, key, restoreAudit{Format: format, ByteSize: len(file)})
		return err
	})
	return resp, err
}

// replaceDatabase 先存好加密的回復副本再還原。結果不明時，用回復副本復原。
func (h handlers) replaceDatabase(ctx context.Context, r *http.Request, id auth.Identity, source SQLSource, key *archiveKey, done restoreAudit) (*httpapi.Response, error) {
	var snapshot *restoreSnapshot
	var introduced []string
	saving := false
	err := h.RestoreSQL(ctx, source, RestoreOptions{BeforeApply: func(ctx context.Context, tx pgx.Tx, created []string) error {
		saving = true
		snap, existing, err := writeSnapshot(ctx, tx, h.d.Env, key, h.d.Now())
		if err != nil {
			return err
		}
		introduced = without(created, existing)
		snapshot = snap
		return nil
	}})
	audit := func(action, result string, metadata restoreAudit) {
		h.d.Audit.SensitiveAction(r, id, action, result, metadata)
	}
	if err == nil {
		pruneSnapshots(snapshot.path, h.d.Now())
		done.BeforeRestore = snapshot.relative
		audit("restore_backup", "success", done)
		return noStore(200, map[string]any{"ok": true, "message": "PostgreSQL 資料庫還原成功，請重新登入。", "beforeRestorePath": snapshot.relative}), nil
	}
	if snapshot == nil {
		return h.notStarted(err, saving, audit)
	}
	h.d.Log.Error("資料庫還原失敗", "event", "database_restore_rejected", "err", err)
	var failed *TransactionError
	if !errors.As(err, &failed) || !failed.RolledBack {
		if err := h.recover(ctx, snapshot, key, introduced); err != nil {
			h.d.Log.Error("無法自動回復資料庫", "event", "database_restore_rollback_failed", "err", err)
			audit("restore_failed", "failed", restoreAudit{FailureStage: "rollback_postgres_sql", BeforeRestore: snapshot.relative})
			return noStore(500, map[string]any{"error": "RESTORE_FAILED_DB_UNKNOWN", "message": "無法自動回復，請使用還原前的加密副本復原。", "beforeRestorePath": snapshot.relative}), nil
		}
	}
	pruneSnapshots(snapshot.path, h.d.Now())
	audit("restore_failed", "rolled_back", restoreAudit{FailureStage: "restore_postgres_sql", BeforeRestore: snapshot.relative})
	message := "資料庫還原失敗，已回復至還原前的狀態。"
	if _, older := errors.AsType[*store.SchemaError](err); older {
		message = "這份備份的資料庫結構和目前版本不同，已回復至還原前的狀態。請先用建立備份的版本還原，再升級到目前版本。"
	}
	return noStore(422, map[string]any{"error": "RESTORE_FAILED_ROLLED_BACK", "message": message, "beforeRestorePath": snapshot.relative}), nil
}

// notStarted 處理還沒動到資料庫就失敗的情況。備份內容不合格交給外層回應。
func (h handlers) notStarted(err error, saving bool, audit func(action, result string, metadata restoreAudit)) (*httpapi.Response, error) {
	var limit *LimitError
	var invalid *ValidationError
	switch {
	case saving:
	case errors.As(err, &limit) && limit.Limit == "bytes":
		return nil, &InputError{"too_large"}
	case errors.As(err, &limit):
		return nil, &InputError{"too_many_statements"}
	case errors.As(err, &invalid):
		return nil, &InputError{"invalid_sql"}
	}
	reason := "snapshot_failed"
	var input *InputError
	if errors.As(err, &input) {
		reason = input.Code
	} else {
		h.d.Log.Error("無法建立還原前的加密副本", "event", "database_restore_snapshot_failed", "err", err)
	}
	audit("restore_failed", "failed", restoreAudit{FailureStage: "before_restore_backup", FailureReason: reason})
	if input != nil {
		return input.Response(), nil
	}
	return noStore(500, map[string]any{"error": "無法建立還原前的加密副本，請檢查 backups/ 目錄與可用空間。", "code": "snapshot_failed"}), nil
}

func (h handlers) recover(ctx context.Context, snapshot *restoreSnapshot, key *archiveKey, introduced []string) error {
	source, closeFile, err := snapshot.open(key)
	if err != nil {
		return err
	}
	defer closeFile()
	return h.RestoreSQL(ctx, source, RestoreOptions{DropIntroducedTables: introduced})
}

func without(names, remove []string) []string {
	skip := map[string]bool{}
	for _, name := range remove {
		skip[name] = true
	}
	var kept []string
	for _, name := range names {
		if !skip[name] {
			kept = append(kept, name)
		}
	}
	return kept
}
