package accounts

import (
	"context"
	"fmt"
	"net/http"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func contendSite(t *testing.T, s *store.Store) site {
	t.Helper()
	testdb.User(t, s, "jia")
	return siteOn(t, s)
}

// CON-05：同時送出 20 次全額還款，只能成功一次，總還款不能超過欠款。
func TestRepaymentCannotOverpay(t *testing.T) {
	testdb.LockCases(t, []string{"transactions"}, func(t *testing.T, s *store.Store, locked bool) {
		a := contendSite(t, s)
		debts(a)
		got := testdb.Statuses(testdb.Contend(t, s, a.h, func(int) *http.Request {
			return request("jia", "POST", repayPath, `{"fromAccountId":"bank","totalAmount":10000}`)
		}))
		paid := testdb.One[int](t, s, "SELECT COALESCE(SUM(amount), 0)::bigint FROM transactions WHERE type = 'transfer_in'")
		t.Logf("上鎖=%v：%v，共還款 %d", locked, got, paid)
		if locked && (got[200] != 1 || got[400] != testdb.Workers-1 || paid != 10_000 || a.count("credit_card_repayment_summaries") != 1) {
			t.Error("上鎖後應只還款一次")
		}
		if !locked && paid <= 10_000 {
			t.Error("對照組沒有重現超額還款，這個測試抓不到問題")
		}
	})
}

// 同一個 clientRef 同時送出 20 次，每次都成功，但只記一次。金額只還一部分，沒有擋住的話會記很多次。
func TestRepaymentSameRef(t *testing.T) {
	testdb.LockCases(t, []string{"transactions"}, func(t *testing.T, s *store.Store, locked bool) {
		a := contendSite(t, s)
		debts(a)
		responses := testdb.Contend(t, s, a.h, func(int) *http.Request { return request("jia", "POST", repayPath, repayBody(refA, 1000)) })
		got, inserted := testdb.Statuses(responses), 0
		for _, w := range responses {
			if strings.Contains(w.Body.String(), `"inserted":true`) {
				inserted++
			}
		}
		paid := testdb.One[int](t, s, "SELECT COALESCE(SUM(amount), 0)::bigint FROM transactions WHERE type = 'transfer_in'")
		t.Logf("上鎖=%v：%v，新增 %d 次，共還款 %d", locked, got, inserted, paid)
		if inserted != 1 || paid != 1000 { // 沒有鎖時由主鍵擋下，其餘的會失敗，但也不會多記
			t.Error("應該只記一次")
		}
		if locked && got[200] != testdb.Workers {
			t.Error("上鎖後每一次重送都要得到第一次的結果")
		}
		if !locked && got[200] == testdb.Workers {
			t.Error("對照組沒有同時寫入，這個測試抓不到問題")
		}
	})
}

// 20 個裝置拿同一個版本修改，只有第一個成功，其他要看到 409。
func TestUpdateSameVersion(t *testing.T) {
	testdb.LockCases(t, []string{"accounts"}, func(t *testing.T, s *store.Store, locked bool) {
		a := contendSite(t, s)
		a.account("jia", "cash", "現金", 0, "2026-01-01")
		got := testdb.Statuses(testdb.Contend(t, s, a.h, func(i int) *http.Request {
			return request("jia", "PUT", "/api/accounts/cash", fmt.Sprintf(`{"name":"裝置 %d","expectedUpdatedAt":1000}`, i))
		}))
		t.Logf("上鎖=%v：%v", locked, got)
		if locked && (got[200] != 1 || got[409] != testdb.Workers-1) {
			t.Error("上鎖後應只有一次修改成功")
		}
		if !locked && got[200] < 2 {
			t.Error("對照組沒有重現互相覆蓋，這個測試抓不到問題")
		}
	})
}

// holdDeletes 讓刪除帳戶的人都數完帳戶、停在刪除前，等 n 個人到齊才一起放行。
func holdDeletes(t *testing.T, s *store.Store, n int) {
	t.Helper()
	testdb.Exec(t, s, `CREATE FUNCTION hold_delete() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN PERFORM pg_advisory_xact_lock_shared(515151); RETURN OLD; END'`)
	testdb.Exec(t, s, "CREATE TRIGGER hold_delete BEFORE DELETE ON accounts FOR EACH ROW EXECUTE FUNCTION hold_delete()")
	gate, err := pgx.ConnectConfig(t.Context(), s.Pool.Config().ConnConfig.Copy()) // 不占用連線池，請求才全部拿得到連線
	if err != nil {
		t.Fatal(err)
	}
	if _, err := gate.Exec(t.Context(), "SELECT pg_advisory_lock(515151)"); err != nil {
		t.Fatal(err)
	}
	released := make(chan struct{})
	t.Cleanup(func() { <-released })
	go func() {
		defer close(released)
		defer func() { _ = gate.Close(context.WithoutCancel(t.Context())) }() // 結束連線就會放行
		for range 6000 {
			var waiting int
			err := gate.QueryRow(t.Context(), `SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND objid = 515151 AND NOT granted
				AND database = (SELECT oid FROM pg_database WHERE datname = current_database())`).Scan(&waiting)
			if err != nil || waiting >= n {
				return
			}
			time.Sleep(5 * time.Millisecond)
		}
	}()
}

// 20 個帳戶同時各自刪除，最後一定留下一個。
func TestDeleteKeepsOneAccount(t *testing.T) {
	testdb.LockCases(t, []string{"accounts"}, func(t *testing.T, s *store.Store, locked bool) {
		a := contendSite(t, s)
		for i := range testdb.Workers {
			a.account("jia", fmt.Sprint("a", i), "現金", 0, "2026-01-01")
		}
		if !locked {
			holdDeletes(t, s, testdb.Workers)
		}
		got := testdb.Statuses(testdb.Contend(t, s, a.h, func(i int) *http.Request {
			return request("jia", "DELETE", fmt.Sprint("/api/accounts/a", i), "")
		}))
		left := a.count("accounts")
		t.Logf("上鎖=%v：%v，剩下 %d 個帳戶", locked, got, left)
		if locked && (left != 1 || got[200] != testdb.Workers-1 || got[400] != 1) {
			t.Error("上鎖後應留下一個帳戶")
		}
		if !locked && left != 0 {
			t.Error("對照組沒有重現帳戶全部被刪除，這個測試抓不到問題")
		}
	})
}

// 重複按下刪除，只有一次成功。刪除只有一句 SQL，資料庫本身就會排隊，所以沒有不上鎖的對照組。
func TestDeletePlanOnce(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	a := contendSite(t, s)
	testdb.Exec(t, s, `INSERT INTO repayment_plans (id, user_id, name, principal, periods, start_date, created_at, updated_at) VALUES ('p', 'jia', '貸款', 100, 2, '2026-01-01', 1, 1)`)
	testdb.Warm(t, s, testdb.Workers)
	got := testdb.Statuses(testdb.Contend(t, s, a.h, func(int) *http.Request { return request("jia", "DELETE", plansPath+"/p", "") }))
	if got[200] != 1 || got[404] != testdb.Workers-1 {
		t.Errorf("得到 %v，應只有一次成功", got)
	}
}

// write 模擬其他功能寫入交易或股票：依規定先上鎖，確認帳戶的狀態，再寫入。
func write(s *store.Store, domain, check, insert string) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		status := http.StatusCreated
		err := s.InTx(r.Context(), func(tx pgx.Tx) error {
			if err := lock(r.Context(), tx, "jia", domain); err != nil {
				return err
			}
			var ok bool
			if err := tx.QueryRow(r.Context(), "SELECT EXISTS (SELECT FROM accounts WHERE id = 'target' AND "+check+")").Scan(&ok); err != nil {
				return err
			}
			if !ok {
				status = http.StatusConflict
				return nil
			}
			_, err := tx.Exec(r.Context(), insert, r.URL.Query().Get("id"))
			return err
		})
		if err != nil {
			status = http.StatusInternalServerError
		}
		w.WriteHeader(status)
	})
}

