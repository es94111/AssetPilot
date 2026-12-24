package tags_test

import (
	"errors"
	"fmt"
	"net/http"
	"reflect"
	"slices"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/tags"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func inTx[T any](t *testing.T, s *store.Store, fn func(pgx.Tx) (T, error)) (out T, err error) {
	t.Helper()
	err = s.InTx(t.Context(), func(tx pgx.Tx) error {
		var err error
		out, err = fn(tx)
		return err
	})
	return out, err
}

func wantCode(t *testing.T, err error, status int, code string) {
	t.Helper()
	var e *tags.Error
	if !errors.As(err, &e) || e.Status != status || e.Code != code {
		t.Errorf("得到 %v，應為 %d %s", err, status, code)
	}
}

func names(n int) []string {
	out := make([]string, n)
	for i := range out {
		out[i] = fmt.Sprintf("tag%02d", i)
	}
	return out
}

func TestSetForTransaction(t *testing.T) {
	s, _ := setup(t)
	seedTag(t, s, "u", "a", 1)
	seedTag(t, s, "u", "b", 1)
	seedTag(t, s, "u", "off", 0)
	seedTag(t, s, "other", "x", 1)
	seedTransaction(t, s, "t1", "expense", 1, "2026-01-01")
	seedTransaction(t, s, "move", "transfer_out", 1, "2026-01-01")
	seedTransaction(t, s, "fee", "expense", 1, "2026-01-01")
	testdb.Exec(t, s, "UPDATE transactions SET is_fx_fee = 1 WHERE id = 'fee'")
	link(t, s, "t1", "off", "b")
	set := func(owner, id string, list ...string) ([]string, error) {
		return inTx(t, s, func(tx pgx.Tx) ([]string, error) {
			return tags.SetForTransaction(t.Context(), tx, owner, id, list, 9)
		})
	}
	linked := func() []string {
		ids, err := tags.IDsForTransaction(t.Context(), s.Pool, "u", "t1")
		if err != nil {
			t.Fatal(err)
		}
		slices.Sort(ids)
		return ids
	}
	if got, err := set("u", "t1", "off", " a ", "a", ""); err != nil || !slices.Equal(got, []string{"off", "a"}) || !slices.Equal(linked(), []string{"a", "off"}) {
		t.Errorf("已停用但本來就有的標籤可以保留：%v %v %v", got, err, linked())
	}
	if _, err := set("u", "t1", "a"); err != nil {
		t.Error(err)
	}
	_, err := set("u", "t1", "a", "off")
	wantCode(t, err, 409, "TagDisabled")
	_, err = set("u", "t1", "x")
	wantCode(t, err, 400, "TagNotFound")
	_, err = set("other", "t1", "x")
	wantCode(t, err, 404, "NotFound")
	_, err = set("u", "move", "a")
	wantCode(t, err, 422, "TagUnsupportedType")
	_, err = set("u", "fee", "a")
	wantCode(t, err, 422, "TagUnsupportedType")
	_, err = set("u", "t1", names(21)...)
	wantCode(t, err, 400, "TagLimitExceeded")
	if got := linked(); !slices.Equal(got, []string{"a"}) {
		t.Errorf("失敗後標籤應不變：%v", got)
	}
	if got, err := set("u", "t1"); err != nil || len(got) != 0 || len(linked()) != 0 {
		t.Errorf("空清單應清掉全部標籤：%v %v", got, err)
	}
}

