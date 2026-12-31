package scheduler_test

import (
	"context"
	"fmt"
	"maps"
	"slices"
	"strings"
	"sync"
	"testing"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/scheduler"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// recorder 記下送出的查詢名稱。每項工作第一個查詢都不同，看得出哪些工作真的執行了。
type recorder struct {
	mu   sync.Mutex
	seen map[string]int
}

func (r *recorder) TraceQueryStart(ctx context.Context, _ *pgx.Conn, q pgx.TraceQueryStartData) context.Context {
	if name, ok := strings.CutPrefix(q.SQL, "-- name: "); ok {
		name, _, _ = strings.Cut(name, " ")
		r.mu.Lock()
		r.seen[name]++
		r.mu.Unlock()
	}
	return ctx
}
func (*recorder) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}

func (r *recorder) take() map[string]int {
	r.mu.Lock()
	defer r.mu.Unlock()
	out := r.seen
	r.seen = map[string]int{}
	return out
}

// signature 是每項工作一定會做、而且別的工作不會做的查詢。
var signature = map[string]string{
	config.JobRecurring:      "LedgerRecurringVersion",
	config.JobInvoiceMatch:   "InvoicesRetryOwners",
	config.JobStockRecurring: "LedgerStockRecurringVersion",
	config.JobStockPrice:     "QuotesSchedule",
	config.JobWebhook:        "WebhooksDue",
	config.JobPush:           "PushAcquireLease",
	config.JobAuditPrune:     "SchedulerPruneLogins",
	config.JobReports:        "StatsReportEnabledSchedules",
	config.JobRestic:         "BackupActiveRun",
	config.JobKeyring:        "RotationSchedule",
}

func traced(t *testing.T, jobs string) (*testapp.App, *recorder) {
	t.Helper()
	s, rec := testdb.New(t), &recorder{seen: map[string]int{}}
	testapp.User(t, s, "u1", "")
	cfg := s.Pool.Config()
	cfg.ConnConfig.Tracer = rec
	pool, err := pgxpool.NewWithConfig(t.Context(), cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(pool.Close)
	public, private, err := config.NewVAPIDKeys()
	if err != nil {
		t.Fatal(err)
	}
	return testapp.New(t, &store.Store{Pool: pool}, testapp.Options{Env: map[string]string{
		"ASSETPILOT_GO_JOBS": jobs, "KEYRING_ENABLE": "true", "KEYRING_ROOT_KEK": "MDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWY=",
		"API_TOKEN_ENCRYPTION_KEY": strings.Repeat("ab", 32), "VAPID_PUBLIC_KEY": public, "VAPID_PRIVATE_KEY": private,
		"ASSETPILOT_RESTIC_PASSWORD": "p", "ASSETPILOT_RESTIC_ACCESS_KEY_ID": "id", "ASSETPILOT_RESTIC_SECRET_ACCESS_KEY": "secret",
		"ASSETPILOT_RESTIC_ENDPOINT": "https://s3.eu-central-1.s4.mega.io", "ASSETPILOT_RESTIC_BUCKET": "restic-backups", "ASSETPILOT_RESTIC_REGION": "eu-central-1",
	}}), rec
}

// 10 項工作各自只有列在 ASSETPILOT_GO_JOBS 時才由 Go 執行。
//
// 沒列出的由 Node 執行：config.GoRuns 和 nodeRunsJob 剛好相反，由 golden 的 go-jobs 逐項核對。
func TestEachJobRunsOnlyWhenListed(t *testing.T) {
	if len(signature) != 10 || len(config.Jobs()) != 10 {
		t.Fatalf("應有 10 項工作，得到 %d 與 %d", len(signature), len(config.Jobs()))
	}
	lists := map[string][]string{"都沒有": nil, "全部": config.Jobs()}
	for _, name := range config.Jobs() {
		lists["只有 "+name] = []string{name}
		lists["除了 "+name] = slices.DeleteFunc(config.Jobs(), func(other string) bool { return other == name })
	}
	for name, listed := range lists {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			a, rec := traced(t, strings.Join(listed, ","))
			a.Token("u1")
			rec.take()
			scheduler.New(a.Deps, scheduler.Options{}).RunOnce(t.Context())
			if w := a.Do("u1", "GET", "/api/accounts", nil); w.Code != 200 {
				t.Fatalf("得到 %d %s", w.Code, w.Body)
			}
			a.Deps.Tasks.Wait()
			seen := rec.take()
			for job, query := range signature {
				if want := slices.Contains(listed, job); (seen[query] > 0) != want {
					t.Errorf("%s 執行 %d 次，應執行=%v", job, seen[query], want)
				}
			}
			if seen["RotationHeartbeat"] == 0 {
				t.Error("不管輪替由誰執行，都要回報心跳")
			}
		})
	}
}

