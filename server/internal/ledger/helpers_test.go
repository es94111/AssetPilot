package ledger

import (
	"bytes"
	"log/slog"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/access"
	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tasks"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// clock 是可以調整的時間。
type clock struct {
	mu sync.Mutex
	at time.Time
}

func (c *clock) now() time.Time {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.at
}

func (c *clock) set(at time.Time) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.at = at
}

// logs 收集紀錄，確認失敗有留下訊息。
type logs struct {
	mu sync.Mutex
	b  bytes.Buffer
}

func (l *logs) Write(p []byte) (int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.b.Write(p)
}

func (l *logs) String() string {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.b.String()
}

type testService struct {
	*Service
	clock *clock
	logs  *logs
}

// newService 建立一個伺服器程序的 Service，兩項自動工作都交給 Go。
func newService(t *testing.T, s *store.Store, hooks *access.Hooks) testService {
	t.Helper()
	c := &clock{at: time.Date(2026, 12, 23, 4, 0, 0, 0, time.UTC)}
	out := &logs{}
	log := slog.New(slog.NewTextHandler(out, nil))
	group := tasks.New(log)
	t.Cleanup(group.Wait)
	return testService{New(Options{
		Store: s, Now: c.now, Log: log, Tasks: group, Hooks: hooks,
		Env: config.FromMap(map[string]string{"ASSETPILOT_GO_JOBS": "recurring, stock-recurring"}),
	}), c, out}
}

// user 是剛通過登入檢查、還沒選帳本的身分。
func user(id, timezone string) auth.Identity {
	return auth.Identity{OwnerID: id, ActorID: id, Timezone: timezone, Email: id + "@example.test"}
}

func addLedger(t *testing.T, s *store.Store, id, dataOwner, timezone, owner string) {
	t.Helper()
	testdb.Exec(t, s, `INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, timezone, is_shared, created_at)
		VALUES ($1, '帳本 ' || $1, $2, $3, $4, 1, 1)`, id, owner, dataOwner, timezone)
	addMember(t, s, id, owner, "owner")
}

func addMember(t *testing.T, s *store.Store, ledgerID, userID, role string) {
	t.Helper()
	testdb.Exec(t, s, "INSERT INTO ledger_members (ledger_id, user_id, role) VALUES ($1, $2, $3)", ledgerID, userID, role)
}

func removeMember(t *testing.T, s *store.Store, ledgerID, userID string) {
	t.Helper()
	testdb.Exec(t, s, "DELETE FROM ledger_members WHERE ledger_id = $1 AND user_id = $2", ledgerID, userID)
}

// auditRows 依序列出帳本稽核，不含每次都不同的 id 與時間。
func auditRows(t *testing.T, s *store.Store) [][]string {
	t.Helper()
	rows, err := s.Pool.Query(t.Context(), `SELECT ARRAY[ledger_id, actor_user_id, actor_email, actor_role, action,
		resource_type, resource_id, result, ip_address, user_agent, metadata] FROM ledger_audit_log ORDER BY created_at, id`)
	if err != nil {
		t.Fatal(err)
	}
	out, err := pgx.CollectRows(rows, pgx.RowTo[[]string])
	if err != nil {
		t.Fatal(err)
	}
	return out
}

// waitForLock 等到有連線卡在資料庫的鎖。
func waitForLock(t *testing.T, s *store.Store) {
	t.Helper()
	for range 500 {
		if testdb.One[int](t, s, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'") > 0 {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatal("沒有任何連線在等鎖")
}
