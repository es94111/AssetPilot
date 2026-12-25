package imports

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const twoRows = `{"autoCreate":true,"rows":[
	{"date":"2026-02-01","type":"支出","amount":1,"category":"新分類","account":"新帳戶","tags":"新標籤","note":"甲"},
	{"date":"2026-02-02","type":"支出","amount":2,"category":"新分類","account":"新帳戶","tags":"新標籤","note":"乙"}]}`

func TestFirstRowColumnsKeepFirstOccurrence(t *testing.T) {
	raw := []byte(`{"rows":[{"date":1,"9":2,"金額":3,"date":4,"2":5,"9":6,"note":7},{"extra":8}]}`)
	if got := firstRowColumns(raw); !slices.Equal(got, []string{"2", "9", "date", "金額", "note"}) {
		t.Errorf("第一列欄名順序或去重有誤：%v", got)
	}
}

// written 是這個使用者的帳戶、分類、標籤、關聯與交易筆數。
func written(t *testing.T, s *store.Store, user string) [5]int {
	t.Helper()
	var out [5]int
	for i, table := range []string{"accounts", "categories", "transaction_tags", "transaction_tag_links", "transactions"} {
		out[i] = testdb.One[int](t, s, "SELECT count(*) FROM "+table+" WHERE user_id = $1", user)
	}
	return out
}