func TestBatchChange(t *testing.T) {
	s, _ := setup(t)
	for _, id := range names(20) {
		seedTag(t, s, "u", id, 1)
	}
	seedTag(t, s, "u", "a", 1)
	seedTag(t, s, "u", "off", 0)
	for _, id := range []string{"t1", "t2", "full"} {
		seedTransaction(t, s, id, "expense", 1, "2026-01-01")
	}
	seedTransaction(t, s, "move", "transfer_in", 1, "2026-01-01")
	link(t, s, "t1", "a", "off")
	link(t, s, "full", names(20)...)
	batch := func(transactions, ids []string, add bool) (tags.BatchResult, error) {
		return inTx(t, s, func(tx pgx.Tx) (tags.BatchResult, error) {
			return tags.BatchChange(t.Context(), tx, "u", transactions, ids, add, 9)
		})
	}
	all := []string{"t2", "move", "full", "t1"}
	got, err := batch(all, []string{"a", "tag00"}, true)
	if err != nil || !reflect.DeepEqual(got, tags.BatchResult{Changed: 3, Skipped: []string{"move", "full"}}) {
		t.Errorf("新增：%+v %v", got, err)
	}
	if got, err = batch(all, []string{"off"}, false); err != nil || !reflect.DeepEqual(got, tags.BatchResult{Changed: 3, Skipped: []string{"move"}}) {
		t.Errorf("移除時計算交易數，也可以移除已停用的標籤：%+v %v", got, err)
	}
	_, err = batch(all, nil, true)
	wantCode(t, err, 400, "ValidationError")
	_, err = batch(all, []string{"off"}, true)
	wantCode(t, err, 409, "TagDisabled")
	_, err = batch([]string{"t1", "none"}, []string{"tag05"}, true)
	wantCode(t, err, 404, "NotFound")
	if n := testdb.One[int](t, s, "SELECT count(*) FROM transaction_tag_links WHERE tag_id = 'tag05'"); n != 1 {
		t.Error("有一筆交易不存在時，全部都不應寫入")
	}

	byTx, err := tags.ForTransactions(t.Context(), s.Pool, "u", []string{"t1", "t2", "move"})
	want := []tags.Tag{{ID: "a", Name: "a", Color: "#112233", IsActive: true}, {ID: "tag00", Name: "tag00", Color: "#112233", IsActive: true}}
	if err != nil || len(byTx) != 2 || !reflect.DeepEqual(byTx["t1"], want) || !reflect.DeepEqual(byTx["t2"], want) {
		t.Errorf("%+v %v", byTx, err)
	}
	if _, err := inTx(t, s, func(tx pgx.Tx) (int, error) {
		return 0, tags.DeleteLinks(t.Context(), tx, "u", []string{"t1", "full"})
	}); err != nil {
		t.Error(err)
	}
	if left := testdb.One[string](t, s, "SELECT string_agg(DISTINCT transaction_id, ',') FROM transaction_tag_links"); left != "t2" {
		t.Errorf("只應留下 t2 的標籤，得到 %s", left)
	}
}

func TestFilter(t *testing.T) {
	s, _ := setup(t)
	seedTransaction(t, s, "t1", "expense", 1, "2026-01-01")
	seedTransaction(t, s, "t2", "expense", 1, "2026-01-01")
	seedTransaction(t, s, "t3", "expense", 1, "2026-01-01")
	link(t, s, "t1", "a", "b")
	link(t, s, "t2", "a")
	for _, c := range []struct {
		ids  []string
		mode tags.Mode
		want string
	}{{nil, tags.ModeAll, "t1,t2,t3"}, {[]string{"a", "b"}, tags.ModeAny, "t1,t2"}, {[]string{"a", "b"}, tags.ModeAll, "t1"}} {
		sql, args := tags.Filter(c.ids, c.mode, 2)
		got := testdb.One[string](t, s, "SELECT string_agg(t.id, ',' ORDER BY t.id) FROM transactions t WHERE t.user_id = $1"+sql, append([]any{"u"}, args...)...)
		if got != c.want {
			t.Errorf("%v %s 得到 %s，應為 %s", c.ids, c.mode, got, c.want)
		}
	}
}

// 匯入時遇到重複名稱，同一個交易還要能繼續寫。
func TestCreateKeepsTransactionUsable(t *testing.T) {
	s, _ := setup(t)
	if _, err := inTx(t, s, func(tx pgx.Tx) (int, error) {
		if _, err := tags.Create(t.Context(), tx, "u", "Work", "#112233", 1); err != nil {
			return 0, err
		}
		_, err := tags.Create(t.Context(), tx, "u", "WORK", "#112233", 1)
		wantCode(t, err, 409, "TagNameDuplicate")
		found, err := tags.FindByName(t.Context(), tx, "u", "ｗork")
		if err != nil || found == nil || found.Name != "Work" {
			t.Errorf("%+v %v", found, err)
		}
		_, err = tags.Create(t.Context(), tx, "other", "Work", "#112233", 1)
		return 0, err
	}); err != nil {
		t.Fatal(err)
	}
	if found, err := tags.FindByName(t.Context(), s.Pool, "u", "none"); found != nil || err != nil {
		t.Errorf("%+v %v", found, err)
	}
}

// 名稱唯一靠索引。拿掉索引的對照組會存進重複的名稱。
func TestCreateSameNameTogether(t *testing.T) {
	for _, indexed := range []bool{false, true} {
		t.Run(fmt.Sprintf("唯一索引=%v", indexed), func(t *testing.T) {
			s := testdb.NewSize(t, testdb.Workers)
			testdb.User(t, s, "u")
			if !indexed {
				testdb.Exec(t, s, "DROP INDEX idx_transaction_tags_name")
			}
			testdb.SlowWrites(t, s, "transaction_tags")
			testdb.Warm(t, s, testdb.Workers)
			a := testapi.New(t, s, tags.Register)
			got := testdb.Statuses(testdb.Contend(t, s, a, func(int) *http.Request {
				return a.Request("u", "POST", "/api/tags", `{"name":"Work"}`)
			}))
			saved := testdb.One[int](t, s, "SELECT count(*) FROM transaction_tags")
			if got[201] != saved || got[201]+got[409] != testdb.Workers || indexed != (saved == 1) {
				t.Errorf("回應 %v，存了 %d 筆", got, saved)
			}
		})
	}
}

