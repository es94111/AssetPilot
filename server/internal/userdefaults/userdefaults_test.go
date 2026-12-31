package userdefaults

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/noderef"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// nodeDefaults 讓現行 Node 程式在同一個測試庫執行 createDefaultsForUser 或 backfillDefaultsForUser。
func nodeDefaults(t *testing.T, s *store.Store, action, userID string) string {
	t.Helper()
	ctx, cancel := context.WithTimeout(t.Context(), time.Minute)
	defer cancel()
	cmd := noderef.Command(t, ctx, "user-defaults.mjs", action, userID)
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "NODE_ENV=test", "TZ=Asia/Taipei", "DATABASE_URL=" + s.Pool.Config().ConnString(),
		"ENV_PATH=" + filepath.Join(t.TempDir(), ".env"), "JWT_SECRET=synthetic-only", "API_TOKEN_ENCRYPTION_KEY=synthetic-only",
	}
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	out, err := cmd.Output()
	if err != nil {
		t.Fatalf("Node 無法建立預設資料：%v\n%s", err, stderr.String())
	}
	lines := strings.Split(strings.TrimSpace(string(out)), "\n")
	return lines[len(lines)-1]
}

// rows 讀出一個使用者的所有預設資料，每一欄都轉成文字。識別碼改成父分類名稱，才能互相比較。
func rows(t *testing.T, s *store.Store, userID string) []string {
	t.Helper()
	var out []string
	for _, query := range []string{
		`SELECT 'categories ' || (to_jsonb(c) - 'id' - 'user_id' - 'parent_id')::text || ' 父分類 ' ||
			CASE WHEN COALESCE(c.parent_id, '') = '' THEN '無' ELSE COALESCE((SELECT p.type || p.name FROM categories p WHERE p.id = c.parent_id AND p.user_id = c.user_id), '已刪除') END
			FROM categories c WHERE user_id = $1 ORDER BY sort_order, name`,
		`SELECT 'accounts ' || (to_jsonb(x) - 'id' - 'user_id')::text FROM accounts x WHERE user_id = $1`,
		`SELECT 'user_settings ' || (to_jsonb(x) - 'user_id')::text FROM user_settings x WHERE user_id = $1`,
		`SELECT 'exchange_rate_settings ' || (to_jsonb(x) - 'user_id')::text FROM exchange_rate_settings x WHERE user_id = $1`,
		`SELECT 'stock_settings ' || (to_jsonb(x) - 'user_id')::text FROM stock_settings x WHERE user_id = $1`,
	} {
		found, err := s.Pool.Query(t.Context(), query, userID)
		if err != nil {
			t.Fatal(err)
		}
		list, err := pgx.CollectRows(found, pgx.RowTo[string])
		if err != nil {
			t.Fatal(err)
		}
		out = append(out, list...)
	}
	return out
}

func compare(t *testing.T, got, want []string) {
	t.Helper()
	if len(got) != len(want) {
		t.Errorf("Go 有 %d 列，Node 有 %d 列", len(got), len(want))
	}
	for i := range min(len(got), len(want)) {
		if got[i] != want[i] {
			t.Fatalf("第 %d 列不同\nGo   %s\nNode %s", i, got[i], want[i])
		}
	}
}

func inTx(t *testing.T, s *store.Store, fn func(pgx.Tx) error) {
	t.Helper()
	if err := s.InTx(t.Context(), fn); err != nil {
		t.Fatal(err)
	}
}

func TestCreateMatchesNode(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "go-user")
	testdb.User(t, s, "node-user")
	nodeDefaults(t, s, "create", "node-user")

	taipei, err := time.LoadLocation("Asia/Taipei")
	if err != nil {
		t.Fatal(err)
	}
	// 用 Node 寫入的時刻，時間欄位才能直接比較。
	now := time.UnixMilli(testdb.One[int64](t, s, "SELECT updated_at FROM accounts WHERE user_id = 'node-user'")).In(taipei)
	inTx(t, s, func(tx pgx.Tx) error { return Create(t.Context(), tx, "go-user", now) })

	want := rows(t, s, "node-user")
	if len(want) != 69 {
		t.Fatalf("Node 應建立 65 個分類加 4 列設定，得到 %d 列", len(want))
	}
	compare(t, rows(t, s, "go-user"), want)
	// 沒有指定排序的查詢會照寫入順序回傳，這個順序也要相同。
	if !testdb.One[bool](t, s, "SELECT array_agg(sort_order ORDER BY ctid) = array_agg(sort_order ORDER BY sort_order) FROM categories WHERE user_id = 'go-user'") {
		t.Error("分類沒有依 sort_order 的順序寫入")
	}
	if n := testdb.One[int](t, s, "SELECT count(DISTINCT id) FROM categories WHERE user_id = 'go-user' AND id ~ '^[0-9a-f]{12}4[0-9a-f]{3}[89ab][0-9a-f]{15}$'"); n != 65 {
		t.Errorf("只有 %d 個分類的識別碼格式正確且不重複", n)
	}
}