func waitUntil(t *testing.T, what string, ready func() bool) {
	t.Helper()
	for range 1000 {
		if ready() {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatal("等不到：" + what)
}

// 每個請求各用一份 State，代表不同程序（例如過渡期的 Node），只剩資料庫的鎖能擋下重複寫入。
func TestImportsSerializeInDatabase(t *testing.T) {
	bodies := map[string]string{
		"accounts": `{"rows":[{"name":"甲"}]}`, "categories": `{"rows":[{"name":"甲","type":"支出"}]}`, "transactions": twoRows,
	}
	for kind, body := range bodies {
		t.Run(kind, func(t *testing.T) {
			testdb.LockCases(t, []string{kind}, func(t *testing.T, s *store.Store, locked bool) {
				testdb.User(t, s, "u1")
				out := make([]response, testdb.Workers)
				testdb.Race(t, s, func(i int) { out[i] = send(t, newDeps(s), kind, "u1", body) })
				for _, r := range out {
					if locked && r.Status != http.StatusOK {
						t.Fatalf("匯入失敗：%v", r)
					}
				}
				once := map[string]int{"accounts": 1, "categories": 1, "transactions": 2}[kind]
				saved := testdb.One[int](t, s, "SELECT count(*) FROM "+kind+" WHERE user_id = 'u1'")
				t.Logf("上鎖=%v，存了 %d 筆", locked, saved)
				if locked && saved != once {
					t.Errorf("應只有 %d 筆，實際 %d 筆", once, saved)
				}
				if locked && kind == "transactions" && written(t, s, "u1") != [5]int{1, 1, 1, 2, 2} {
					t.Errorf("自動建立的資料重複：%v", written(t, s, "u1"))
				}
				if !locked && saved <= once {
					t.Error("對照組沒有重現重複寫入，這個測試抓不到問題")
				}
			})
		})
	}
}

// CON-12：同一位使用者同時匯入，一個進行，其他收到「匯入進行中」。三種匯入共用一把鎖。
func TestOnlyOneImportPerOwner(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	testdb.User(t, s, "u2")
	d := newDeps(s)
	hold, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = hold.Rollback(context.Background()) }()
	if err := store.LockOwner(t.Context(), hold, "transactions", "u1"); err != nil {
		t.Fatal(err)
	}
	first := make(chan response, 1)
	go func() { first <- send(t, d, "transactions", "u1", twoRows) }()
	waitUntil(t, "第一個匯入開始", func() bool { return StateFrom(d).Busy("u1") })

	var refused atomic.Int32
	kinds := []string{"accounts", "categories", "transactions"}
	testdb.Together(testdb.Workers, func(i int) {
		r := send(t, d, kinds[i%3], "u1", `{"rows":[{}]}`)
		if r.Status == http.StatusConflict && r.Body["error"] == "IMPORT_IN_PROGRESS" && r.Body["message"] == "您已有匯入進行中，請稍候完成後再試" {
			refused.Add(1)
		}
	})
	if refused.Load() != testdb.Workers {
		t.Errorf("%d 個請求中只有 %d 個被拒絕", testdb.Workers, refused.Load())
	}
	if r := send(t, d, "accounts", "u2", `{"rows":[{"name":"甲"}]}`); r.Status != http.StatusOK {
		t.Errorf("別人的匯入被擋住：%v", r)
	}
	if err := hold.Rollback(t.Context()); err != nil {
		t.Fatal(err)
	}
	if r := <-first; r.Status != http.StatusOK || r.Body["imported"] != 2.0 {
		t.Errorf("第一個匯入應該成功：%v", r)
	}
	if StateFrom(d).Busy("u1") {
		t.Error("匯入結束後鎖沒有放開")
	}
}

// IMP-02：寫到第二批時資料庫斷線或拒絕某一列，不留下任何資料，鎖要放開，重送同一批要成功。
func TestFailedImportLeavesNothing(t *testing.T) {
	const rows = 1200
	body := `{"autoCreate":true,` + repeat(rows, func(i int) string {
		return fmt.Sprintf(`{"date":"2026-02-01","type":"支出","amount":%d,"category":"分類%d","account":"帳戶","tags":"標籤","note":"第%d列"}`, i+1, i%3, i)
	})[1:]
	for _, c := range []struct{ name, action, message string }{
		{"資料庫斷線", "PERFORM pg_terminate_backend(pg_backend_pid());", "terminating connection due to administrator command"},
		{"中間某一列失敗", "RAISE EXCEPTION 'row refused';", "row refused"},
	} {
		t.Run(c.name, func(t *testing.T) {
			s := testdb.New(t)
			testdb.User(t, s, "u1")
			// 序列不受還原影響，只有第一次會失敗。能讀到第一列，證明前一批確實已經寫入。
			testdb.Exec(t, s, "CREATE SEQUENCE attempts")
			testdb.Exec(t, s, `CREATE FUNCTION fail_once() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
				IF NOT EXISTS (SELECT FROM transactions WHERE note = '第0列') THEN RAISE EXCEPTION 'first batch missing'; END IF;
				IF nextval('attempts') = 1 THEN `+c.action+` END IF; RETURN NEW; END $$`)
			testdb.Exec(t, s, `CREATE TRIGGER fail_once AFTER INSERT ON transactions FOR EACH ROW WHEN (NEW.note = '第700列') EXECUTE FUNCTION fail_once()`)
			d := newDeps(s)
			r := send(t, d, "transactions", "u1", body)
			if r.Status != http.StatusInternalServerError || r.Body["error"] != "匯入失敗" || r.Body["failedAt"] != "writing" || r.Body["message"] != c.message {
				t.Fatalf("失敗的回應不符：%v", r)
			}
			if got := written(t, s, "u1"); got != [5]int{} {
				t.Fatalf("留下寫到一半的資料：%v", got)
			}
			p, ok := StateFrom(d).Progress("u1")
			if StateFrom(d).Busy("u1") || !ok || p.CompletedAt == nil || p.Processed != 0 || p.Total != rows {
				t.Fatalf("鎖沒有放開，或進度沒有結果：%+v", p)
			}
			if r := send(t, d, "transactions", "u1", body); r.Status != http.StatusOK || r.Body["imported"] != float64(rows) || r.Body["skipped"] != 0.0 {
				t.Fatalf("重送應該全部成功：%v", r)
			}
			if got := written(t, s, "u1"); got != [5]int{1, 3, 1, rows, rows} {
				t.Fatalf("重送後的資料不符：%v", got)
			}
			if got := testdb.One[string](t, s, "SELECT string_agg(result || metadata, ' ' ORDER BY result) FROM data_operation_audit_log"); got !=
				fmt.Sprintf(`failed{"rows":%d,"failure_stage":"writing","failure_reason":"%s"} success{"rows":%[1]d,"imported":%[1]d,"skipped":0,"errors":0,"warnings":0,"unknown_columns":["tags"]}`, rows, c.message) {
				t.Errorf("稽核不符：%s", got)
			}
		})
	}
}

// 提交時才執行的觸發器失敗，階段是 finalizing，資料一樣不留下。
func TestCommitFailure(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	testdb.Exec(t, s, `CREATE FUNCTION refuse() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'commit refused'; END $$`)
	testdb.Exec(t, s, `CREATE CONSTRAINT TRIGGER refuse AFTER INSERT ON transactions DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION refuse()`)
	r := send(t, newDeps(s), "transactions", "u1", twoRows)
	if r.Status != http.StatusInternalServerError || r.Body["failedAt"] != "finalizing" || r.Body["message"] != "commit refused" {
		t.Errorf("回應不符：%v", r)
	}
	if got := written(t, s, "u1"); got != [5]int{} {
		t.Errorf("留下資料：%v", got)
	}
}

// 遇到死結會整段重跑，第一次的計數與自動建立的名稱不能重複計算。
func TestDeadlockRetryStartsOver(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	testdb.Exec(t, s, "CREATE SEQUENCE attempts")
	testdb.Exec(t, s, `CREATE FUNCTION deadlock_once() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
		IF nextval('attempts') = 1 THEN RAISE EXCEPTION 'deadlock' USING ERRCODE = '40P01'; END IF; RETURN NEW; END $$`)
	testdb.Exec(t, s, `CREATE TRIGGER deadlock_once AFTER INSERT ON transactions FOR EACH ROW WHEN (NEW.note = '乙') EXECUTE FUNCTION deadlock_once()`)
	r := send(t, newDeps(s), "transactions", "u1", strings.Replace(twoRows, `]}`, `,{"note":"壞列"}]}`, 1))
	created, _ := r.Body["created"].(map[string]any)
	if r.Status != http.StatusOK || r.Body["imported"] != 2.0 || r.Body["skipped"] != 1.0 || text(created) != `{"accounts":["新帳戶"],"categories":["新分類"]}` {
		t.Errorf("重跑後的結果不符：%v", r)
	}
	if got := written(t, s, "u1"); got != [5]int{1, 1, 1, 2, 2} {
		t.Errorf("重跑後的資料不符：%v", got)
	}
}

// 使用者中途離開，匯入仍會做完，鎖也會放開。
func TestClientLeavesDuringImport(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	d := newDeps(s)
	hold, err := s.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	if err := store.LockOwner(t.Context(), hold, "transactions", "u1"); err != nil {
		t.Fatal(err)
	}
	ctx, leave := context.WithCancel(t.Context())
	done := make(chan struct{})
	go func() {
		defer close(done)
		sendContext(ctx, t, d, "transactions", "u1", twoRows)
	}()
	waitUntil(t, "匯入在等資料庫的鎖", func() bool {
		return testdb.One[int](t, s, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'") > 0
	})
	if p, ok := StateFrom(d).Progress("u1"); !ok || p.CompletedAt != nil || p.Phase != PhaseValidating {
		t.Errorf("進行中的進度不符：%+v", p)
	}
	leave()
	if err := hold.Rollback(t.Context()); err != nil {
		t.Fatal(err)
	}
	<-done
	if got := written(t, s, "u1"); got != [5]int{1, 1, 1, 2, 2} {
		t.Errorf("匯入沒有做完：%v", got)
	}
	if p, ok := StateFrom(d).Progress("u1"); StateFrom(d).Busy("u1") || !ok || p.CompletedAt == nil || p.Processed != 2 {
		t.Errorf("鎖沒有放開，或進度沒有結果：%+v", p)
	}
}

func TestPanicReleasesLock(t *testing.T) {
	d := newDeps(testdb.New(t))
	h := handlers{d}.importRows("import_accounts", PhaseValidating, func(context.Context, pgx.Tx, *job) (result, error) { panic("壞掉") })
	func() {
		defer func() { _ = recover() }()
		r := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/", strings.NewReader(`{"rows":[1]}`))
		_, _ = h(r, auth.Identity{OwnerID: "u1", ActorID: "u1"})
	}()
	if p, ok := StateFrom(d).Progress("u1"); StateFrom(d).Busy("u1") || !ok || p.CompletedAt == nil {
		t.Errorf("程式出錯後鎖沒有放開，或進度沒有結果：%+v", p)
	}
}

// 非資料庫回報的錯誤可能帶有連線位置，不能出現在回應裡。
func TestFailureMessageHidesDetails(t *testing.T) {
	for _, err := range []error{
		errors.New("dial db.internal:5432"), context.DeadlineExceeded, fmt.Errorf("%w: user=secret", store.ErrUnavailable),
	} {
		if m := failureMessage(err); strings.Contains(m, "secret") || strings.Contains(m, "internal") || !strings.HasSuffix(m, "請稍後再試") {
			t.Errorf("%v 的訊息是 %q", err, m)
		}
	}
}

func TestProgressEndpoint(t *testing.T) {
	s := testdb.New(t)
	d := newDeps(s)
	get := func(id auth.Identity) string {
		resp, err := handlers{d}.progress(nil, id)
		if err != nil || resp.Status != http.StatusOK {
			t.Fatal(resp, err)
		}
		return string(resp.Body)
	}
	member := auth.Identity{OwnerID: "u1", ActorID: "member"}
	if got := get(member); got != `{"active":false}` {
		t.Error(got)
	}
	d.Now = func() time.Time { return time.UnixMilli(1000) }
	other := newDeps(s)
	other.Now = d.Now
	d = other
	run, _ := StateFrom(d).Begin("u1", 3)
	defer run.Close()
	if got := get(member); got != `{"active":true,"processed":0,"total":3,"phase":"parsing","startedAt":1000,"completedAt":null}` {
		t.Error(got)
	}
	run.Finish(3, 3, PhaseFinalizing)
	if got := get(member); got != `{"active":true,"processed":3,"total":3,"phase":"finalizing","startedAt":1000,"completedAt":1000}` {
		t.Error(got)
	}
	if got := get(auth.Identity{OwnerID: "member", ActorID: "member"}); got != `{"active":false}` {
		t.Error("看到別人的進度：", got)
	}
}

// IMP-01 的量：1 萬列一次匯入，再整份重送。
func TestLargeImport(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	d := newDeps(s)
	body := `{"autoCreate":true,` + repeat(10000, func(i int) string {
		return fmt.Sprintf(`{"date":"2026-02-%02d","type":"%s","amount":"%d.%02d","category":"分類%d","account":"帳戶%d","tags":"a|b%d"}`,
			i%28+1, []string{"支出", "收入", "轉出", "轉入"}[i%4], i/100+1, i%100, i%50, i%5, i%7)
	})[1:]
	start := time.Now()
	r := send(t, d, "transactions", "u1", body)
	t.Logf("1 萬列用了 %s", time.Since(start))
	imported := r.Body["imported"].(float64)
	if r.Status != http.StatusOK || imported+r.Body["skipped"].(float64) != 10000 || len(r.Body["errors"].([]any)) != 0 {
		t.Fatalf("匯入結果不符：%d %v %v", r.Status, imported, r.Body["skipped"])
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM transactions"); n != int(imported) {
		t.Errorf("回報 %v 筆，實際 %d 筆", imported, n)
	}
	if r := send(t, d, "transactions", "u1", body); r.Body["imported"] != 0.0 || r.Body["skipped"] != 10000.0 {
		t.Errorf("重複匯入應全部略過：%v %v", r.Body["imported"], r.Body["skipped"])
	}
}

// 提交時的發票配對改用固定的查詢計畫後，結果仍要相同：日期與金額都只對到一筆才配對。
func TestImportMatchesInvoices(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u1")
	testdb.Exec(t, s, `INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, allocation_method)
		SELECT id, 'u1', id, date, date, '11502', '商店', '1', total, 'proportional' FROM (VALUES
			('一筆', '2026-02-01', 100), ('兩筆同額', '2026-02-02', 200), ('金額不同', '2026-02-03', 300), ('日期不同', '2026-02-04', 400)) v(id, date, total)`)
	rows := []string{}
	for _, row := range [][2]string{{"2026-02-01", "100"}, {"2026-02-02", "200"}, {"2026-02-02", "200"}, {"2026-02-03", "301"}, {"2026-02-05", "400"}} {
		rows = append(rows, fmt.Sprintf(`{"date":"%s","type":"支出","amount":"%s","category":"餐飲","account":"現金","note":"%d"}`, row[0], row[1], len(rows)))
	}
	r := send(t, newDeps(s), "transactions", "u1", `{"autoCreate":true,"rows":[`+strings.Join(rows, ",")+`]}`)
	if r.Status != http.StatusOK || r.Body["imported"] != 5.0 {
		t.Fatalf("匯入結果不符：%d %v", r.Status, r.Body)
	}
	got := testdb.One[string](t, s, `SELECT string_agg(i.id || t.date || t.amount, ',') FROM expense_invoices i JOIN transactions t ON t.id = i.transaction_id`)
	if got != "一筆2026-02-01100" {
		t.Errorf("配對到 %q", got)
	}
}
