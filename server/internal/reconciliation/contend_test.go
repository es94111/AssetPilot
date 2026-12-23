package reconciliation

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/imports"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const conns = testdb.Workers + 3 // gated 自己用兩條

func must(t *testing.T, err error) {
	t.Helper()
	if err != nil {
		t.Fatal(err)
	}
}

// crowd 建立開滿連線的測試庫。locks 為 false 時擁有者鎖失去作用。
func crowd(t *testing.T, locks bool) *store.Store {
	t.Helper()
	s := testdb.NewSize(t, conns)
	if !locks {
		testdb.DisableLocks(t, s)
	}
	seed(t, s, "u")
	testdb.Warm(t, s, conns)
	return s
}

// waiting 是卡在資料庫鎖的連線數。
func waiting(t *testing.T, s *store.Store) int {
	t.Helper()
	return testdb.One[int](t, s, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'")
}

func until(t *testing.T, what string, ready func() bool) {
	t.Helper()
	for range 2000 {
		if ready() {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Error("等不到：" + what)
}

// gated 同時執行 n 個工作，等每一個都已完成或卡在鎖上，才放行 table 的寫入。
// 每個工作這時都已經讀完、還沒寫入，對照組不靠運氣就會出錯。
func gated(t *testing.T, s *store.Store, table string, n int, work func(i int)) {
	t.Helper()
	gate, err := s.Pool.Begin(t.Context())
	must(t, err)
	defer func() { _ = gate.Rollback(context.WithoutCancel(t.Context())) }()
	_, err = gate.Exec(t.Context(), "LOCK TABLE "+table+" IN SHARE MODE")
	must(t, err)
	var done atomic.Int64
	var all sync.WaitGroup
	all.Go(func() {
		testdb.Together(n, func(i int) {
			defer done.Add(1)
			work(i)
		})
	})
	until(t, "每個工作都走到寫入前", func() bool { return int(done.Load())+waiting(t, s) >= n })
	must(t, gate.Commit(t.Context()))
	all.Wait()
}

// 同名設定同時送出只能存一筆。資料表沒有唯一索引，只靠鎖。
func TestProfileSavedOnce(t *testing.T) {
	for _, locks := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locks), func(t *testing.T) {
			s := crowd(t, locks)
			e := newSite(t, s)
			out := make([]response, testdb.Workers)
			gated(t, s, "reconciliation_import_profiles", testdb.Workers, func(i int) {
				out[i] = e.send("u", "POST", "profiles", `{"name":"銀行","profile":`+mapping+`}`)
			})
			saved := map[any]bool{}
			for _, r := range out {
				if r.Status != http.StatusCreated {
					t.Fatalf("應該都成功：%v", r)
				}
				saved[r.Body["profile"].(obj)["id"]] = true
			}
			n := testdb.One[int](t, s, "SELECT count(*) FROM reconciliation_import_profiles")
			if locks != (n == 1) || len(saved) != n {
				t.Errorf("上鎖=%v 時存了 %d 筆，回應有 %d 個識別碼", locks, n, len(saved))
			}
		})
	}
}

func TestProfileDeletedOnce(t *testing.T) {
	s := crowd(t, true)
	e := newSite(t, s)
	id := e.send("u", "POST", "profiles", `{"name":"銀行","profile":`+mapping+`}`).Body["profile"].(obj)["id"].(string)
	out := make([]response, testdb.Workers)
	gated(t, s, "reconciliation_import_profiles", testdb.Workers, func(i int) { out[i] = e.send("u", "DELETE", "profiles?id="+id, "") })
	statuses := map[int]int{}
	for _, r := range out {
		statuses[r.Status]++
	}
	audits := testdb.One[int](t, s, "SELECT count(*) FROM data_operation_audit_log WHERE action = 'delete_reconciliation_profile'")
	if statuses[200] != 1 || statuses[404] != testdb.Workers-1 || audits != 1 {
		t.Errorf("只能刪除一次：%v，稽核 %d 筆", statuses, audits)
	}
}

