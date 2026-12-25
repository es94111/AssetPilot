// Package web 送出網頁：npm run build:web 匯出的靜態檔，以及需要 Go 產生的授權頁與錯誤頁。
// 沒有 Node 時由它處理所有不屬於 API 的網址。
package web

import (
	"bytes"
	"compress/gzip"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"net/url"
	"os"
	"path"
	"strings"
	"sync"
	"time"
)

// Files 是匯出資料夾的索引。啟動時就讀過每個檔案，之後只送出索引裡有的，不會照網址去找檔案。
type Files struct {
	root    fs.FS
	byURL   map[string]*file
	missing *file // 404 頁
	shell   shell
}

type file struct {
	name     string
	page     string // 屬於哪一頁，例如 /finance/goals；不是頁面時是空字串
	kind     string // Content-Type
	etag     string
	size     int
	modified time.Time
	zipped   func() ([]byte, error) // 第一次用到才壓縮
}

// Open 讀取匯出資料夾。找不到或內容不完整就回傳錯誤，伺服器不該在沒有網頁的情況下啟動。
func Open(dir string) (*Files, error) {
	files, err := index(os.DirFS(dir))
	if err != nil {
		return nil, fmt.Errorf("讀不到網頁資料夾 %q，請先執行 npm run build:web，或用 WEB_DIR 指定位置: %w", dir, err)
	}
	return files, nil
}

func index(root fs.FS) (*Files, error) {
	fsys := &Files{root: root, byURL: map[string]*file{}}
	err := fs.WalkDir(root, ".", func(name string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() {
			return err
		}
		if !entry.Type().IsRegular() {
			return fmt.Errorf("%s 不是一般檔案", name)
		}
		f, err := fsys.read(name, entry)
		if err != nil {
			return err
		}
		switch at := address(f); {
		case name == "404.html":
			fsys.missing = f
		case at != "":
			fsys.byURL[at] = f
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	if fsys.missing == nil || fsys.byURL["/"] == nil || fsys.byURL["/login"] == nil {
		return nil, errors.New("缺少 index.html、login.html 或 404.html")
	}
	fsys.shell, err = readShell(root)
	return fsys, err
}

func (fsys *Files) read(name string, entry fs.DirEntry) (*file, error) {
	info, err := entry.Info()
	if err != nil {
		return nil, err
	}
	body, err := fs.ReadFile(fsys.root, name)
	if err != nil {
		return nil, err
	}
	sum := sha256.Sum256(body)
	f := &file{
		name: name, page: pageOf(name), size: len(body), modified: info.ModTime(),
		// 弱驗證：壓縮前後共用同一個值。
		etag: `W/"` + base64.RawURLEncoding.EncodeToString(sum[:12]) + `"`,
	}
	f.kind = kindOf(f)
	f.zipped = sync.OnceValues(func() ([]byte, error) { return zip(fsys.root, name) })
	return f, nil
}

// pageOf 回答檔案屬於哪一頁。Next.js 每一頁匯出三種檔案：a.html、站內切換頁面用的 a.txt，
// 以及預先載入用的 a/__next.*.txt，登入檢查要一視同仁。
func pageOf(name string) string {
	dir, base := path.Split(name)
	switch {
	case strings.HasPrefix(name, "fonts/"), strings.HasPrefix(name, "_next/"), name == "shell.html":
		return ""
	case strings.HasPrefix(base, "__next.") && strings.HasSuffix(base, ".txt"):
		return "/" + strings.TrimSuffix(dir, "/")
	case name == "index.html" || name == "index.txt":
		return "/"
	case strings.HasSuffix(base, ".html"), strings.HasSuffix(base, ".txt"):
		return "/" + strings.TrimSuffix(strings.TrimSuffix(name, ".html"), ".txt")
	}
	return ""
}

// asSent 是瀏覽器不會編碼、標準庫卻會編碼的字元。Next.js 的分組資料夾就叫 (shell)，
// 預先載入用的檔名裡還有 !，沒有換回來就會找不到檔案。
var asSent = strings.NewReplacer("%21", "!", "%27", "'", "%28", "(", "%29", ")", "%2A", "*")

// address 是檔案對外的網址，還沒解碼的寫法。不對外的檔案回傳空字串。
//
// 頁面只有 /login 這種網址，/login.html 和現在一樣是 404。
func address(f *file) string {
	switch {
	case f.name == "shell.html" || f.page == "/404" || f.page == "/_not-found":
		return ""
	case f.page != "" && strings.HasSuffix(f.name, ".html"):
		return (&url.URL{Path: f.page}).EscapedPath()
	}
	return asSent.Replace((&url.URL{Path: "/" + f.name}).EscapedPath())
}

// 與 Next.js 送出的寫法相同，包含大小寫。
var kinds = map[string]string{
	".html":        "text/html; charset=utf-8",
	".txt":         "text/plain; charset=UTF-8",
	".js":          "application/javascript; charset=UTF-8",
	".css":         "text/css; charset=UTF-8",
	".json":        "application/json; charset=UTF-8",
	".webmanifest": "application/manifest+json",
	".svg":         "image/svg+xml",
	".png":         "image/png",
	".ico":         "image/x-icon",
	".woff2":       "font/woff2",
}

func kindOf(f *file) string {
	if f.page != "" && strings.HasSuffix(f.name, ".txt") {
		return "text/x-component" // React 的頁面資料
	}
	if f.name == ".well-known/apple-app-site-association" {
		return "application/json" // Apple 規定的檔名，沒有副檔名
	}
	if kind := kinds[path.Ext(f.name)]; kind != "" {
		return kind
	}
	return "application/octet-stream"
}

// compressible 的圖片與字型本身已經壓縮過，只有文字類值得再壓縮。
func (f *file) compressible() bool {
	kind, _, _ := strings.Cut(f.kind, ";")
	return strings.HasPrefix(kind, "text/") || strings.HasPrefix(kind, "application/j") ||
		strings.HasSuffix(kind, "+json") || strings.HasSuffix(kind, "+xml")
}

func zip(root fs.FS, name string) ([]byte, error) {
	in, err := root.Open(name)
	if err != nil {
		return nil, err
	}
	defer func() { _ = in.Close() }()
	var out bytes.Buffer
	zw := gzip.NewWriter(&out)
	if _, err := io.Copy(zw, in); err != nil {
		return nil, err
	}
	if err := zw.Close(); err != nil {
		return nil, err
	}
	return bytes.Clone(out.Bytes()), nil
}
