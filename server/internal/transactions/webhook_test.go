package transactions_test

import (
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/transactions"
)

func (e env) subscribe() {
	e.t.Helper()
	testdb.Exec(e.t, e.s, `INSERT INTO webhook_subscriptions (id, user_id, url, secret_encrypted, events, active, created_at, updated_at)
		VALUES ('s', 'u', 'https://hook.example.test', 'x', 'transaction.created transaction.updated transaction.deleted', 1, 1, 1)`)
}

// events 依序列出寫入的事件，每一則是「類型 內容」。
func (e env) events() []string {
	e.t.Helper()
	rows, err := e.s.Pool.Query(e.t.Context(), "SELECT event_type || ' ' || (payload::jsonb->'data')::text FROM webhook_deliveries ORDER BY created_at, id")
	e.must(err)
	out, err := pgx.CollectRows(rows, pgx.RowTo[string])
	e.must(err)
	return out
}

func (e env) wantEvent(i int, kind, want string) {
	e.t.Helper()
	events := e.events()
	if len(events) != i+1 {
		e.t.Fatalf("有 %d 個事件，應為 %d 個：%v", len(events), i+1, events)
	}
	var got, expected any
	text := events[i][len(kind)+1:]
	if events[i][:len(kind)] != kind || json.Unmarshal([]byte(text), &got) != nil || json.Unmarshal([]byte(want), &expected) != nil || fmt.Sprint(got) != fmt.Sprint(expected) {
		e.t.Errorf("得到 %s，應為 %s %s", events[i], kind, want)
	}
}

func TestEvents(t *testing.T) {
	e := setup(t)
	e.subscribe()
	body := `{"type":"expense","accountId":"card","currency":"USD","amount":10,"fxRate":32,"date":"2026-01-01","note":"海外","clientRef":"` + ref("a") + `"}`
	id := e.create(body).ID
	created := fmt.Sprintf(`{"id":%q,"type":"expense","amount":320,"currency":"USD","date":"2026-01-01","accountId":"card","categoryId":null,"note":"海外"}`, id)
	e.wantEvent(0, "transaction.created", created)
	e.create(body)
	e.wantEvent(0, "transaction.created", created) // 重送不再發出

	e.put(id, `{"type":"income","amount":7,"date":"2026-01-02","categoryId":"salary"}`)
	last := fmt.Sprintf(`{"id":%q,"type":"income","amount":7,"currency":"TWD","date":"2026-01-02","accountId":null,"categoryId":"salary","note":""}`, id)
	e.wantEvent(1, "transaction.updated", last)
	e.Do("u", "PUT", path+"/"+id, `{"type":"income","amount":0,"date":"2026-01-02"}`)
	e.Do("u", "POST", path+"/transfer", `{"fromId":"bank","toId":"cash","amount":5}`)
	e.wantEvent(1, "transaction.updated", last) // 失敗的修改和轉帳都沒有事件
	e.Want("u", "DELETE", path+"/"+id, "", 200, `{"ok":true}`)
	e.wantEvent(2, "transaction.deleted", last)
}

// 批次操作與還原和單筆操作一樣要通知，每一筆選取的交易各一個事件。
func TestBatchEvents(t *testing.T) {
	e := setup(t).batch()
	e.subscribe()
	e.seed("a", "linked_id = 'fee'")
	e.seed("fee", "is_fx_fee = 1, linked_id = 'a'")
	e.seed("b", "ai_created = 1, note_ai_modified = 1, pre_ai_note = '原本'")
	data := func(id, date, note string) string {
		return fmt.Sprintf(`{"id":%q,"type":"expense","amount":10,"currency":"TWD","date":%q,"accountId":"bank","categoryId":"lunch","note":%q}`, id, date, note)
	}
	// 每次操作之後檢查並清空，同一批的順序不固定。
	want := func(kind string, items ...string) {
		t.Helper()
		got := e.events()
		testdb.Exec(t, e.s, "DELETE FROM webhook_deliveries")
		if len(got) != len(items) {
			t.Fatalf("有 %d 個事件，應為 %d 個：%v", len(got), len(items), got)
		}
		for _, item := range items {
			normal := func(text string) string {
				var v any
				if err := json.Unmarshal([]byte(text), &v); err != nil {
					t.Fatal(err)
				}
				return fmt.Sprint(v)
			}
			if !slices.ContainsFunc(got, func(event string) bool {
				name, payload, _ := strings.Cut(event, " ")
				return name == kind && normal(payload) == normal(item)
			}) {
				t.Errorf("沒有 %s %s：%v", kind, item, got)
			}
		}
	}
	e.Do("u", "POST", path+"/batch-update", `{"ids":["a","b"],"patch":{"date":"2026-02-03"}}`)
	want("transaction.updated", data("a", "2026-02-03", "備註"), data("b", "2026-02-03", "備註"))
	version := testdb.One[int64](t, e.s, "SELECT updated_at FROM transactions WHERE id = 'b'")
	if w := e.Do("u", "POST", path+"/b/restore-ai-note", fmt.Sprintf(`{"expectedUpdatedAt":%d}`, version)); w.Code != 200 {
		t.Fatal(w.Code, w.Body)
	}
	want("transaction.updated", data("b", "2026-02-03", "原本"))
	e.Do("u", "POST", path+"/batch-delete", `{"ids":["a","none"]}`)
	want("")
	e.Do("u", "POST", path+"/batch-delete", `{"ids":["a"]}`)
	want("transaction.deleted", data("a", "2026-02-03", "備註"))
	if w := e.Do("u", "POST", path+"/b/restore-ai-created", ""); w.Code != 200 {
		t.Fatal(w.Code, w.Body)
	}
	want("transaction.deleted", data("b", "2026-02-03", "原本"))
}