// 10 個程序各自匯入（例如過渡期的 Node 與 Go），等它們都比對完、停在寫入前，另外 10 個請求才刪除比對到的資料。
// 提交時檢查保存的結果，不能指向已經刪除的交易或帳戶。
func TestImportKeepsLiveReferences(t *testing.T) {
	const half = testdb.Workers / 2
	for _, c := range []struct{ name, domain, more, table, column, remove string }{
		{"交易", "transactions", "", "reconciliation_items", "ledger_id",
			"DELETE FROM transactions WHERE id = 'ut' || lpad($1, 2, '0')"},
		{"帳戶", "accounts", `,"accountId":"ubank"`, "reconciliation_sessions", "account_id",
			"DELETE FROM accounts WHERE id = 'ubank' AND $1 <> ''"},
	} {
		for _, locks := range []bool{false, true} {
			t.Run(fmt.Sprintf("%s/上鎖=%v", c.name, locks), func(t *testing.T) {
				s := testdb.NewSize(t, conns)
				if !locks {
					testdb.DisableLocks(t, s)
				}
				seed(t, s, "u")
				testdb.Exec(t, s, `CREATE FUNCTION alive() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
					IF NOT EXISTS (SELECT 1 FROM `+c.domain+` WHERE id = NEW.`+c.column+`) THEN RAISE EXCEPTION 'dangling'; END IF;
					RETURN NULL; END $$`)
				testdb.Exec(t, s, `CREATE CONSTRAINT TRIGGER alive AFTER INSERT ON `+c.table+` DEFERRABLE INITIALLY DEFERRED
					FOR EACH ROW WHEN (NEW.`+c.column+` <> '') EXECUTE FUNCTION alive()`)
				testdb.Warm(t, s, conns)
				sites := make([]site, half)
				for i := range sites {
					sites[i] = newSite(t, s)
				}
				out := make([]response, half)
				gated(t, s, "reconciliation_sessions", testdb.Workers, func(i int) {
					if i < half {
						out[i] = sites[i].send("u", "POST", "import", csvBody(statementCSV, c.more))
						return
					}
					until(t, "匯入都停在寫入前", func() bool { return waiting(t, s) >= half })
					err := s.InTx(t.Context(), func(tx pgx.Tx) error {
						if err := store.LockOwner(t.Context(), tx, c.domain, "u"); err != nil {
							return err
						}
						_, err := tx.Exec(t.Context(), c.remove, fmt.Sprint(i-half+1))
						return err
					})
					if err != nil {
						t.Error(err)
					}
				})
				statuses := map[int]int{}
				for _, r := range out {
					statuses[r.Status]++
				}
				t.Log(statuses)
				if locks && (statuses[200] == 0 || statuses[500] != 0) {
					t.Errorf("上鎖後不能保存已刪除的資料：%v", statuses)
				}
				if !locks && statuses[500] != half {
					t.Errorf("對照組沒有重現錯誤：%v", statuses)
				}
			})
		}
	}
}

// CON-12：同一位使用者同時只能有一個匯入，和帳戶、分類、交易匯入共用同一把鎖。期間也不能修改欄位設定。
func TestOnlyOneImportPerOwner(t *testing.T) {
	s := crowd(t, true)
	seed(t, s, "other")
	e := newSite(t, s)
	hold, err := s.Pool.Begin(t.Context())
	must(t, err)
	defer func() { _ = hold.Rollback(context.WithoutCancel(t.Context())) }()
	must(t, store.LockOwner(t.Context(), hold, "transactions", "u"))
	ctx, leave := context.WithCancel(t.Context())
	first := make(chan response, 1)
	go func() {
		w := httptest.NewRecorder()
		e.ServeHTTP(w, e.request("u", "POST", "import", csvBody(statementCSV, "")).WithContext(ctx))
		first <- response{Status: w.Code}
	}()
	until(t, "第一個匯入在等交易的鎖", func() bool { return waiting(t, s) == 1 })
	if p, ok := imports.StateFrom(e.d).Progress("u"); !ok || p.CompletedAt != nil || p.Phase != phaseMatching || p.Processed != 8 || p.Total != 0 {
		t.Errorf("進行中的進度不符：%+v", p)
	}
	var refused atomic.Int32
	testdb.Together(testdb.Workers, func(i int) {
		c := [][4]string{
			{"POST", "import", csvBody(statementCSV, ""), "您已有匯入進行中，請稍候完成後再試"},
			{"POST", "profiles", "", "匯入進行中，請稍候再試"}, {"DELETE", "profiles?id=x", "", "匯入進行中，請稍候再試"},
		}[i%3]
		if r := e.send("u", c[0], c[1], c[2]); r.Status == http.StatusConflict && r.Body["error"] == c[3] {
			refused.Add(1)
		}
	})
	if refused.Load() != testdb.Workers {
		t.Errorf("%d 個請求只有 %d 個收到 409", testdb.Workers, refused.Load())
	}
	if _, ok := imports.StateFrom(e.d).Begin("u", 1); ok {
		t.Error("其他匯入應該被擋住")
	}
	if r := e.send("other", "POST", "import", csvBody(statementCSV, "")); r.Status != 200 {
		t.Errorf("別人的匯入被擋住：%v", r)
	}
	leave() // 使用者中途離開，匯入仍會做完
	must(t, hold.Rollback(t.Context()))
	<-first
	if n := testdb.One[int](t, s, "SELECT count(*) FROM reconciliation_sessions WHERE user_id = 'u'"); n != 1 {
		t.Errorf("應該只有第一個匯入寫入，共 %d 筆", n)
	}
	if p, ok := imports.StateFrom(e.d).Progress("u"); imports.StateFrom(e.d).Busy("u") || !ok || p.CompletedAt == nil || p.Processed != 8 || p.Total != 8 {
		t.Errorf("鎖沒有放開，或進度沒有結果：%+v", p)
	}
}
