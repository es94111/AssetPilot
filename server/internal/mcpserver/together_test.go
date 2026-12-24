package mcpserver

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/ledger"
	"github.com/es94111/AssetPilot/server/internal/mcpauth"
	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/transactions"
)

// crowd 準備 20 個同時的請求，另外兩條連線給 testdb.Held 使用。
func crowd(t *testing.T, locks bool) *site {
	t.Helper()
	db := testdb.NewSize(t, testdb.Workers+2)
	s := setup(t, db)
	seed(s)
	if !locks {
		testdb.DisableLocks(t, db)
	}
	testdb.Warm(t, db, testdb.Workers+2)
	return s
}

// CON-04：同一個冪等鍵同時送出 20 次，只能新增一筆，而且 20 個回應相同。
func TestSameKeyTogether(t *testing.T) {
	for name, c := range map[string]struct {
		args obj
		rows string // 只應出現一組
		want int
	}{
		"create_transaction":           {obj{"type": "expense", "amount": 77, "accountId": "bank", "date": "2020-01-01", "idempotencyKey": "k"}, "transactions WHERE date = '2020-01-01'", 1},
		"create_credit_card_repayment": {obj{"fromAccountId": "bank", "totalAmount": 100, "date": "2020-01-01", "idempotencyKey": "k"}, "transactions WHERE date = '2020-01-01'", 4},
	} {
		send := func(s *site) {
			texts := make([]string, testdb.Workers)
			testdb.Held(s.t, s.db, "transactions", func(i int) {
				w := httptest.NewRecorder()
				s.ServeHTTP(w, request(http.MethodPost, callBody(name, c.args), headers("u")))
				texts[i] = w.Body.String()
			})
			for i, text := range texts {
				if text != texts[0] {
					s.t.Errorf("第 %d 個回應不同\n%s\n%s", i, text, texts[0])
				}
			}
			if n := s.count(c.rows); n != c.want {
				s.t.Errorf("新增了 %d 筆交易，應為 %d 筆：%s", n, c.want, texts[0])
			}
			if n := s.count("mcp_transaction_idempotency"); n != 1 {
				s.t.Errorf("有 %d 筆冪等紀錄", n)
			}
			if n := s.count("data_operation_audit_log"); n != 1 {
				s.t.Errorf("有 %d 筆稽核", n)
			}
		}
		t.Run(name, func(t *testing.T) { send(crowd(t, true)) })
		// 過渡期 Node 不拿鎖，只剩唯一索引擋著。撞到的那一個要整筆還原。
		t.Run(name+"/只靠唯一索引", func(t *testing.T) { send(crowd(t, false)) })
	}
	// 對照組照 Node 的順序：先查冪等鍵、新增交易、最後才寫冪等鍵，三件事各自提交。
	t.Run("不上鎖的對照組", func(t *testing.T) {
		s := crowd(t, true)
		ctx := t.Context()
		q := dbq.New(s.db.Pool)
		testdb.Held(t, s.db, "transactions", func(i int) {
			key := dbq.MCPStoredResponseParams{CredentialID: "cred-u", LedgerID: "personal:u", IdempotencyKey: "k"}
			if _, err := q.MCPStoredResponse(ctx, key); err == nil {
				return
			}
			id := ""
			err := s.db.InTx(ctx, func(tx pgx.Tx) error {
				created, err := transactions.InsertIncomeExpense(ctx, tx, 1, transactions.IncomeExpenseInput{
					OwnerID: "u", Type: "income", TWD: 77, Currency: "TWD", OriginalAmount: 77, FXRate: "1", Date: "2020-01-01", AccountID: "bank",
				})
				id = created.ID
				return err
			})
			if err != nil {
				t.Error(err)
			}
			if _, err := q.MCPStoreResponse(ctx, dbq.MCPStoreResponseParams{
				ID: fmt.Sprint(i), CredentialID: "cred-u", LedgerID: "personal:u", UserID: "u", IdempotencyKey: "k", TransactionID: id, ResponseJson: "{}", ExpiresAt: 1 << 50,
			}); err != nil {
				t.Error(err)
			}
		})
		if n := s.count("transactions WHERE date = '2020-01-01'"); n < 2 {
			t.Errorf("對照組只新增 %d 筆，這個測試抓不到問題", n)
		}
	})
}

