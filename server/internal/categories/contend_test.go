package categories_test

import (
	"context"
	"errors"
	"net/http"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/categories"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestCreateSameNameTogether(t *testing.T) {
	testdb.LockCases(t, []string{"categories"}, func(t *testing.T, s *store.Store, locked bool) {
		testdb.User(t, s, "u")
		a := testapi.New(t, s, categories.Register)
		got := testdb.Statuses(testdb.Contend(t, s, a, func(int) *http.Request {
			return a.Request("u", "POST", "/api/categories", `{"name":"餐飲","type":"expense","color":"#123456"}`)
		}))
		saved := testdb.One[int](t, s, "SELECT count(*) FROM categories")
		if got[200] != saved || got[200]+got[400] != testdb.Workers {
			t.Fatalf("回應 %v 和資料庫的 %d 筆不符", got, saved)
		}
		if locked != (saved == 1) {
			t.Errorf("上鎖=%v 時存了 %d 筆同名分類", locked, saved)
		}
	})
}

func TestRestoreDefaultsTogether(t *testing.T) {
	testdb.LockCases(t, []string{"categories"}, func(t *testing.T, s *store.Store, locked bool) {
		testdb.User(t, s, "u")
		a := testapi.New(t, s, categories.Register)
		responses := testdb.Contend(t, s, a, func(int) *http.Request {
			return a.Request("u", "POST", "/api/categories/restore-defaults", "")
		})
		restored := 0
		for _, w := range responses {
			restored += testapi.Read[struct{ Restored int }](t, w, 200).Restored
		}
		repeated := testdb.One[int](t, s, `SELECT count(*) FROM (SELECT 1 FROM categories WHERE parent_id = '' GROUP BY type, name HAVING count(*) > 1) x`)
		if saved := testdb.One[int](t, s, "SELECT count(*) FROM categories"); restored != saved {
			t.Errorf("回報補回 %d 筆，實際 %d 筆", restored, saved)
		}
		if locked != (repeated == 0) {
			t.Errorf("上鎖=%v 時有 %d 個重複的父分類", locked, repeated)
		}
	})
}

// addExpense 是新增交易的最小流程：鎖住交易、確認分類還在，再寫入。
func addExpense(ctx context.Context, tx pgx.Tx, category string) error {
	if err := store.LockOwner(ctx, tx, "transactions", "u"); err != nil {
		return err
	}
	if _, err := categories.Get(ctx, tx, "u", category); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `INSERT INTO transactions (id, user_id, type, amount, currency, twd_amount, date, category_id)
		VALUES ($1, 'u', 'expense', 100, 'TWD', 100, '2026-12-01', $2)`, ids.New(), category)
	return err
}

// 刪除分類和新增交易同時進行，不能留下指向已刪除分類的交易。
func TestDeleteWhileAddingTransactions(t *testing.T) {
	testdb.LockCases(t, []string{"categories", "transactions"}, func(t *testing.T, s *store.Store, locked bool) {
		testdb.User(t, s, "u")
		for i := range testdb.Workers / 2 {
			seed(t, s, string(rune('a'+i)), string(rune('a'+i)), "expense", "", i)
		}
		testdb.Together(testdb.Workers, func(i int) {
			category := string(rune('a' + i/2))
			err := s.InTx(t.Context(), func(tx pgx.Tx) error {
				if i%2 == 0 {
					return addExpense(t.Context(), tx, category)
				}
				_, err := categories.Delete(t.Context(), tx, "u", category)
				return err
			})
			var reject *httpapi.RejectError
			if err != nil && !errors.As(err, &reject) {
				t.Error(err)
			}
		})
		orphans := testdb.One[int](t, s, "SELECT count(*) FROM transactions t WHERE NOT EXISTS (SELECT 1 FROM categories c WHERE c.id = t.category_id)")
		if locked != (orphans == 0) {
			t.Errorf("上鎖=%v 時有 %d 筆交易的分類已被刪除", locked, orphans)
		}
	})
}

// 修改交易會在結束時由觸發器取得發票鎖，和修改、刪除分類的順序必須一致。
// 這裡不用 InTx，它會重跑死結而看不出問題。
func TestNoDeadlockWithTransactionEdits(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	testdb.User(t, s, "u")
	for _, id := range []string{"a", "b", "c"} {
		seed(t, s, id, id, "expense", "", 1)
	}
	seed(t, s, "d", "d", "expense", "c", 1)
	for _, id := range []string{"t1", "t2", "t3"} {
		addTransaction(t, s, id, "a")
	}
	testdb.SlowWrites(t, s, "categories", "transactions", "expense_invoice_items")
	testdb.Warm(t, s, testdb.Workers)
	testdb.Together(testdb.Workers, func(i int) {
		ctx := t.Context()
		err := pgx.BeginFunc(ctx, s.Pool, func(tx pgx.Tx) error {
			switch i % 4 {
			case 0: // 一次修改好幾筆交易
				if err := store.LockOwner(ctx, tx, "transactions", "u"); err != nil {
					return err
				}
				if _, err := tx.Exec(ctx, "SELECT 1 FROM transactions WHERE user_id = 'u' ORDER BY id FOR UPDATE"); err != nil {
					return err
				}
				_, err := tx.Exec(ctx, "UPDATE transactions SET amount = $1, category_id = 'b' WHERE user_id = 'u'", 100+i)
				return err
			case 1: // Node 過渡期只鎖資料列
				_, err := tx.Exec(ctx, "UPDATE transactions SET amount = $1 WHERE id = 't2'", 200+i)
				return err
			case 2:
				kind := []string{"income", "expense"}[i/4%2]
				_, err := categories.Update(ctx, tx, "u", "b", jsin.Body{"name": "b", "type": kind, "color": "#123456"}, false)
				return err
			default:
				_, err := categories.Delete(ctx, tx, "u", []string{"a", "b", "c"}[i%3])
				return err
			}
		})
		var reject *httpapi.RejectError
		if err != nil && !errors.As(err, &reject) {
			t.Errorf("第 %d 個工作失敗：%v", i, err)
		}
	})
}

func TestPartialUpdate(t *testing.T) {
	s, _ := setup(t)
	seed(t, s, "food", "餐飲", "expense", "", 1)
	seed(t, s, "lunch", "午餐", "expense", "food", 2)
	update := func(body jsin.Body) (c categories.Category, err error) {
		err = s.InTx(t.Context(), func(tx pgx.Tx) error {
			c, err = categories.Update(t.Context(), tx, "u", "lunch", body, true)
			return err
		})
		return c, err
	}
	c, err := update(jsin.Body{"name": "中餐"})
	if err != nil || c.Name != "中餐" || c.Color != "#112233" || c.ParentID == nil || *c.ParentID != "food" {
		t.Errorf("沒有提供的欄位應維持原值：%+v %v", c, err)
	}
	if c, err = update(jsin.Body{"parentId": nil}); err != nil || c.ParentID != nil {
		t.Errorf("parentId 是 null 時應變成父分類：%+v %v", c, err)
	}
	if _, err = update(jsin.Body{"color": nil}); err == nil {
		t.Error("color 是 null 時應拒絕")
	}
	list, err := categories.List(t.Context(), s.Pool, "u")
	if err != nil || len(list) != 2 || list[0].ID != "food" || list[1].Name != "中餐" {
		t.Errorf("%+v %v", list, err)
	}
}
