// Package sealed 用備份公鑰替密鑰上鎖。伺服器只有公鑰，鎖上之後自己也打不開，
// 要用管理員離線保存的私鑰才能還原。
//
// 內容是標準的 age 格式（https://age-encryption.org/v1），還原時用官方的 age 工具，不需要 AssetPilot。
package sealed

import (
	"archive/tar"
	"context"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"unicode/utf8"

	"filippo.io/age"

	"github.com/es94111/AssetPilot/server/internal/config"
)

// RecipientVar 是備份公鑰的環境變數。公鑰不是機密。
const RecipientVar = "ASSETPILOT_BACKUP_RECIPIENT"

// ErrRecipient 不帶原本的內容，填錯的人可能把私鑰貼了進來。
var ErrRecipient = errors.New(RecipientVar + " 不是有效的備份公鑰，應該以 age1pq1 開頭")

// Recipient 讀取備份公鑰，沒有設定時回傳 nil。
//
// 備份會保留很久，所以只接受能抵抗量子電腦的公鑰，不接受舊的 age1 公鑰。
func Recipient(env config.Env) (*age.HybridRecipient, error) {
	raw := strings.TrimSpace(env.Get(RecipientVar))
	if raw == "" {
		return nil, nil
	}
	r, err := age.ParseHybridRecipient(raw)
	if err != nil {
		return nil, ErrRecipient
	}
	return r, nil
}

// ErrEmpty 代表資料夾裡沒有檔案。多半是前一步沒有做完，不能當成已經上鎖。
var ErrEmpty = errors.New("資料夾裡沒有檔案可以上鎖")

// WriteDir 把整個資料夾包成 tar，上鎖後寫到 w。ctx 取消時停下來，寫到一半的內容打不開。
//
// 不用 tar.Writer.AddFS：它不接受不是 UTF-8 的檔名，一個舊的憑證檔就會讓每次備份都失敗。
func WriteDir(ctx context.Context, w io.Writer, to age.Recipient, dir string) error {
	dir, err := filepath.EvalSymlinks(dir) // WalkDir 不會走進本身是捷徑的資料夾
	if err != nil {
		return err
	}
	locked, err := age.Encrypt(writer{ctx, w}, to)
	if err != nil {
		return err
	}
	archive, files := tar.NewWriter(locked), 0
	err = filepath.WalkDir(dir, func(file string, entry fs.DirEntry, err error) error {
		if err != nil || file == dir {
			return err
		}
		if err := ctx.Err(); err != nil {
			return err
		}
		name, err := filepath.Rel(dir, file)
		if err != nil {
			return err
		}
		if entry.Type().IsRegular() {
			files++
		}
		if entry.Type()&fs.ModeSymlink != 0 && !inside(dir, file) {
			// 只存捷徑的話，還原後會少了它指到的內容，備份卻顯示成功。
			return fmt.Errorf("捷徑指到資料夾外面，或指到的檔案不存在：%q", name)
		}
		return add(archive, file, filepath.ToSlash(name), entry)
	})
	if err == nil && files == 0 {
		err = ErrEmpty
	}
	if err == nil {
		err = archive.Close() // 最後一個檔案讀到一半變小時，在這裡才會發現
	}
	if err != nil {
		return err // 不關閉 locked，檔案就缺少結尾，不會被當成完整的內容打開
	}
	return locked.Close()
}

// inside 回答捷徑最後指到的檔案是否存在，而且在 dir 裡面。dir 已經解開捷徑。
func inside(dir, link string) bool {
	target, err := filepath.EvalSymlinks(link)
	if err != nil {
		return false
	}
	relative, err := filepath.Rel(dir, target)
	return err == nil && filepath.IsLocal(relative)
}

func add(archive *tar.Writer, file, name string, entry fs.DirEntry) error {
	info, err := entry.Info()
	if err != nil {
		return err
	}
	link := ""
	switch {
	case info.Mode()&fs.ModeSymlink != 0: // 原樣保存指到的位置，不跟著走
		if link, err = os.Readlink(file); err != nil {
			return err
		}
	case !info.IsDir() && !info.Mode().IsRegular():
		return fmt.Errorf("不能備份特殊檔案：%q", name)
	}
	h, err := tar.FileInfoHeader(info, link)
	if err != nil {
		return err
	}
	h.Name = name
	if info.IsDir() {
		h.Name += "/"
	}
	if !utf8.ValidString(name) || !utf8.ValidString(link) {
		h.Format = tar.FormatGNU // 原樣保留檔名的位元組，其他格式只能存 UTF-8
	}
	if err := archive.WriteHeader(h); err != nil || !info.Mode().IsRegular() {
		return err
	}
	in, err := os.Open(file)
	if err != nil {
		return err
	}
	_, err = io.Copy(archive, in)
	return errors.Join(err, in.Close())
}

// writer 在取消後停止寫入，大檔案才不會拖過關機的期限。
type writer struct {
	ctx context.Context
	w   io.Writer
}

func (w writer) Write(b []byte) (int, error) {
	if err := w.ctx.Err(); err != nil {
		return 0, err
	}
	return w.w.Write(b)
}