// holdInserts 讓寫入 table 的人在「查完帳戶、還沒寫入」時停住，直到帳戶真的被改掉或刪除，
// 或是有人在等鎖（代表有上鎖，再等也不會有變化）。這樣不管電腦多忙，對照組每次都會出錯。
//
// 回傳的函式會等到第一個人停住，修改帳戶的請求要先呼叫它才開始。
func holdInserts(t *testing.T, s *store.Store, table string) func() {
	t.Helper()
	const locks = "SELECT FROM pg_locks WHERE locktype = 'advisory' AND database = (SELECT oid FROM pg_database WHERE datname = current_database())"
	testdb.Exec(t, s, `CREATE FUNCTION hold_insert() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
		PERFORM pg_advisory_xact_lock_shared(424242);
		FOR i IN 1..3000 LOOP
			EXIT WHEN NOT EXISTS (SELECT FROM accounts WHERE id = 'target' AND updated_at = 1000) OR EXISTS (`+locks+` AND NOT granted);
			PERFORM pg_sleep(0.01);
		END LOOP;
		PERFORM pg_sleep(0.03);
		RETURN NEW;
	END $$`)
	testdb.Exec(t, s, "CREATE TRIGGER hold_insert BEFORE INSERT ON "+table+" FOR EACH ROW EXECUTE FUNCTION hold_insert()")
	return sync.OnceFunc(func() {
		for range 6000 { // 條件成立就結束，上限只在電腦非常忙的時候有差
			var held bool
			if err := s.Pool.QueryRow(t.Context(), "SELECT EXISTS ("+locks+" AND objid = 424242)").Scan(&held); err != nil || held {
				return
			}
			time.Sleep(5 * time.Millisecond)
		}
	})
}