// 冪等鍵在檢查之後才被另一個程式寫入時，這裡的新增要還原，改用對方的結果。
func TestKeyTakenWhileWriting(t *testing.T) {
	s := setup(t, testdb.New(t))
	seed(s)
	c := &caller{s.d, &mcpauth.Credential{ID: "cred-u", UserID: "u", AllowCreate: true}}
	ran := 0
	data, _, replayed, err := c.once(t.Context(), ledger.Scope{LedgerID: "personal:u", OwnerID: "u"}, "k", transactions.Lock, func(tx pgx.Tx) (receipt, error) {
		ran++
		_, err := tx.Exec(t.Context(), "UPDATE transactions SET note = '不該留下' WHERE id = 'tx01'")
		s.exec(`INSERT INTO mcp_transaction_idempotency (id, credential_id, ledger_id, user_id, idempotency_key, transaction_id, response_json, created_at, expires_at)
			VALUES ('x', 'cred-u', 'personal:u', 'u', 'k', 't', '{"id":"node"}', 1, $1)`, int64(1)<<50)
		return receipt{data: obj{"id": "go"}, id: "go"}, err
	})
	text, _ := encode(data)
	if err != nil || !replayed || ran != 1 || text != `{"id":"node"}` {
		t.Errorf("得到 %s replayed=%v ran=%d %v", text, replayed, ran, err)
	}
	if s.count("transactions WHERE note = '不該留下'") != 0 {
		t.Error("撞到冪等鍵的寫入沒有還原")
	}
}

// CON-05：同一張信用卡同時各繳全額 20 次，只能成功一次，欠款不會變成負數。
func TestPayInFullTogether(t *testing.T) {
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locked), func(t *testing.T) {
			s := crowd(t, locked)
			s.exec("UPDATE accounts SET initial_balance = 0 WHERE id = 'card2'") // 只留一張有欠款的卡，欠 6,003 元
			body := callBody("create_credit_card_repayment", obj{"fromAccountId": "bank", "totalAmount": 6003})
			responses := make([]*httptest.ResponseRecorder, testdb.Workers)
			testdb.Held(t, s.db, "transactions", func(i int) {
				responses[i] = httptest.NewRecorder()
				s.ServeHTTP(responses[i], request(http.MethodPost, body, headers("u")))
			})
			succeeded := 0
			for _, w := range responses {
				text, failed := result(t, w)
				if !failed {
					succeeded++
				} else if text != "此付款帳戶目前沒有可還款的信用卡" {
					t.Errorf("失敗的原因是 %s", text)
				}
			}
			paid := testdb.One[float64](t, s.db, "SELECT COALESCE(SUM(amount), 0) FROM transactions WHERE type = 'transfer_in' AND account_id = 'card1'")
			if !locked {
				if succeeded < 2 || paid <= 6003 {
					t.Errorf("對照組成功 %d 次、還了 %v 元，這個測試抓不到問題", succeeded, paid)
				}
				return
			}
			if succeeded != 1 || paid != 6003 {
				t.Errorf("成功 %d 次、還了 %v 元，應為 1 次 6003 元", succeeded, paid)
			}
			if summaries, audits := s.count("credit_card_repayment_summaries"), s.count("data_operation_audit_log"); summaries != 1 || audits != 1 {
				t.Errorf("有 %d 筆還款摘要、%d 筆稽核，應各 1 筆", summaries, audits)
			}
		})
	}
}

// 同時修改同一筆備註時，保存的舊備註要是被蓋掉的那一個，使用者才能還原到前一版。
func TestNotesTogether(t *testing.T) {
	kept := func(s *site) string { return s.text("SELECT pre_ai_note FROM transactions WHERE id = 'tx01'") }
	t.Run("上鎖", func(t *testing.T) {
		s := crowd(t, true)
		original := s.text("SELECT note FROM transactions WHERE id = 'tx01'")
		testdb.Held(t, s.db, "transactions", func(i int) {
			w := httptest.NewRecorder()
			s.ServeHTTP(w, request(http.MethodPost, callBody("update_transaction_note", obj{"transactionId": "tx01", "note": fmt.Sprint("第", i)}), headers("u")))
			if text, failed := result(t, w); failed {
				t.Error(text)
			}
		})
		if got := kept(s); got == original {
			t.Error("保存的是最早的備註，不是被蓋掉的那一個")
		}
	})
	t.Run("先讀再寫的對照組", func(t *testing.T) {
		s := crowd(t, true)
		original := s.text("SELECT note FROM transactions WHERE id = 'tx01'")
		testdb.Held(t, s.db, "transactions", func(i int) {
			old := s.text("SELECT note FROM transactions WHERE id = 'tx01'")
			s.exec("UPDATE transactions SET note = $1, pre_ai_note = $2 WHERE id = 'tx01'", fmt.Sprint("第", i), old)
		})
		if kept(s) != original {
			t.Error("對照組沒有出錯，這個測試抓不到問題")
		}
	})
}