// 任何一句失敗時整個交易還原，不會留下一半的預設資料。
func TestCreateRollsBack(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	stop := fmt.Errorf("模擬後續步驟失敗")
	if err := s.InTx(t.Context(), func(tx pgx.Tx) error {
		if err := Create(t.Context(), tx, "u", time.UnixMilli(0)); err != nil {
			return err
		}
		return stop
	}); err != stop { //nolint:errorlint // 必須是原本的錯誤
		t.Fatal(err)
	}
	if got := rows(t, s, "u"); len(got) != 0 {
		t.Errorf("還原後仍有 %d 列", len(got))
	}
}

func TestBackfillMatchesNode(t *testing.T) {
	for name, setup := range map[string][]string{
		"empty":    {},
		"complete": nil,
		"deleted": {
			"DELETE FROM categories WHERE user_id = $1 AND name IN ('餐飲', '早餐', '午餐', '加油', '薪資', '其他')",
			"INSERT INTO deleted_defaults (user_id, default_key) VALUES ($1, 'expense:餐飲'), ($1, 'expense:交通:加油'), ($1, 'income:薪資:月薪')",
		},
		"renamed": {
			"UPDATE categories SET name = '自訂', sort_order = 900 WHERE user_id = $1 AND name = '購物'",
			"UPDATE categories SET parent_id = NULL WHERE user_id = $1 AND name = '投資'",
			"UPDATE categories SET type = 'income' WHERE user_id = $1 AND name = '學費'",
		},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			// 各用自己的資料庫。Node 的 initDB 同時在同一個庫執行會因更新結構而衝突。
			s := testdb.New(t)
			users := []string{"go-" + name, "node-" + name}
			for _, id := range users {
				testdb.User(t, s, id)
				if name != "empty" {
					inTx(t, s, func(tx pgx.Tx) error { return Create(t.Context(), tx, id, time.UnixMilli(1)) })
				}
				for _, sql := range setup {
					testdb.Exec(t, s, sql, id)
				}
			}
			want := nodeDefaults(t, s, "backfill", users[1])
			var inserted int
			inTx(t, s, func(tx pgx.Tx) (err error) { inserted, err = Backfill(t.Context(), tx, users[0]); return err })
			if fmt.Sprint(inserted) != want {
				t.Errorf("Go 補回 %d 筆，Node 補回 %s 筆", inserted, want)
			}
			compare(t, rows(t, s, users[0]), rows(t, s, users[1]))
			inTx(t, s, func(tx pgx.Tx) (err error) { inserted, err = Backfill(t.Context(), tx, users[0]); return err })
			if inserted != 0 {
				t.Errorf("再執行一次仍補回 %d 筆", inserted)
			}
		})
	}
}

// 20 個請求同時補回預設分類。不上鎖的對照組必須出現重複，才證明這個測試有效。
func TestBackfillConcurrent(t *testing.T) {
	for name, fn := range map[string]func(context.Context, pgx.Tx, string) (int, error){
		"unlocked": func(ctx context.Context, tx pgx.Tx, id string) (int, error) {
			if err := pause(ctx, tx, id); err != nil {
				return 0, err
			}
			return backfill(ctx, tx, id)
		},
		"locked": Backfill,
	} {
		t.Run(name, func(t *testing.T) {
			s := testdb.NewSize(t, testdb.Workers)
			testdb.User(t, s, "u")
			testdb.Warm(t, s, testdb.Workers)
			counts := make([]int, testdb.Workers)
			testdb.Together(testdb.Workers, func(i int) {
				if err := s.InTx(t.Context(), func(tx pgx.Tx) (err error) {
					if counts[i], err = fn(t.Context(), tx, "u"); err != nil {
						return err
					}
					_, err = tx.Exec(t.Context(), "SELECT pg_sleep(0.02)") // 寫入後晚一點才提交
					return err
				}); err != nil {
					t.Error(err)
				}
			})
			total := testdb.One[int](t, s, "SELECT count(*) FROM categories WHERE user_id = 'u'")
			if name == "locked" && (total != 65 || slices.Max(counts) != 65) {
				t.Errorf("上鎖後應只有一個請求寫入 65 筆，實際共 %d 筆", total)
			}
			if name == "unlocked" && total <= 65 {
				t.Errorf("對照組沒有重現重複寫入，只有 %d 筆", total)
			}
		})
	}
}

