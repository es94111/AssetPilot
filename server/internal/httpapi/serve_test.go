package httpapi

import (
	"bytes"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"

	"github.com/es94111/AssetPilot/server/internal/store"
)

func TestServe(t *testing.T) {
	type body struct {
		Name  string   `json:"name"`
		Items []string `json:"items"`
		Note  *string  `json:"note"`
	}
	for _, c := range []struct {
		name   string
		h      Handler
		status int
		body   string
	}{
		{"JSON", func(*http.Request) (*Response, error) { return JSON(201, body{Name: "<午餐> & 晚餐"}) }, 201, `{"name":"<午餐> & 晚餐","items":[],"note":null}`},
		{"空回應", func(*http.Request) (*Response, error) { return Empty(204), nil }, 204, ""},
		{"拒絕", func(*http.Request) (*Response, error) { return nil, Reject(400, "日期格式無效") }, 400, `{"error":"日期格式無效"}`},
		{"包過的拒絕", func(*http.Request) (*Response, error) {
			return nil, fmt.Errorf("外層: %w", RejectBody(409, map[string]any{"error": "重複", "code": "Conflict"}))
		}, 409, `{"code":"Conflict","error":"重複"}`},
		{"資料庫離線", func(*http.Request) (*Response, error) { return nil, fmt.Errorf("查詢: %w", store.ErrUnavailable) }, 503, `{"error":"資料庫目前無法連線，請稍後再試","code":"DATABASE_UNAVAILABLE"}`},
		{"空字元", func(*http.Request) (*Response, error) {
			return nil, fmt.Errorf("寫入: %w", &pgconn.PgError{Code: "22021", Message: "invalid byte sequence"})
		}, 400, `{"error":"內容含有無法儲存的字元"}`},
		{"未預期的錯誤", func(*http.Request) (*Response, error) { return nil, errors.New("password=secret") }, 500, `{"error":"伺服器發生錯誤，請稍後再試"}`},
		{"panic", func(*http.Request) (*Response, error) { panic("password=secret") }, 500, `{"error":"伺服器發生錯誤，請稍後再試"}`},
		{"沒有回應", func(*http.Request) (*Response, error) { return nil, nil }, 500, `{"error":"伺服器發生錯誤，請稍後再試"}`},
	} {
		t.Run(c.name, func(t *testing.T) {
			var log bytes.Buffer
			w := httptest.NewRecorder()
			Serve(slog.New(slog.NewTextHandler(&log, nil)), c.h)(w, httptest.NewRequest("POST", "/api/x", nil))
			if w.Code != c.status || w.Body.String() != c.body {
				t.Fatalf("得到 %d %s", w.Code, w.Body)
			}
			if strings.Contains(w.Body.String(), "secret") {
				t.Error("內部訊息不應傳給使用者")
			}
			if (c.status == 500) != strings.Contains(log.String(), "level=ERROR") {
				t.Errorf("只有非預期的錯誤要記錄，紀錄：%s", &log)
			}
			if want := "application/json"; c.body != "" && w.Header().Get("Content-Type") != want {
				t.Errorf("Content-Type = %q", w.Header().Get("Content-Type"))
			}
		})
	}
}

func TestStreamAndCookies(t *testing.T) {
	resp := Bytes(200, "text/csv; charset=utf-8", nil)
	resp.Header.Set("Content-Disposition", `attachment; filename="a.csv"`)
	resp.Cookies = []*http.Cookie{{Name: "authToken", Value: "v", HttpOnly: true, Path: "/"}}
	resp.Stream = func(w http.ResponseWriter) error { _, err := w.Write([]byte("a,b\r\n")); return err }
	w := httptest.NewRecorder()
	Serve(slog.New(slog.DiscardHandler), func(*http.Request) (*Response, error) { return resp, nil })(w, httptest.NewRequest("GET", "/x", nil))
	if w.Body.String() != "a,b\r\n" || w.Header().Get("Content-Disposition") == "" || w.Header().Get("Set-Cookie") != "authToken=v; Path=/; HttpOnly" {
		t.Fatalf("%q %v", w.Body, w.Header())
	}
}

func TestAbortHandlerIsNotSwallowed(t *testing.T) {
	defer func() {
		if recover() == nil {
			t.Error("http.ErrAbortHandler 應交還給標準庫處理")
		}
	}()
	_, _ = Call(func(*http.Request) (*Response, error) { panic(http.ErrAbortHandler) }, httptest.NewRequest("GET", "/", nil))
}