// 改名時同時搶同一個名稱，只有一個成功，其他回 409 而不是 500。
func TestRenameTogether(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	testdb.User(t, s, "u")
	for _, id := range names(testdb.Workers) {
		seedTag(t, s, "u", id, 1)
	}
	testdb.SlowWrites(t, s, "transaction_tags")
	testdb.Warm(t, s, testdb.Workers)
	a := testapi.New(t, s, tags.Register)
	got := testdb.Statuses(testdb.Contend(t, s, a, func(i int) *http.Request {
		return a.Request("u", "PATCH", "/api/tags/"+names(testdb.Workers)[i], `{"name":"Same"}`)
	}))
	if got[200] != 1 || got[409] != testdb.Workers-1 {
		t.Errorf("回應 %v", got)
	}
}

// addUnlocked 是不鎖資料列的寫法：檢查完才寫入。用來確認下面的測試真的抓得到問題。
func addUnlocked(t *testing.T, tx pgx.Tx, transaction, tag string) error {
	if err := tags.AssertUsable(t.Context(), tx, "u", []string{tag}, true); err != nil {
		return err
	}
	have, err := tags.IDsForTransaction(t.Context(), tx, "u", transaction)
	if err != nil || len(have) >= tags.MaxPerTransaction {
		return err
	}
	return dbq.New(tx).TagsInsertLinks(t.Context(), dbq.TagsInsertLinksParams{TransactionID: transaction, TagIds: []string{tag}, UserID: "u", NowMs: 1})
}

// contendLinks 讓 20 個工作同時進行，兩組各跑一次。不用 InTx，它會重跑死結而看不出問題。
func contendLinks(t *testing.T, prepare func(*store.Store), work func(tx pgx.Tx, i int, locked bool) error, check func(t *testing.T, s *store.Store, locked bool)) {
	for _, locked := range []bool{false, true} {
		t.Run(fmt.Sprintf("上鎖=%v", locked), func(t *testing.T) {
			s := testdb.NewSize(t, testdb.Workers)
			testdb.User(t, s, "u")
			prepare(s)
			testdb.SlowWrites(t, s, "transaction_tag_links", "transaction_tags")
			testdb.Warm(t, s, testdb.Workers)
			testdb.Together(testdb.Workers, func(i int) {
				err := pgx.BeginFunc(t.Context(), s.Pool, func(tx pgx.Tx) error { return work(tx, i, locked) })
				var e *tags.Error
				if err != nil && !errors.As(err, &e) {
					t.Error(err)
				}
			})
			check(t, s, locked)
		})
	}
}

// 刪除標籤和加上標籤同時進行，不能留下指向已刪除標籤的關聯。
func TestDeleteWhileLinking(t *testing.T) {
	ids := names(testdb.Workers / 2)
	contendLinks(t, func(s *store.Store) {
		for _, id := range ids {
			seedTag(t, s, "u", id, 1)
			seedTransaction(t, s, id, "expense", 1, "2026-01-01")
		}
	}, func(tx pgx.Tx, i int, locked bool) error {
		id := ids[i/2]
		if i%2 == 0 {
			_, err := tags.Delete(t.Context(), tx, "u", id)
			return err
		}
		if !locked {
			return addUnlocked(t, tx, id, id)
		}
		_, err := tags.SetForTransaction(t.Context(), tx, "u", id, []string{id, ids[(i/2+1)%len(ids)]}, 1)
		return err
	}, func(t *testing.T, s *store.Store, locked bool) {
		orphans := testdb.One[int](t, s, "SELECT count(*) FROM transaction_tag_links l WHERE NOT EXISTS (SELECT 1 FROM transaction_tags g WHERE g.id = l.tag_id)")
		if locked != (orphans == 0) {
			t.Errorf("有 %d 個關聯指向已刪除的標籤", orphans)
		}
	})
}

// 同時對一筆交易加不同的標籤，不能超過每筆上限。
func TestLimitTogether(t *testing.T) {
	ids := names(testdb.Workers + 15)
	contendLinks(t, func(s *store.Store) {
		for _, id := range ids {
			seedTag(t, s, "u", id, 1)
		}
		seedTransaction(t, s, "t1", "expense", 1, "2026-01-01")
		link(t, s, "t1", ids[testdb.Workers:]...)
	}, func(tx pgx.Tx, i int, locked bool) error {
		if !locked {
			return addUnlocked(t, tx, "t1", ids[i])
		}
		_, err := tags.BatchChange(t.Context(), tx, "u", []string{"t1"}, []string{ids[i]}, true, 1)
		return err
	}, func(t *testing.T, s *store.Store, locked bool) {
		n := testdb.One[int](t, s, "SELECT count(*) FROM transaction_tag_links")
		if locked != (n == tags.MaxPerTransaction) {
			t.Errorf("交易有 %d 個標籤", n)
		}
	})
}
