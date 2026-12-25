// Package testapi 讓各群組的 API 測試直接指定登入者送出請求。
//
// 只略過登入憑證。帳本範圍、唯讀檢查、帳本稽核和路由都是正式的元件。正式程式不可匯入這個套件。
package testapi

import (
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
)

const userHeader = "X-Test-User"

// Start 是第一次呼叫 Now 之前的時間，之後每次呼叫往後一毫秒。
var Start = time.Date(2026, 12, 23, 4, 0, 0, 0, time.UTC)

type login struct{}

func (login) Authenticate(r *http.Request) (auth.Identity, error) {
	id := r.Header.Get(userHeader)
	if id == "" {
		return auth.Identity{}, httpapi.Reject(http.StatusUnauthorized, "未登入")
	}
	return auth.Identity{OwnerID: id, ActorID: id, Email: id + "@example.test", Timezone: "Asia/Taipei"}, nil
}

func (login) CheckAdmin(*http.Request, auth.Identity, bool) error {
	return httpapi.Reject(http.StatusForbidden, "測試沒有管理員")
}

// API 是只登記了指定群組的伺服器。
type API struct {
	http.Handler
	t testing.TB
}

// New 建立伺服器，register 傳各套件的 Register。
func New(t testing.TB, s *store.Store, register ...func(*httpapi.Router, *core.Deps)) *API {
	t.Helper()
	return NewAt(t, s, Start, register...)
}

// NewAt 和 New 相同，另外指定現在的時間，用來測試月初、月底與跨日。
func NewAt(t testing.TB, s *store.Store, start time.Time, register ...func(*httpapi.Router, *core.Deps)) *API {
	t.Helper()
	log := slog.New(slog.NewTextHandler(t.Output(), &slog.HandlerOptions{Level: slog.LevelWarn}))
	var ticks atomic.Int64
	now := func() time.Time { return start.Add(time.Duration(ticks.Add(1)) * time.Millisecond) }
	env := config.FromMap(map[string]string{"NODE_ENV": "test"})
	ledgers := ledger.New(ledger.Options{Store: s, Env: env, Now: now, Log: log})
	background := tasks.New(log)
	t.Cleanup(background.Wait) // 測試結束後才寫紀錄會 panic
	d := &core.Deps{
		Env: env, Store: s, Log: log, Now: now, Tasks: background, Ledger: ledgers, ClientIP: httpapi.ClientIPFunc(env),
		Access: &access.Guard{Auth: login{}, Ledgers: ledgers},
	}
	rt := httpapi.NewRouter("all", http.NotFoundHandler())
	rt.Log = log
	for _, add := range register {
		add(rt, d)
	}
	return &API{rt, t}
}

// Request 建立一個請求。user 是空字串代表沒有登入，headers 是成對的名稱與內容。
func (a *API) Request(user, method, target, body string, headers ...string) *http.Request {
	var content io.Reader
	if body != "" {
		content = strings.NewReader(body)
	}
	r := httptest.NewRequestWithContext(a.t.Context(), method, target, content)
	if user != "" {
		r.Header.Set(userHeader, user)
	}
	for i := 0; i+1 < len(headers); i += 2 {
		r.Header.Set(headers[i], headers[i+1])
	}
	return r
}

// Do 送出請求。
func (a *API) Do(user, method, target, body string, headers ...string) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	a.ServeHTTP(w, a.Request(user, method, target, body, headers...))
	return w
}

// Want 送出請求，並核對狀態碼與整份 JSON。欄位順序不影響結果。
func (a *API) Want(user, method, target, body string, status int, want string) {
	a.t.Helper()
	w := a.Do(user, method, target, body)
	if got := w.Body.String(); w.Code != status || canonical(a.t, got) != canonical(a.t, want) {
		a.t.Errorf("%s %s %s\n得到 %d %s\n應為 %d %s", method, target, body, w.Code, got, status, want)
	}
}

func canonical(t testing.TB, text string) string {
	t.Helper()
	var v any
	if err := json.Unmarshal([]byte(text), &v); err != nil {
		t.Fatalf("不是 JSON：%q", text)
	}
	b, err := json.Marshal(v)
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

// Read 把回應讀成 T，狀態碼不是 status 就中止測試。
func Read[T any](t testing.TB, w *httptest.ResponseRecorder, status int) T {
	t.Helper()
	var v T
	if err := json.Unmarshal(w.Body.Bytes(), &v); err != nil || w.Code != status {
		t.Fatalf("得到 %d %s，應為 %d（%v）", w.Code, w.Body, status, err)
	}
	return v
}
