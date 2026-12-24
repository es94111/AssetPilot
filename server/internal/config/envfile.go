package config

import (
	"errors"
	"fmt"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/textx"
)

type pair struct{ key, value string }

// parseEnvFile 對應 lib/envSecrets.ts 的同名函式。不處理引號，重複的名稱以最後一個為準。
func parseEnvFile(content string) map[string]string {
	values := map[string]string{}
	for line := range strings.SplitSeq(content, "\n") {
		line = textx.Trim(line)
		if key, value, ok := strings.Cut(line, "="); ok && key != "" && !strings.HasPrefix(line, "#") {
			values[key] = value
		}
	}
	return values
}

// updateEnvFile 換掉第一個同名的設定，沒有就加在最後，其餘內容與註解照原樣保留。
func updateEnvFile(content string, updates []pair) string {
	lines := slices.DeleteFunc(strings.Split(content, "\n"), func(line string) bool { return textx.Trim(line) == "" })
	for _, u := range updates {
		line := u.key + "=" + u.value
		if i := slices.IndexFunc(lines, func(l string) bool { return strings.HasPrefix(l, u.key+"=") }); i >= 0 {
			lines[i] = line
		} else {
			lines = append(lines, line)
		}
	}
	return strings.Join(lines, "\n") + "\n"
}

// envLock 是 Node 與 Go 共用的 <ENV_PATH>.lock 資料夾鎖。兩邊的規則必須相同。
type envLock struct {
	stale time.Duration // 超過這個時間沒有放開，視為持有者已中斷
	wait  time.Duration // 最多等多久
}

var defaultLock = envLock{stale: 60 * time.Second, wait: 30 * time.Second}

// do 對應 withEnvPathLock。
func (l envLock) do(envPath string, action func() error) error {
	if err := os.MkdirAll(filepath.Dir(envPath), 0o755); err != nil {
		return err
	}
	lockPath := envPath + ".lock"
	deadline := time.Now().Add(l.wait)
	for {
		err := os.Mkdir(lockPath, 0o700)
		if err == nil {
			break
		}
		if !errors.Is(err, fs.ErrExist) {
			return err
		}
		removed, err := l.removeStale(lockPath)
		if err != nil {
			return err
		}
		if removed {
			continue
		}
		if !time.Now().Before(deadline) {
			return fmt.Errorf("等候設定檔的寫入鎖逾時: %s", lockPath)
		}
		time.Sleep(20 * time.Millisecond)
	}
	defer func() { _ = os.RemoveAll(lockPath) }()
	owner := fmt.Sprintf("%d\n%d\n", os.Getpid(), time.Now().UnixMilli())
	if err := os.WriteFile(filepath.Join(lockPath, "owner"), []byte(owner), 0o600); err != nil {
		return err
	}
	return action()
}

func (l envLock) removeStale(lockPath string) (bool, error) {
	info, err := os.Stat(lockPath)
	if errors.Is(err, fs.ErrNotExist) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if time.Since(info.ModTime()) <= l.stale {
		return false, nil
	}
	// 先改名再刪，同時發現過期鎖的程式只有一個會成功。
	stalePath := fmt.Sprintf("%s.stale-%d-%s", lockPath, os.Getpid(), ids.UUID())
	if err := os.Rename(lockPath, stalePath); errors.Is(err, fs.ErrNotExist) {
		return false, nil
	} else if err != nil {
		return false, err
	}
	return true, os.RemoveAll(stalePath)
}

// writeTemp 先寫好完整內容的暫存檔，權限 0600。呼叫端負責改名或連結，再刪除暫存檔。
func writeTemp(target, content string) (string, error) {
	name := fmt.Sprintf("%s.%d.%s.tmp", target, os.Getpid(), ids.UUID())
	f, err := os.OpenFile(name, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if err != nil {
		return "", err
	}
	_, err = f.WriteString(content)
	if err = errors.Join(err, f.Sync(), f.Close()); err != nil {
		_ = os.Remove(name)
		return "", err
	}
	return name, nil
}

// replaceFile 對應 writeAtomicEnvFile。其他程式只會看到完整的舊檔或新檔。
func replaceFile(path, content string) error {
	temporary, err := writeTemp(path, content)
	if err != nil {
		return err
	}
	if err := os.Rename(temporary, path); err != nil {
		_ = os.Remove(temporary)
		return err
	}
	// 目錄同步失敗不影響內容，有些檔案系統不支援。
	if dir, err := os.Open(filepath.Dir(path)); err == nil {
		_ = dir.Sync()
		_ = dir.Close()
	}
	return nil
}

// readEnvFile 對應 readEnvContent。檔案不存在時是空白，其他原因讀不到時回傳錯誤。
// Node 一律當成空白，寫入新設定時會把讀不到的檔案整份換掉，原本的金鑰就不見了。
func readEnvFile(path string) (string, error) {
	b, err := os.ReadFile(path)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return "", fmt.Errorf("讀不到設定檔: %w", err)
	}
	return strings.ToValidUTF8(string(b), "\ufffd"), nil
}

// WriteEnvVars 對應 writeEnvVars：寫入 ENV_PATH，並讓 env 之後讀到新值。
// 只接受 Load 取得的 env，測試用的 FromMap 沒有對應的檔案。
func WriteEnvVars(env Env, updates map[string]string) error {
	if env.file == nil {
		return errors.New("這份設定沒有對應的 ENV_PATH 檔案，無法寫入")
	}
	pairs := make([]pair, 0, len(updates))
	for _, key := range slices.Sorted(maps.Keys(updates)) {
		if strings.ContainsAny(updates[key], "\r\n") { // 檔案一行一個設定，換行等於多寫一個
			return errors.New(key + " 不能包含換行")
		}
		pairs = append(pairs, pair{key, updates[key]})
	}
	path := env.file.path
	return defaultLock.do(path, func() error {
		content, err := readEnvFile(path)
		if err != nil {
			return err
		}
		if err := replaceFile(path, updateEnvFile(content, pairs)); err != nil {
			return err
		}
		env.file.mu.Lock()
		defer env.file.mu.Unlock()
		maps.Copy(env.file.values, updates)
		return nil
	})
}
