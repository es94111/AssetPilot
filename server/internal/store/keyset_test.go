package store_test

import (
	"context"
	"slices"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type keysetRow struct {
	ID      string
	Rank    int64
	Created int64
}

func rankPages(desc bool, size int) store.Keyset[keysetRow] {
	columns := []string{"rank", "COALESCE(created_at, 0)", "id"}
	return store.Keyset[keysetRow]{
		Columns: columns, OrderBy: columns, Desc: desc, PageSize: size,
		Row:    pgx.RowToStructByPos[keysetRow],
		Cursor: func(r keysetRow) []any { return []any{r.Rank, r.Created, r.ID} },
	}
}

const keysetSQL = "SELECT id, rank, COALESCE(created_at, 0) FROM pages WHERE owner = $1"

// counted 記錄查了幾頁，也確認處理資料時沒有占用連線。
type counted struct {
	*store.Store
	queries int
}

func (c *counted) Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error) {
	c.queries++
	return c.Pool.Query(ctx, sql, args...)
}

func keysetData(t *testing.T) *store.Store {
	t.Helper()
	s := testdb.NewSize(t, 1)
	testdb.Exec(t, s, "CREATE TABLE pages (id text PRIMARY KEY, owner text, rank bigint, created_at bigint)")
	testdb.Exec(t, s, `INSERT INTO pages SELECT lpad(i::text, 5, '0'), 'u', i % 7, CASE WHEN i % 5 > 0 THEN i % 3 END FROM generate_series(1, 2500) i`)
	testdb.Exec(t, s, "INSERT INTO pages VALUES ('other', 'x', 0, 0)")
	return s
}

func TestKeysetPages(t *testing.T) {
	t.Parallel()
	s := keysetData(t)
	for _, c := range []struct {
		order         string
		desc          bool
		size, queries int
	}{
		{"rank, COALESCE(created_at, 0), id", false, 0, 3},
		{"rank DESC, COALESCE(created_at, 0) DESC, id DESC", true, 0, 3},
		{"rank DESC, COALESCE(created_at, 0) DESC, id DESC", true, 500, 6}, // 剛好整除時多查一次空頁
		{"rank, COALESCE(created_at, 0), id", false, 2500, 2},
	} {
		want := testdb.One[[]string](t, s, "SELECT array_agg(id ORDER BY "+c.order+") FROM pages WHERE owner = 'u'")
		db := &counted{Store: s}
		var got []string
		for row, err := range store.KeysetPages(t.Context(), db, keysetSQL, []any{"u"}, rankPages(c.desc, c.size)) {
			if err != nil {
				t.Fatal(err)
			}
			got = append(got, row.ID)
			if len(got) == 10 { // 連線池只有一條連線，被占用就會逾時
				testdb.Exec(t, s, "SELECT 1")
			}
		}
		if !slices.Equal(got, want) || db.queries != c.queries {
			t.Errorf("%s 每頁 %d：讀到 %d 筆、查了 %d 次", c.order, c.size, len(got), db.queries)
		}
	}
}

// 分頁途中在前面插入資料，後面不會重複或漏掉。
func TestKeysetPagesDoNotShift(t *testing.T) {
	t.Parallel()
	s := keysetData(t)
	seen := map[string]bool{}
	for row, err := range store.KeysetPages(t.Context(), s.Pool, keysetSQL, []any{"u"}, rankPages(false, 100)) {
		if err != nil {
			t.Fatal(err)
		}
		if seen[row.ID] {
			t.Fatalf("%s 重複出現", row.ID)
		}
		seen[row.ID] = true
		if len(seen) == 150 {
			testdb.Exec(t, s, "INSERT INTO pages SELECT 'new' || i, 'u', -1, 0 FROM generate_series(1, 50) i")
		}
	}
	if len(seen) != 2500 {
		t.Errorf("讀到 %d 筆", len(seen))
	}
}

func TestKeysetPagesStopAndErrors(t *testing.T) {
	t.Parallel()
	s := keysetData(t)
	db := &counted{Store: s}
	for _, err := range store.KeysetPages(t.Context(), db, keysetSQL, []any{"u"}, rankPages(false, 10)) {
		if err != nil {
			t.Fatal(err)
		}
		break
	}
	if db.queries != 1 {
		t.Errorf("提早停止後仍查了 %d 次", db.queries)
	}
	bad := rankPages(false, 10)
	bad.OrderBy = bad.OrderBy[:1]
	empty := rankPages(false, 10)
	empty.Columns, empty.OrderBy = nil, nil
	for name, page := range map[string]store.Keyset[keysetRow]{"頁數為負": rankPages(false, -1), "欄位數不同": bad, "沒有欄位": empty} {
		db.queries = 0
		var errs []error
		for _, err := range store.KeysetPages(t.Context(), db, keysetSQL, []any{"u"}, page) {
			errs = append(errs, err)
		}
		if len(errs) != 1 || errs[0] == nil || db.queries != 0 {
			t.Errorf("%s 得到 %v，查了 %d 次", name, errs, db.queries)
		}
	}
	var last error
	for _, last = range store.KeysetPages(t.Context(), s.Pool, "SELECT id, rank, 1/0 FROM pages WHERE owner = $1", []any{"u"}, rankPages(false, 10)) {
	}
	if sqlState(last) != "22012" {
		t.Errorf("SQL 錯誤應傳給呼叫端，得到 %v", last)
	}
}
