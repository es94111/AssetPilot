package recurring_test

import (
	"bytes"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/recurring"
	"github.com/es94111/AssetPilot/server/internal/smartassist"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const pacific = "America/Los_Angeles"

// station 是一個 Go 程序，時鐘可以調整。登入者用標頭指定，時區讀資料庫，其餘都是正式的元件。
type station struct {
	http.Handler
	t    *testing.T
	s    *store.Store
	d    *core.Deps
	mu   sync.Mutex
	at   time.Time
	logs bytes.Buffer
}

func (st *station) now() time.Time {
	st.mu.Lock()
	defer st.mu.Unlock()
	return st.at
}

func (st *station) set(at string) {
	st.t.Helper()
	v, err := time.Parse(time.RFC3339Nano, at)
	if err != nil {
		st.t.Fatal(err)
	}
	st.mu.Lock()
	defer st.mu.Unlock()
	st.at = v
}

func (st *station) Write(p []byte) (int, error) {
	st.mu.Lock()
	defer st.mu.Unlock()
	return st.logs.Write(p)
}

func (st *station) log() string {
	st.mu.Lock()
	defer st.mu.Unlock()
	return st.logs.String()
}

type login struct{ s *store.Store }

func (l login) Authenticate(r *http.Request) (auth.Identity, error) {
	id := r.Header.Get("X-Test-User")
	if id == "" {
		return auth.Identity{}, httpapi.Reject(http.StatusUnauthorized, "請先登入")
	}
	var timezone string
	err := l.s.Pool.QueryRow(r.Context(), "SELECT timezone FROM users WHERE id = $1", id).Scan(&timezone)
	return auth.Identity{OwnerID: id, ActorID: id, Timezone: timezone, Email: id + "@example.test"}, err
}

func (login) CheckAdmin(*http.Request, auth.Identity, bool) error { return nil }

// start 啟動一個程序。jobs 是 ASSETPILOT_GO_JOBS。
func start(t *testing.T, s *store.Store, jobs string) *station {
	t.Helper()
	st := &station{t: t, s: s, at: time.Date(2026, 12, 23, 4, 0, 0, 0, time.UTC)}
	log := slog.New(slog.NewTextHandler(st, &slog.HandlerOptions{Level: slog.LevelWarn}))
	group := tasks.New(log)
	t.Cleanup(group.Wait)
	guard := &access.Guard{Auth: login{s}}
	st.d = &core.Deps{Env: config.FromMap(map[string]string{"ASSETPILOT_GO_JOBS": jobs}), Store: s, Log: log, Now: st.now, Tasks: group, Access: guard}
	st.d.Ledger = ledger.New(ledger.Options{Store: s, Env: st.d.Env, Now: st.now, Log: log, Tasks: group, Hooks: &guard.Hooks})
	guard.Ledgers = st.d.Ledger
	rt := httpapi.NewRouter("all", http.NotFoundHandler())
	rt.Log = log
	recurring.Register(rt, st.d, smartassist.SuggestionActive)
	st.Handler = rt
	return st
}

func (st *station) request(user, method, target, body string) *http.Request {
	r := httptest.NewRequestWithContext(st.t.Context(), method, target, strings.NewReader(body))
	if user != "" {
		r.Header.Set("X-Test-User", user)
	}
	return r
}

func (st *station) send(user, method, target, body string) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	st.ServeHTTP(w, st.request(user, method, target, body))
	return w
}

func (st *station) want(user, method, target, body string, status int, want string) {
	st.t.Helper()
	if w := st.send(user, method, target, body); w.Code != status || w.Body.String() != want {
		st.t.Errorf("%s %s %s\n得到 %d %s\n應為 %d %s", method, target, body, w.Code, w.Body, status, want)
	}
}

// process 立即處理，應新增 n 筆。
func (st *station) process(user string, n string) {
	st.t.Helper()
	st.want(user, "POST", "/api/recurring/process", "", 200, `{"generated":`+n+`}`)
}

func (st *station) exec(sql string, args ...any) {
	st.t.Helper()
	testdb.Exec(st.t, st.s, sql, args...)
}

// rule 新增一筆固定收支，extra 是其他欄位，例如 "fx_fee = 3"。
func (st *station) rule(owner, id, frequency, startDate, extra string) {
	st.t.Helper()
	st.exec(`INSERT INTO recurring (id, user_id, type, amount, frequency, start_date) VALUES ($1, $2, 'expense', 70, $3, $4)`, id, owner, frequency, startDate)
	if extra != "" {
		st.exec("UPDATE recurring SET "+extra+" WHERE id = $1", id)
	}
}

// dates 依序列出一筆固定收支的入帳日，不含手續費。
func (st *station) dates(id string) []string {
	st.t.Helper()
	return st.column("SELECT date FROM transactions WHERE source_recurring_id = $1 AND scheduled_date = date AND is_fx_fee = 0 ORDER BY date", id)
}

func (st *station) wantDates(id string, want ...string) {
	st.t.Helper()
	if got := st.dates(id); !slices.Equal(got, want) {
		st.t.Errorf("%s 的入帳日是 %v，應為 %v", id, got, want)
	}
}

func (st *station) column(sql string, args ...any) []string {
	st.t.Helper()
	rows, err := st.s.Pool.Query(st.t.Context(), sql, args...)
	if err != nil {
		st.t.Fatal(err)
	}
	out, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		st.t.Fatal(err)
	}
	return out
}

// state 是「last_generated/needs_attention」。
func (st *station) state(id string) string {
	st.t.Helper()
	return testdb.One[string](st.t, st.s, "SELECT COALESCE(last_generated, '') || '/' || needs_attention FROM recurring WHERE id = $1", id)
}

// person 新增使用者，和一個現金帳戶、一張信用卡、一組分類，名稱以使用者開頭。
func (st *station) person(id, timezone string) {
	st.t.Helper()
	testdb.User(st.t, st.s, id)
	st.exec("UPDATE users SET timezone = $2 WHERE id = $1", id, timezone)
	st.places(id)
}

func (st *station) places(owner string) {
	st.t.Helper()
	st.exec(`INSERT INTO accounts (id, user_id, name, category, account_type, overseas_fee_rate, is_active) VALUES
		($1 || '-cash', $1, '現金', 'cash', '現金', NULL, 1), ($1 || '-card', $1, '卡', 'credit_card', '信用卡', 1.5, 1),
		($1 || '-off', $1, '停用', '', '信用卡', 1.5, 0)`, owner)
	st.exec(`INSERT INTO categories (id, user_id, name, type, parent_id) VALUES ($1 || '-food', $1, '餐飲', 'expense', '')`, owner)
}

// family 建立共用帳本 id，成員是擁有者 owner、編輯者 editor 與檢視者 viewer，資料屬於 dataOwner。
func (st *station) family(id, dataOwner, timezone string) {
	st.t.Helper()
	roles := []string{"owner", "editor", "viewer"}
	for _, role := range roles {
		st.person(role, "Asia/Taipei")
	}
	st.exec(`INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at)
		VALUES ($1, '家用', 'owner', $2, $3, 1, 1)`, id, dataOwner, timezone)
	for _, role := range roles {
		st.exec("INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ($1, $2::text, $2::text)", id, role)
	}
	st.places(dataOwner)
}
