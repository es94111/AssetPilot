package web

import (
	"bytes"
	"embed"
	"errors"
	"html/template"
	"io/fs"
	"net/http"

	"github.com/es94111/AssetPilot/server/internal/httpapi"
)

// pages 是 Go 產生的頁面。class 由 tools/build-web.mjs 交給 Tailwind 產生樣式。
//
//go:embed pages/*.html
var pages embed.FS

var templates = template.Must(template.ParseFS(pages, "pages/*.html"))

// shell 是網站共用的外框：字型、樣式、深淺色與圖示設定，檔名每次建置都不同，所以由建置腳本產生。
type shell struct{ before, after []byte }

func readShell(root fs.FS) (shell, error) {
	b, err := fs.ReadFile(root, "shell.html")
	if err != nil {
		return shell{}, err
	}
	before, after, ok := bytes.Cut(b, []byte("<!--content-->"))
	if !ok {
		return shell{}, errors.New("shell.html 沒有放內容的位置")
	}
	return shell{before, after}, nil
}

func (s *Site) render(status int, name string, data any) (*httpapi.Response, error) {
	var b bytes.Buffer
	b.Write(s.files.shell.before)
	if err := templates.ExecuteTemplate(&b, name, data); err != nil {
		return nil, err
	}
	b.Write(s.files.shell.after)
	return httpapi.Bytes(status, "text/html; charset=utf-8", b.Bytes()), nil
}

// refuse 送出無法照常顯示頁面時的回應：轉到登入頁，或是錯誤頁。
func (s *Site) refuse(w http.ResponseWriter, r *http.Request, err error) {
	resp := httpapi.Settle(s.log, r, nil, err)
	if resp.Status >= http.StatusInternalServerError {
		if page, err := s.render(resp.Status, "error.html", nil); err == nil {
			resp = page
		}
	}
	s.reply(w, r, resp)
}

func (s *Site) reply(w http.ResponseWriter, r *http.Request, resp *httpapi.Response) {
	resp.Header.Set("Cache-Control", private)
	httpapi.Serve(s.log, func(*http.Request) (*httpapi.Response, error) { return resp, nil })(w, r)
}