// 修改或刪除帳戶的同時，有人正在寫入交易、股票或信用卡。broken 是不該存在的資料。
func TestChangeWhileInUse(t *testing.T) {
	const entry = "INSERT INTO transactions (id, user_id, type, amount, date, account_id) VALUES ($1, 'jia', 'income', 1, '2026-08-01', 'target')"
	const trade = `INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, date, day_trade, account_id)
		VALUES ($1, 'jia', 'jia-stock', 'buy', 1000, 10, '2026-08-01', 1, 'target')`
	const orphans = " t WHERE NOT EXISTS (SELECT FROM accounts a WHERE a.id = t."
	for _, c := range []struct {
		name, table, method, body string
		writer                    func(s *store.Store) http.Handler // nil 代表用新增信用卡的 API
		broken                    string
	}{
		{
			"改幣別與新增交易", "transactions", "PUT", `{"currency":"USD"}`,
			func(s *store.Store) http.Handler { return write(s, "transactions", "currency = 'TWD'", entry) },
			"transactions JOIN accounts a ON a.id = account_id WHERE a.currency = 'USD'",
		},
		{
			"改類型與新增當沖", "stock_transactions", "PUT", `{"category":"bank"}`,
			func(s *store.Store) http.Handler { return write(s, "stocks", "category = 'securities'", trade) },
			"stock_transactions JOIN accounts a ON a.id = account_id WHERE a.category = 'bank'",
		},
		{
			"刪除帳戶與新增交易", "transactions", "DELETE", "",
			func(s *store.Store) http.Handler { return write(s, "transactions", "true", entry) },
			"transactions" + orphans + "account_id)",
		},
		{
			"刪除帳戶與新增當沖", "stock_transactions", "DELETE", "",
			func(s *store.Store) http.Handler { return write(s, "stocks", "true", trade) },
			"stock_transactions" + orphans + "account_id)",
		},
		{"刪除銀行與新增信用卡", "accounts", "DELETE", "", nil, "accounts" + orphans + "linked_bank_id) AND linked_bank_id <> ''"},
	} {
		t.Run(c.name, func(t *testing.T) {
			testdb.LockCases(t, nil, func(t *testing.T, s *store.Store, locked bool) {
				a := contendSite(t, s)
				kind := "證券帳戶"
				if c.writer == nil {
					kind = "銀行"
				}
				a.account("jia", "target", kind, 0, "2026-01-01")
				a.account("jia", "spare", "現金", 0, "2026-01-01")
				testdb.Exec(t, s, "INSERT INTO stocks (id, user_id, symbol, name) VALUES ('jia-stock', 'jia', '2330', '台積電')")
				changing := holdInserts(t, s, c.table)
				mux := http.NewServeMux()
				mux.Handle("/", a.h)
				mux.HandleFunc(c.method+" /", func(w http.ResponseWriter, r *http.Request) {
					changing()
					a.h.ServeHTTP(w, r)
				})
				if c.writer != nil {
					mux.Handle("POST /write", c.writer(s))
				}
				got := testdb.Statuses(testdb.Contend(t, s, mux, func(i int) *http.Request {
					switch {
					// 刪除銀行會一併清掉卡片的連結。送出好幾個刪除時，較晚的會把矛盾的資料清乾淨，
					// 對照組就看不到錯誤，所以新增信用卡時只送一個刪除。
					case i == 0, i%2 == 0 && c.writer != nil:
						return request("jia", c.method, "/api/accounts/target", c.body)
					case c.writer == nil:
						return request("jia", "POST", "/api/accounts", `{"name":"卡","category":"credit_card","linkedBankId":"target"}`)
					}
					return request("jia", "POST", fmt.Sprint("/write?id=w", i), "")
				}))
				broken := a.count(c.broken)
				t.Logf("上鎖=%v：%v，%d 筆資料矛盾", locked, got, broken)
				if locked && (broken != 0 || got[500] != 0) {
					t.Error("上鎖後不能出現矛盾的資料")
				}
				if !locked && broken == 0 {
					t.Error("對照組沒有重現矛盾，這個測試抓不到問題")
				}
			})
		})
	}
}
