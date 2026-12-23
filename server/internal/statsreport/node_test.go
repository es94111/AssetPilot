package statsreport_test

import (
	"bytes"
	"encoding/json"
	"fmt"
	"math/rand/v2"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/statsreport"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// seed 放入 20 位使用者的帳戶、分類、交易和股票。固定亂數，每次相同。
// 每筆金額都不同，排序才不會有同分的情況。
func seed(t *testing.T, db *store.Store) (owners []string) {
	t.Helper()
	// nosemgrep: go.lang.security.audit.crypto.math_random.math-random-used -- 只產生測試資料
	r := rand.New(rand.NewPCG(38, 1))
	pick := func(list ...any) any { return list[r.IntN(len(list))] }
	day := func() string {
		return time.UnixMilli(start).UTC().AddDate(0, 0, 1-r.IntN(80)).Format(time.DateOnly)
	}
	serial := 0
	next := func() float64 { serial++; return float64(r.IntN(100000)) + float64(serial)/1000 }
	for u := range 20 {
		owner := fmt.Sprintf("o%02d", u)
		owners = append(owners, owner)
		testdb.User(t, db, owner)
		if u == 0 {
			continue // 完全沒有資料
		}
		if u%2 == 1 { // 其他人用內建的預設匯率
			testdb.Exec(t, db, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ($1, 'USD', '31.1234', 1, 1)", owner)
		}
		id := func(kind string, n int) string { return fmt.Sprintf("%s-%s%d", owner, kind, n) }
		for n := range 5 {
			testdb.Exec(t, db, "INSERT INTO accounts (id, user_id, name, initial_balance, currency, exclude_from_total) VALUES ($1, $2, $1, $3, $4, $5)",
				id("a", n), owner, pick(0, -120.55, 98765.4321, nil), pick("TWD", "TWD", "USD", "", nil), pick(0, 0, 1, nil))
			testdb.Exec(t, db, "INSERT INTO categories (id, user_id, name, type, color, parent_id) VALUES ($1, $2, $3, 'expense', $4, $5)",
				id("c", n), owner, fmt.Sprintf("分類<%d>", n), pick("#ff8800", "red", nil), pick("", id("c", r.IntN(n+1))))
		}
		for n := range 60 {
			testdb.Exec(t, db, `INSERT INTO transactions (id, user_id, type, amount, date, category_id, account_id, note, exclude_from_stats, created_at, currency, original_amount)
				VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)`, id("t", n), owner, pick("income", "expense", "expense", "transfer_out", "transfer_in"), next(), day(),
				pick(id("c", r.IntN(5)), id("c", r.IntN(5)), "", nil, "deleted"), pick(id("a", r.IntN(5)), id("a", r.IntN(5)), nil, "deleted"),
				pick("午餐 & <b>", "", nil), pick(0, 0, 0, 1, nil), serial, pick("TWD", "USD", "", nil), pick(0, nil, 12.34))
		}
		for n := range 3 {
			testdb.Exec(t, db, "INSERT INTO stocks (id, user_id, symbol, name, current_price, market) VALUES ($1, $2, $1, $1, $3, $4)", id("s", n), owner, pick(0, 587.5, 33.333, nil), pick("TW", "US"))
			for k := range 6 {
				testdb.Exec(t, db, `INSERT INTO stock_transactions (id, user_id, stock_id, type, shares, price, fee, tax, date, created_at) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
					id(fmt.Sprintf("x%d", n), k), owner, id("s", n), pick("buy", "buy", "sell"), pick(1, 10.5, 1000), next()/1000, pick(20, 0, nil), pick(3, nil), day(), pick(1, 2, nil))
			}
		}
	}
	return owners
}

type order struct {
	Owner    string `json:"owner"`
	Freq     string `json:"freq"`
	Timezone string `json:"timezone"`
}

// Node 和 Go 讀同一個資料庫，同一位使用者的信必須逐字相同。
func TestQueriesMatchNode(t *testing.T) {
	db := testdb.New(t)
	users(t, db)
	s := open(t, db, nil)
	var orders []order
	for i, owner := range seed(t, db) {
		for _, freq := range []string{"daily", "weekly", "monthly"} {
			orders = append(orders, order{owner, freq, []string{"Asia/Taipei", "America/Los_Angeles", "Pacific/Kiritimati"}[i%3]})
		}
	}
	input, err := json.Marshal(struct {
		Now     int64   `json:"now"`
		Letters []order `json:"letters"`
	}{start, orders})
	if err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	result := filepath.Join(dir, "out.json")
	cmd := exec.CommandContext(t.Context(), "node", "--experimental-transform-types", "--import", "./tests/setup/register.mjs", "server/testdata/stats-reference.mjs", result)
	cmd.Dir = "../../.."
	cmd.Stdin = bytes.NewReader(input)
	cmd.Env = []string{"PATH=" + os.Getenv("PATH"), "TZ=UTC", "ENV_PATH=" + filepath.Join(dir, ".env"), "DATABASE_URL=" + db.Pool.Config().ConnString(),
		"ASSETPILOT_GO_JOBS=recurring,invoice-match,stock-recurring,stock-price,webhook,push,audit-prune,reports,restic,keyring"}
	if output, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("Node 執行失敗：%v\n%s", err, output)
	}
	b, err := os.ReadFile(result)
	if err != nil {
		t.Fatal(err)
	}
	var want []struct {
		Subject string `json:"subject"`
		HTML    string `json:"html"`
	}
	if err := json.Unmarshal(b, &want); err != nil || len(want) != len(orders) {
		t.Fatalf("Node 只回了 %d 封（%v）", len(want), err)
	}
	different := map[string]bool{}
	for i, o := range orders {
		got, err := s.service().Build(t.Context(), o.Owner, o.Freq, o.Timezone, "王小明", "a@example.test", time.UnixMilli(start))
		if err != nil {
			t.Fatal(err)
		}
		if got != (statsreport.Email{Subject: want[i].Subject, HTML: want[i].HTML}) {
			at := 0
			for at < min(len(got.HTML), len(want[i].HTML)) && got.HTML[at] == want[i].HTML[at] {
				at++
			}
			from := max(0, at-200)
			t.Errorf("%+v 從第 %d 個位元組開始不同\nGo   %q\nNode %q", o, at, got.HTML[from:min(len(got.HTML), at+80)], want[i].HTML[from:min(len(want[i].HTML), at+80)])
		}
		different[got.HTML] = true
	}
	if len(different) < len(orders)-2 {
		t.Errorf("%d 封裡只有 %d 種內容，測試資料沒有發揮作用", len(orders), len(different))
	}
}
