package backup

import (
	"context"
	"errors"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"regexp"
	"slices"

	"filippo.io/age"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/sealed"
)

// 設定了備份公鑰時，把快照裡的設定、金鑰與憑證上鎖。
//
//	secrets.tar.age   要用備份私鑰打開，解開後放回同一個資料夾，就和沒上鎖的備份相同
//	deployment.json   只說明要用哪一把私鑰、裡面有哪些設定，沒有內容

const (
	sealedFile = "secrets.tar.age"
	// secretsDir 是上鎖前的暫存位置，上鎖後立刻刪除，不會進到快照。
	secretsDir         = ".secrets"
	errBackupRecipient = resticError("invalid_backup_recipient")
)

type sealedSettings struct {
	File      string   `json:"file"`
	Recipient string   `json:"recipient"`
	Names     []string `json:"names"`
}

var beforeMigrationName = regexp.MustCompile(`^before-migration-\d+\.sql$`)

// sealDeployment 把 secretsDir 上鎖，再寫一份沒有內容的 deployment.json。
//
// 資料目錄的檔案預設全部上鎖。先列出哪些是機密的話，漏掉的就會變成明文，例如憑證的私鑰、
// .env.bak 或搬遷金鑰。只有照片和資料庫副本留在外面：它們可能很大，而快照本來就有同樣的內容。
func sealDeployment(ctx context.Context, dir string, d deployment, to *age.HybridRecipient, env config.Env) error {
	secrets := filepath.Join(dir, secretsDir)
	tls, err := tlsReferences(env)
	if err != nil {
		return err
	}
	keep := func(file string) bool { // file 是在網站上的位置
		if within(d.SSLRoot, file) || slices.Contains(tls, file) { // 憑證可能放在照片資料夾裡
			return false
		}
		name := filepath.Base(file)
		if filepath.Base(filepath.Dir(file)) == "backups" && (beforeRestoreName.MatchString(name) || beforeMigrationName.MatchString(name)) {
			return true
		}
		photos := env.Get("TRANSACTION_PHOTO_LOCAL_DIR")
		if photos == "" {
			return false
		}
		photos, err := filepath.Abs(photos)
		// 照片資料夾要在資料目錄裡面。相同或在外層時，所有檔案都會被當成照片。
		return err == nil && photos != d.DataRoot && within(d.DataRoot, photos) && within(photos, file)
	}
	from, plain := filepath.Join(secrets, "data"), filepath.Join(dir, "data")
	if err := os.Mkdir(plain, 0o700); err != nil {
		return err
	}
	if err := filepath.WalkDir(from, func(file string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() {
			return err
		}
		relative, err := filepath.Rel(from, file)
		if err != nil || !keep(filepath.Join(d.DataRoot, relative)) {
			return err
		}
		target := filepath.Join(plain, relative)
		return errors.Join(os.MkdirAll(filepath.Dir(target), 0o700), os.Rename(file, target))
	}); err != nil {
		return err
	}

	out, err := os.OpenFile(filepath.Join(dir, sealedFile), os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if err != nil {
		return err
	}
	// 刪不掉明文時也要失敗，不能讓它跟著上傳。
	if err := errors.Join(sealed.WriteDir(ctx, out, to, secrets), out.Close(), os.RemoveAll(secrets)); err != nil {
		return err
	}
	names := slices.Concat(slices.Collect(maps.Keys(d.FileEnvironment)), slices.Collect(maps.Keys(d.RuntimeEnvironment)))
	slices.Sort(names)
	d.Sealed = &sealedSettings{File: sealedFile, Recipient: to.String(), Names: slices.Compact(names)}
	d.FileEnvironment, d.RuntimeEnvironment = map[string]string{}, map[string]string{}
	return writeDeployment(dir, d)
}
