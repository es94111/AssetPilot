package backup

import (
	"context"
	"errors"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/config"
)

// 還原前的加密回復副本，對應 lib/databaseBackups.ts。

var (
	beforeRestoreName = regexp.MustCompile(`^before-restore-\d{14}(?:\.sql|-[a-f\d-]{36}\.apb)$`)
	unfinishedName    = regexp.MustCompile(`^before-restore-\d{14}-[a-f\d-]{36}\.apb\.tmp$`)
)

const (
	snapshotRetention = 90 * 24 * time.Hour
	snapshotsKept     = 4 // 不含這一次的
)

type restoreSnapshot struct{ path, relative string }

// restorable 產生一定還原得回來的備份，對應 createRestorableDatabaseBackup。
// 太大或有不支援的資料表時回傳 *InputError。
func restorable(tables []string, err error) ([]string, error) {
	var limit *LimitError
	if errors.As(err, &limit) {
		return nil, &InputError{Code: "database_too_large"}
	}
	var foreign *UnsupportedError
	if errors.As(err, &foreign) {
		return nil, &InputError{Code: "unsupported_tables", Detail: foreign.Error()}
	}
	return tables, err
}

// writeSnapshot 對應 writeRestoreSnapshot，邊讀資料庫邊加密寫入。檔案和目錄都確定存到磁碟才回傳。
func writeSnapshot(ctx context.Context, tx pgx.Tx, env config.Env, key *archiveKey, now time.Time) (snap *restoreSnapshot, tables []string, err error) {
	envPath, err := filepath.Abs(orDefault(env.Get("ENV_PATH"), ".env"))
	if err != nil {
		return nil, nil, err
	}
	root := filepath.Dir(envPath)
	relative := filepath.Join("backups", archiveName("before-restore", now))
	path := filepath.Join(root, relative)
	sync, err := makeDirs(filepath.Dir(path))
	if err != nil {
		return nil, nil, err
	}
	removeUnfinished(filepath.Dir(path))
	temporary := path + ".tmp"
	f, err := os.OpenFile(temporary, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if err != nil {
		return nil, nil, err
	}
	defer func() {
		if err != nil {
			_ = os.Remove(temporary)
		}
	}()
	err = key.encrypt(f, func(w io.Writer) (err error) {
		tables, err = restorable(dump(ctx, tx, w, now, SQLOptions{LimitSize: true}))
		return err
	})
	if err = errors.Join(err, f.Sync(), f.Close()); err != nil {
		return nil, nil, err
	}
	if err = os.Rename(temporary, path); err != nil {
		return nil, nil, err
	}
	// 新檔名和新建的目錄也要存到磁碟，才能開始還原。
	for _, dir := range sync {
		if err = syncDir(dir); err != nil {
			return nil, nil, err
		}
	}
	return &restoreSnapshot{path, relative}, tables, nil
}

// removeUnfinished 清掉寫到一半就被強制結束的副本。呼叫時持有還原鎖，不會有別人正在寫。
func removeUnfinished(dir string) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return
	}
	for _, e := range entries {
		if e.Type().IsRegular() && unfinishedName.MatchString(e.Name()) {
			_ = os.Remove(filepath.Join(dir, e.Name()))
		}
	}
}

func orDefault(value, fallback string) string {
	if value == "" {
		return fallback
	}
	return value
}

// makeDirs 建立目錄，回傳之後要同步的目錄：dir 本身，以及每個新目錄的上一層。
func makeDirs(dir string) (changed []string, err error) {
	changed = []string{dir}
	for current := dir; ; {
		if _, err := os.Stat(current); err == nil {
			break
		} else if !errors.Is(err, fs.ErrNotExist) {
			return nil, err
		}
		current = filepath.Dir(current)
		changed = append(changed, current)
	}
	return changed, os.MkdirAll(dir, 0o700)
}

func syncDir(dir string) error {
	f, err := os.Open(dir)
	if err != nil {
		return err
	}
	return errors.Join(f.Sync(), f.Close())
}

// open 重新解密回復副本，自動回復時使用。
func (s *restoreSnapshot) open(key *archiveKey) (source SQLSource, closeFile func(), err error) {
	f, err := os.Open(s.path)
	if err != nil {
		return nil, nil, err
	}
	closeFile = func() { _ = f.Close() }
	info, err := f.Stat()
	if err == nil {
		source, err = key.open(f, info.Size())
	}
	if err != nil {
		closeFile()
		return nil, nil, err
	}
	return source, closeFile, nil
}

// pruneSnapshots 對應 pruneRestoreSnapshots：保留這一份，加上 90 天內最新的 4 份。
// 清理失敗不影響已經完成的還原。
func pruneSnapshots(current string, now time.Time) {
	dir := filepath.Dir(current)
	entries, err := os.ReadDir(dir)
	if err != nil {
		return
	}
	var previous []fs.FileInfo
	for _, e := range entries {
		if !beforeRestoreName.MatchString(e.Name()) || e.Name() == filepath.Base(current) {
			continue
		}
		if info, err := e.Info(); err == nil && info.Mode().IsRegular() {
			previous = append(previous, info)
		}
	}
	slices.SortStableFunc(previous, func(a, b fs.FileInfo) int { return b.ModTime().Compare(a.ModTime()) })
	for i, info := range previous {
		if i >= snapshotsKept || info.ModTime().Before(now.Add(-snapshotRetention)) {
			_ = os.Remove(filepath.Join(dir, info.Name()))
		}
	}
}