func pause(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, "SELECT count(*), pg_sleep(0.02) FROM categories WHERE user_id = $1", id)
	return err
}

func TestTodayUsesGivenZone(t *testing.T) {
	now := time.Date(2026, 12, 31, 16, 30, 0, 0, time.UTC)
	if got := Today(now); got != "2026-12-31" {
		t.Errorf("UTC 日期 = %s", got)
	}
	if got := Today(now.In(time.FixedZone("", 8*3600))); got != "2027-01-01" {
		t.Errorf("台北日期 = %s", got)
	}
}

// 共用帳本的預設分類：顏色都是現有的分類色，每個父分類底下都有子分類（記帳只能選子分類），名稱不重複。
func TestSharedCategoriesFitTheDesign(t *testing.T) {
	raw, err := os.ReadFile("../../../shared/design/tokens.json")
	if err != nil {
		t.Fatal(err)
	}
	var tokens struct {
		Color map[string]struct {
			Light string `json:"light"`
		} `json:"color"`
	}
	if err := json.Unmarshal(raw, &tokens); err != nil {
		t.Fatal(err)
	}
	allowed, total := map[string]bool{"#64748b": true}, 0 // 「其他」沿用個人帳本的灰色
	for i := 1; i <= 10; i++ {
		allowed[strings.ToLower(tokens.Color[fmt.Sprintf("cat%d", i)].Light)] = true
	}
	for _, group := range sharedCategories {
		seen := map[string]bool{}
		for _, parent := range group.parents {
			if len(parent.children) == 0 || !allowed[parent.color] || seen[parent.name] {
				t.Errorf("%s %s：子分類 %d 個，顏色 %s，重複 %v", group.kind, parent.name, len(parent.children), parent.color, seen[parent.name])
			}
			seen[parent.name] = true
			total += 1 + len(parent.children)
		}
	}
	if total != 58 {
		t.Errorf("共 %d 個。改動數量時，testdata/parity/intended.mjs 的 settleReadyLedgers 也要改", total)
	}
}

// v8.5.0 以前的共用帳本是空的，按「恢復預設」得到的是個人那一組。之後再按，也只能補那一組。
func TestBackfillKeepsTheSameSet(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	testdb.User(t, s, "u")
	owner := func(id string) string { return store.LedgerOwnerPrefix + id }
	for _, id := range []string{"old", "new", "empty"} {
		testdb.Exec(t, s, "INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared) VALUES ($1, 'x', 'u', $2, 1)", id, owner(id))
	}
	do := func(fn func(tx pgx.Tx) error) {
		t.Helper()
		if err := s.InTx(t.Context(), fn); err != nil {
			t.Fatal(err)
		}
	}
	old := newBatch(owner("old"), 0) // 照以前的程式補一次
	for _, group := range defaultCategories {
		for _, parent := range group.parents {
			id := old.add(group.kind, "", parent.category)
			for _, child := range parent.children {
				old.add(group.kind, id, child)
			}
		}
	}
	do(func(tx pgx.Tx) error { return dbq.New(tx).UserdefaultsInsertCategories(t.Context(), old.rows) })
	do(func(tx pgx.Tx) error { return CreateLedger(t.Context(), tx, owner("new"), time.Now()) })
	for ledger, c := range map[string]struct {
		removed string // 使用者後來刪掉的，沒有記在 deleted_defaults
		total   int
	}{"old": {"教育", 65}, "new": {"家人", 58}, "empty": {"", 58}} {
		testdb.Exec(t, s, "DELETE FROM categories WHERE user_id = $1 AND (name = $2 OR parent_id IN (SELECT id FROM categories WHERE user_id = $1 AND name = $2))", owner(ledger), c.removed)
		do(func(tx pgx.Tx) error { _, err := Backfill(t.Context(), tx, owner(ledger)); return err })
		if n := testdb.One[int](t, s, "SELECT count(*) FROM categories WHERE user_id = $1", owner(ledger)); n != c.total {
			t.Errorf("%s 補回後有 %d 個，應為 %d 個", ledger, n, c.total)
		}
	}
}
