package push

import (
	"bufio"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func runAll(t *testing.T, s *Service) int {
	t.Helper()
	n, err := s.RunAll(t.Context())
	if err != nil {
		t.Error(err)
	}
	return n
}

// payday 準備一位今天領到股利的訂閱者。
func payday(t *testing.T, s *Service, db *store.Store) {
	t.Helper()
	subscribe(t, s, "u1", device1("a"))
	testdb.Exec(t, db, stock, "u1")
	testdb.Exec(t, db, "INSERT INTO stock_dividends (id, user_id, stock_id, amount, date, cash_dividend) VALUES ('d1', 'u1', 's', 1, '2026-12-22', 1)")
}

func holder(t *testing.T, db *store.Store) string {
	t.Helper()
	return testdb.One[string](t, db, "SELECT lock_owner || '/' || lock_until FROM web_push_scheduler_locks WHERE lock_name = 'event-scan'")
}

func TestLease(t *testing.T) {
	t.Parallel()
	s, _, db := setup(t)
	now := noon
	s.d.Now = func() time.Time { return now }
	acquire := func(owner string, want bool) {
		t.Helper()
		if got, err := s.AcquireLease(t.Context(), owner); err != nil || got != want {
			t.Errorf("%s 取得租約 %v：%v", owner, got, err)
		}
	}
	renew := func(owner string, want bool) {
		t.Helper()
		if got, err := s.RenewLease(t.Context(), owner); err != nil || got != want {
			t.Errorf("%s 延長租約 %v：%v", owner, got, err)
		}
	}
	release := func(owner string) {
		t.Helper()
		if err := s.ReleaseLease(t.Context(), owner); err != nil {
			t.Error(err)
		}
	}
	acquire("a", true)
	now = now.Add(time.Millisecond)
	acquire("b", false)
	acquire("a", true)
	renew("b", false)
	now = now.Add(10 * time.Minute)
	renew("a", true)
	now = now.Add(Lease) // 剛好到期，持有者不能再延長，別人可以接手
	renew("a", false)
	acquire("b", true)
	release("a") // 舊持有者不能清掉新的租約
	acquire("a", false)
	release("b")
	acquire("a", true)
	release("a")
	if got := holder(t, db); got != "/0" {
		t.Errorf("釋放後是 %s", got)
	}
}

func TestRunAllSendsToIdleUsers(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	payday(t, s, db)
	testdb.User(t, db, "u0") // 沒有訂閱
	testdb.User(t, db, "u2")
	subscribe(t, s, "u2", device1("b"))
	testdb.User(t, db, "u3")
	subscribe(t, s, "u3", device1("c"))
	testdb.Exec(t, db, "UPDATE users SET is_active = 0 WHERE id = 'u3'")
	if n := runAll(t, s); n != 2 || to.count() != 1 || recorded(t, db, dividendEvent("d1")) != 1 {
		t.Errorf("掃描 %d 人，送出 %d 則", n, to.count())
	}
	if got := holder(t, db); got != "/0" {
		t.Errorf("掃描後應釋放租約，得到 %s", got)
	}
}

func TestRunAllReadsEveryPage(t *testing.T) {
	t.Parallel()
	s, _, db := setup(t)
	testdb.Exec(t, db, `INSERT INTO users (id, email, password_hash, display_name, is_active, timezone)
		SELECT 'p' || lpad(n::text, 4, '0'), n || '@example.test', 'x', 'x', 1, 'Asia/Taipei' FROM generate_series(1, 205) n`)
	testdb.Exec(t, db, `INSERT INTO web_push_subscriptions (id, user_id, endpoint, p256dh, auth, created_at, updated_at)
		SELECT id, id, 'https://fcm.googleapis.com/' || id, 'x', 'x', 1, 1 FROM users WHERE id LIKE 'p%'`)
	if n := runAll(t, s); n != 205 {
		t.Errorf("掃描 %d 人", n)
	}
}

func TestOnlyRunsWhenHandedOver(t *testing.T) {
	t.Parallel()
	_, to, db := setup(t)
	d := deps(db, to, map[string]string{"ASSETPILOT_GO_JOBS": "webhook"})
	s := New(d)
	payday(t, s, db)
	s.RunDue("u1", "Asia/Taipei")
	d.Tasks.Wait()
	if n := runAll(t, s); n != 0 || to.count() != 0 {
		t.Errorf("沒有交給 Go 時不應發送，掃描 %d 人，送出 %d 則", n, to.count())
	}
}

func TestRunDue(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	payday(t, s, db)
	now := noon
	s.d.Now = func() time.Time { return now }
	run := func(want int) {
		t.Helper()
		s.RunDue("u1", "Asia/Taipei")
		s.d.Tasks.Wait()
		if to.count() != want {
			t.Errorf("共送出 %d 則，應為 %d", to.count(), want)
		}
	}
	run(1)
	testdb.Exec(t, db, "INSERT INTO stock_dividends (id, user_id, stock_id, amount, date, cash_dividend) VALUES ('d2', 'u1', 's', 1, '2026-12-22', 1)")
	now = now.Add(59 * time.Second)
	run(1) // 還在冷卻
	now = now.Add(time.Second)
	run(2)
}

// 多個執行個體同時掃描時，只有一個拿到租約，通知只送一次。
func TestConcurrentSweeps(t *testing.T) {
	db, to := testdb.NewSize(t, testdb.Workers), &service{}
	testdb.User(t, db, "u1")
	payday(t, New(deps(db, to, nil)), db)
	to.mu.Lock()
	to.answer = func(message) (int, error) { time.Sleep(300 * time.Millisecond); return 201, nil }
	to.mu.Unlock()
	replicas := make([]*Service, testdb.Workers)
	for i := range replicas {
		replicas[i] = New(deps(db, to, nil))
	}
	testdb.Warm(t, db, testdb.Workers)
	var scanned atomic.Int64
	testdb.Together(testdb.Workers, func(i int) { scanned.Add(int64(runAll(t, replicas[i]))) })
	if scanned.Load() != 1 || to.count() != 1 {
		t.Errorf("共掃描 %d 人，送出 %d 則", scanned.Load(), to.count())
	}
}

func TestStopsAfterLosingLease(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	s.heartbeat = 10 * time.Millisecond
	payday(t, s, db)
	testdb.User(t, db, "u2")
	subscribe(t, s, "u2", device1("b"))
	testdb.Exec(t, db, "INSERT INTO stock_dividends (id, user_id, stock_id, amount, date, cash_dividend) VALUES ('d2', 'u2', 's', 1, '2026-12-22', 1)")
	to.mu.Lock()
	to.answer = func(message) (int, error) {
		if _, err := db.Pool.Exec(t.Context(), "UPDATE web_push_scheduler_locks SET lock_owner = 'other', lock_until = $1", noon.Add(time.Hour).UnixMilli()); err != nil {
			t.Error(err)
		}
		time.Sleep(200 * time.Millisecond)
		return 201, nil
	}
	to.mu.Unlock()
	if n := runAll(t, s); n != 1 || to.count() != 1 {
		t.Errorf("失去租約後應停下來，掃描 %d 人，送出 %d 則", n, to.count())
	}
	if got := holder(t, db); !strings.HasPrefix(got, "other/") {
		t.Errorf("不能釋放別人的租約，得到 %s", got)
	}
}

func TestRunAllStopsOnShutdown(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	payday(t, s, db)
	if n, _ := s.RunAll(cancelled(t)); n != 0 || to.count() != 0 || holder(t, db) != "/0" {
		t.Errorf("關機後不應開始，掃描 %d 人，租約 %s", n, holder(t, db))
	}
}

// Node 與 Go 共用同一列租約和同一份發送紀錄，換手期間同一則也只送一次。
func TestSharesLeaseWithNode(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	s.d.Now = time.Now
	payday(t, s, db)
	today := time.Now().UTC().Format(time.DateOnly)
	testdb.Exec(t, db, "UPDATE stock_dividends SET date = $1", today)
	testdb.Exec(t, db, "UPDATE users SET timezone = 'UTC'")
	cmd, stderr := node(t, db, "lease", "node-replica")
	in, err := cmd.StdinPipe()
	if err != nil {
		t.Fatal(err)
	}
	out, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	lines, got := bufio.NewScanner(out), ""
	for got == "" && lines.Scan() {
		got = lines.Text()
	}
	if got != "true" {
		t.Fatalf("Node 沒有取得租約：%q\n%s", got, stderr)
	}
	if n := runAll(t, s); n != 0 || to.count() != 0 {
		t.Errorf("Node 掃描時 Go 應略過，掃描 %d 人", n)
	}
	if err := in.Close(); err != nil {
		t.Fatal(err)
	}
	if err := cmd.Wait(); err != nil {
		t.Fatalf("%v\n%s", err, stderr)
	}
	if n := runAll(t, s); n != 1 || to.count() != 1 {
		t.Errorf("Node 釋放後 Go 應接手，掃描 %d 人，送出 %d 則", n, to.count())
	}
}

func TestDedupesWithNode(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	subscribe(t, s, "u1", device1("a"))
	for i, c := range []struct {
		json  string
		event Event
	}{
		{`{"category":"dividend","dividendId":"d1"}`, dividendEvent("d1")},
		{`{"category":"bill_due","accountId":"a1","cycleEnd":"2026-12-22"}`, billDueEvent("a1", "2026-12-22")},
		{`{"category":"budget_exceeded","budgetId":"b1","yearMonth":"2026-12"}`, budgetEvent("b1", "2026-12")},
	} {
		type result struct {
			Status string
			Sent   int
		}
		if i%2 == 0 { // Node 先送
			if got := nodeResult[result](t, db, "dispatch", "u1", c.json); got != (result{statusCompleted, 1}) {
				t.Errorf("Node 得到 %+v", got)
			}
			if out := send(t, s, "u1", c.event); out.status != statusDuplicate {
				t.Errorf("Go 不應重送 %s，得到 %+v", c.event.Key, out)
			}
			continue
		}
		if out := send(t, s, "u1", c.event); out.status != statusCompleted {
			t.Errorf("得到 %+v", out)
		}
		if got := nodeResult[result](t, db, "dispatch", "u1", c.json); got != (result{statusDuplicate, 0}) {
			t.Errorf("Node 不應重送 %s，得到 %+v", c.event.Key, got)
		}
	}
	if to.count() != 1 {
		t.Errorf("Go 共送出 %d 則", to.count())
	}
}

func TestMismatchedKeyFailsClosed(t *testing.T) {
	t.Parallel()
	s, to, db := setup(t)
	payday(t, s, db)
	if _, ok := s.configured(t.Context()); !ok {
		t.Fatal("第一個執行個體應登記成功")
	}
	public, private, err := config.NewVAPIDKeys()
	if err != nil {
		t.Fatal(err)
	}
	other := New(deps(db, to, map[string]string{publicKeyEnv: public, privateKeyEnv: private}))
	if _, ok := other.configured(t.Context()); ok {
		t.Error("金鑰不同的執行個體不能發送")
	}
	if n := runAll(t, other); n != 0 || to.count() != 0 {
		t.Errorf("掃描 %d 人，送出 %d 則", n, to.count())
	}
	if out, err := other.test(t.Context(), "u1"); err != nil || out.status != statusFailed || out.reason() != "Web Push 金鑰未設定" {
		t.Errorf("得到 %+v：%v", out, err)
	}
	if got := testdb.One[string](t, db, "SELECT public_key || '/' || created_at FROM web_push_vapid_config"); got != fmt.Sprintf("%s/%d", testKeys.public, noon.UnixMilli()) {
		t.Errorf("登記的公鑰被改成 %s", got)
	}
}

// 20 個執行個體各有不同的金鑰同時啟動，只有登記成功的那一把可以使用。
func TestConcurrentRegistration(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	replicas := make([]*Service, testdb.Workers)
	for i := range replicas {
		public, private, err := config.NewVAPIDKeys()
		if err != nil {
			t.Fatal(err)
		}
		replicas[i] = New(deps(db, &service{}, map[string]string{publicKeyEnv: public, privateKeyEnv: private}))
	}
	testdb.Warm(t, db, testdb.Workers)
	var winners atomic.Int64
	testdb.Together(testdb.Workers, func(i int) {
		if _, ok := replicas[i].configured(t.Context()); ok {
			winners.Add(1)
		}
	})
	if winners.Load() != 1 {
		t.Errorf("有 %d 把金鑰成立", winners.Load())
	}
}

func TestGeneratesMissingKeyOnlyOnce(t *testing.T) {
	t.Parallel()
	path := filepath.Join(t.TempDir(), ".env")
	log := deps(nil, &service{}, nil).Log
	env, err := config.LoadWith(log, config.Options{GenerateSecrets: true, Base: config.FromMap(map[string]string{"ENV_PATH": path})})
	if err != nil {
		t.Fatal(err)
	}
	if err := config.WriteEnvVars(env, map[string]string{publicKeyEnv: "broken", privateKeyEnv: "broken"}); err != nil {
		t.Fatal(err)
	}
	file := func() string {
		b, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		return string(b)
	}
	// 資料庫已經登記過金鑰時，不能產生新的，也不能動到檔案。
	registered := testdb.New(t)
	testdb.Exec(t, registered, "INSERT INTO web_push_vapid_config VALUES (1, 'original', 1)")
	d := deps(registered, &service{}, nil)
	d.Env = env
	before := file()
	if _, ok := New(d).configured(t.Context()); ok || file() != before {
		t.Error("不能換掉已經登記的金鑰")
	}
	fresh := deps(testdb.New(t), &service{}, nil)
	fresh.Env = env
	keys, ok := New(fresh).configured(t.Context())
	if !ok || !config.ValidVAPIDKeyPair(keys.public, keys.private) || !strings.Contains(file(), publicKeyEnv+"="+keys.public+"\n") {
		t.Errorf("第一次使用時應產生並保存：%v\n%s", ok, file())
	}
	if again, ok := New(fresh).configured(t.Context()); !ok || again != keys {
		t.Error("重新啟動後應沿用同一組金鑰")
	}
}