// 事件和交易在同一個資料庫交易裡，其中一個失敗就兩個都不留下。
func TestEventRollsBackWithTransaction(t *testing.T) {
	e := setup(t)
	e.subscribe()
	id := e.create(`{"type":"expense","amount":10}`).ID
	failure := fmt.Errorf("呼叫端失敗")
	if err := e.inTx(func(tx pgx.Tx) error {
		if _, err := transactions.Delete(t.Context(), tx, e.d, transactions.DeleteInput{OwnerID: "u", TxID: id}); err != nil {
			return err
		}
		return failure
	}); !errors.Is(err, failure) {
		t.Fatal(err)
	}
	if len(e.events()) != 1 || e.count("true") != 1 {
		t.Error("還原後不應留下刪除事件")
	}
	testdb.Exec(t, e.s, "ALTER TABLE webhook_deliveries ADD CONSTRAINT test_only CHECK (event_type = 'transaction.created')")
	if w := e.Do("u", "DELETE", path+"/"+id, ""); w.Code != 500 || e.count("true") != 1 {
		t.Errorf("事件寫不進去時交易也要保留：%d", w.Code)
	}
}

// 公開 API 看不到轉帳與手續費，分類的類型也要相符。
func TestIncomeExpenseOnly(t *testing.T) {
	e := setup(t)
	pair, tx := e.pair(transfer("")), e.insert(expense(""))
	update := func(id string, body map[string]any) (out transactions.Updated, err error) {
		err = e.inTx(func(tx pgx.Tx) (err error) {
			out, err = transactions.Update(t.Context(), tx, e.d, transactions.UpdateInput{OwnerID: "u", TxID: id, Body: body, IncomeExpenseOnly: true})
			return err
		})
		return out, err
	}
	want := func(err error, status int, body string) {
		t.Helper()
		if got := response(t, err); got != fmt.Sprint(status, " ", body) {
			t.Errorf("得到 %s，應為 %d %s", got, status, body)
		}
	}
	for _, id := range []string{pair.Out.ID, *tx.FeeID, "none"} {
		_, err := update(id, nil)
		want(err, 404, `{"error":"找不到交易","code":"NotFound"}`)
		err = e.inTx(func(tx pgx.Tx) error {
			_, err := transactions.Delete(t.Context(), tx, e.d, transactions.DeleteInput{OwnerID: "u", TxID: id, IncomeExpenseOnly: true})
			return err
		})
		want(err, 404, `{"error":"找不到交易","code":"NotFound"}`)
	}
	_, err := update(tx.ID, map[string]any{"date": "2026-01-01", "type": "transfer_in"})
	want(err, 400, validation("type 必須為 income 或 expense", "type"))
	_, err = update(tx.ID, map[string]any{"date": "2026-01-01", "type": "expense", "categoryId": "salary"})
	want(err, 400, validation("分類類型必須與交易類型相同", "categoryId"))
	got, err := update(tx.ID, map[string]any{"date": "2026-01-01", "type": "income", "categoryId": "salary", "amount": 5.5, "excludeFromStats": true})
	e.must(err)
	got.Transaction.UpdatedAt = 0
	if s := got.Transaction; s.ID != tx.ID || s.Amount != 6 || s.OriginalAmount != 5.5 || *s.CategoryID != "salary" || s.AccountID != nil || !s.ExcludeFromStats {
		t.Errorf("%+v", s)
	}
}