func TestPlan(t *testing.T) {
	a, _ := traced(t, strings.Join(config.Jobs(), ","))
	want := map[string]string{
		"apple-grant-revocation":    "1m0s*",
		"ledger-invitation-cleanup": "1h0m0s*",
		"keyring-heartbeat":         "30s*",
		"invoice-match":             "10s",
		"webhook":                   "1m0s",
		"push":                      "5m0s*",
		"reports":                   "1m0s*",
		"restic":                    "30s*",
		"keyring":                   "30s*",
	}
	if got := scheduler.New(a.Deps, scheduler.Options{}).Plan(); !maps.Equal(got, want) {
		t.Errorf("得到 %v，應為 %v", got, want)
	}
	delete(want, "keyring-heartbeat")
	if got := scheduler.New(a.Deps, scheduler.Options{NoHeartbeat: true}).Plan(); !maps.Equal(got, want) {
		t.Errorf("得到 %v，應為 %v", got, want)
	}
	// 設定了寄信才有邀請的提醒。
	mail := testapp.New(t, testdb.New(t), testapp.Options{Env: map[string]string{"EMAIL_PROVIDER_PRIMARY": "resend", "RESEND_API_KEY": "key", "RESEND_FROM_EMAIL": "no-reply@example.test"}})
	if got := scheduler.New(mail.Deps, scheduler.Options{}).Plan()["ledger-invitation-reminder"]; got != "1h0m0s*" {
		t.Errorf("邀請的提醒排成 %q", got)
	}
}

// 200 個已登入的請求，每項工作只查詢一次。固定收支與定期定額每次都要核對版本，和 Node 相同。
func TestManyRequestsShareOneRound(t *testing.T) {
	a, rec := traced(t, strings.Join(config.Jobs(), ","))
	a.Token("u1")
	rec.take()
	testdb.Together(200, func(int) {
		if w := a.Do("u1", "GET", "/api/accounts", nil); w.Code != 200 {
			t.Errorf("得到 %d", w.Code)
		}
	})
	a.Deps.Tasks.Wait()
	seen := rec.take()
	for _, job := range []string{config.JobStockPrice, config.JobWebhook, config.JobAuditPrune, config.JobReports} {
		if n := seen[signature[job]]; n != 1 {
			t.Errorf("%s 查詢了 %d 次", job, n)
		}
	}
	if n := seen["PushAcquireLease"]; n != 0 {
		t.Errorf("請求觸發的推播不該掃描所有人，得到 %d", n)
	}
}

// 工作卡住時，請求照常回應。
func TestRequestsDoNotWaitForJobs(t *testing.T) {
	a, _ := traced(t, config.JobAuditPrune+","+config.JobReports)
	s := a.Deps.Store
	a.Token("u1")
	gate, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	if _, err := gate.Exec(t.Context(), "LOCK TABLE login_audit_logs, report_schedules IN ACCESS EXCLUSIVE MODE"); err != nil {
		t.Fatal(err)
	}
	if w := a.Do("u1", "GET", "/api/accounts", nil); w.Code != 200 { // 沒有先交給背景的話會一直等
		t.Errorf("得到 %d %s", w.Code, w.Body)
	}
	if err := gate.Rollback(t.Context()); err != nil {
		t.Fatal(err)
	}
	a.Deps.Tasks.Wait()
}

func TestAuditPrune(t *testing.T) {
	a, _ := traced(t, config.JobAuditPrune)
	s, day := a.Deps.Store, int64(86_400_000)
	now := testapp.Now.UnixMilli()
	testdb.Exec(t, s, `INSERT INTO login_audit_logs (id, user_id, email, login_at, ip_address)
		SELECT 'old' || n, 'u1', 'e', $1, '' FROM generate_series(1, 12001) n`, now-90*day-1)
	testdb.Exec(t, s, "INSERT INTO login_audit_logs (id, user_id, email, login_at, ip_address) VALUES ('edge', 'u1', 'e', $1, '')", now-90*day)
	testdb.Exec(t, s, `INSERT INTO data_operation_audit_log (id, user_id, role, action, "timestamp", result) VALUES
		('old', 'u', 'user', 'x', '2026-11-01T00:00:00.000Z', 'success'), ('new', 'u', 'user', 'x', '2026-12-20T00:00:00.000Z', 'success')`)
	testdb.Exec(t, s, "UPDATE system_settings SET audit_log_retention_days = '30'")
	left := func() string {
		return fmt.Sprint(testdb.One[int](t, s, "SELECT count(*) FROM login_audit_logs WHERE id LIKE 'old%' OR id = 'edge'"),
			" ", testdb.One[string](t, s, "SELECT coalesce(string_agg(id, ','), '') FROM data_operation_audit_log WHERE action = 'x'"))
	}
	visit := func() {
		t.Helper()
		if w := a.Do("u1", "GET", "/api/accounts", nil); w.Code != 200 {
			t.Fatalf("得到 %d", w.Code)
		}
		a.Deps.Tasks.Wait()
	}

	// 失敗時下一個請求就再試，不必等一天。
	testdb.Exec(t, s, "ALTER TABLE login_audit_logs RENAME COLUMN login_at TO broken")
	visit()
	testdb.Exec(t, s, "ALTER TABLE login_audit_logs RENAME COLUMN broken TO login_at")
	if got := left(); got != "12002 old,new" && got != "12002 new,old" {
		t.Fatalf("失敗後剩下 %s", got)
	}
	visit()
	if got := left(); got != "1 new" {
		t.Errorf("清除後剩下 %s", got)
	}
	testdb.Exec(t, s, "INSERT INTO login_audit_logs (id, user_id, email, login_at, ip_address) VALUES ('old', 'u1', 'e', 1, '')")
	visit()
	if got := left(); got != "2 new" {
		t.Errorf("24 小時內不能再清一次，剩下 %s", got)
	}
}
