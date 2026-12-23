package smartassist

import (
	"bytes"
	"context"
	"encoding/json/v2"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 同一天有好幾筆時，最新一筆是哪筆、同分的組合誰先誰後，都看 PostgreSQL 送出的順序。
// 讓 Node 和 Go 讀同一個測試庫，確認兩邊的查詢拿到相同的順序。
func TestSameDatabaseAsNode(t *testing.T) {
	t.Parallel()
	s := testdb.New(t)
	var owners []string
	for i := range 40 {
		owners = append(owners, fmt.Sprintf("owner-%02d", i))
	}
	testdb.Exec(t, s, `INSERT INTO categories (id, user_id, name, type, parent_id)
		SELECT md5(o || c), o, c, 'expense', CASE c WHEN '餐飲' THEN '' ELSE md5(o || '餐飲') END
		  FROM unnest($1::text[]) o, unnest(ARRAY['餐飲', '早餐', '午餐', '咖啡', '房租']) c`, owners)
	testdb.Exec(t, s, `INSERT INTO accounts (id, user_id, name) SELECT md5(o || a), o, '帳戶 ' || a FROM unnest($1::text[]) o, unnest(ARRAY['1', '2']) a`, owners)
	// 每人 8 組週期，最近一期同一天記兩筆，金額、分類與日期都大量重複。寫入的先後打散。
	testdb.Exec(t, s, `INSERT INTO transactions (id, user_id, type, amount, twd_amount, original_amount, currency, fx_rate, date, category_id, account_id, note)
		SELECT md5(o || r || n || twice), o, 'expense', amount, amount * (r % 2), amount / 31.25, CASE r % 4 WHEN 0 THEN 'USD' ELSE 'TWD' END, '31.25',
		       to_char(CASE WHEN r % 3 = 0 THEN DATE '2026-12-20' - n * 7 ELSE DATE '2026-12-05' - n * INTERVAL '1 month' END, 'YYYY-MM-DD'),
		       md5(o || (ARRAY['早餐', '午餐', '咖啡', '房租'])[1 + h % 4]), md5(o || (1 + h / 4 % 2)),
		       (ARRAY['早餐 蛋餅', '早餐 豆漿', '午餐', '咖啡', ''])[1 + (h + twice) % 5]
		  FROM unnest($1::text[]) o, generate_series(1, 8) r, generate_series(0, 9) n, generate_series(0, 1) twice,
		       LATERAL (SELECT abs(hashtext(o || r)) AS h) x, LATERAL (SELECT 500 * (1 + h / 8 % 2) AS amount) y
		 WHERE n = 0 OR twice = 0
		 ORDER BY md5(o || r || n || twice || 'x')`, owners)
	testdb.Exec(t, s, `ANALYZE transactions`)

	now := time.Date(2026, 12, 21, 7, 0, 0, 0, time.UTC) // 洛杉磯還是 12 月 20 日
	ctx, cancel := context.WithTimeout(t.Context(), 6*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, "node", append([]string{"--experimental-transform-types", "--import", "./tests/setup/register.mjs",
		"server/testdata/smart-assist.mjs", fmt.Sprint(now.UnixMilli()), "早餐"}, owners...)...)
	cmd.Dir = "../../.." // Node 從目前目錄尋找 lib/pgSyncWorker.cjs，找不到時會一直等待
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "NODE_ENV=test", "TZ=UTC", "DATABASE_URL=" + s.Pool.Config().ConnString(),
		"ENV_PATH=" + filepath.Join(t.TempDir(), ".env"), "JWT_SECRET=synthetic-only", "API_TOKEN_ENCRYPTION_KEY=synthetic-only",
	}
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	raw, err := cmd.Output()
	if err != nil {
		t.Fatalf("Node 無法計算建議：%v\n%s", err, stderr.String())
	}
	lines := strings.Split(strings.TrimSpace(string(raw)), "\n")
	var want []struct {
		Recurring  []RecurringSuggestion `json:"recurring"`
		Categories []categorySuggestion  `json:"categories"`
	}
	if err := json.Unmarshal([]byte(lines[len(lines)-1]), &want); err != nil || len(want) != len(owners) {
		t.Fatalf("看不懂 Node 的結果：%v", err)
	}
	several := 0
	for i, owner := range owners {
		recurring, err := RecurringSuggestions(t.Context(), s.Pool, owner, "America/Los_Angeles", now)
		if err != nil {
			t.Fatal(err)
		}
		categories, err := categorySuggestions(t.Context(), s.Pool, owner, "America/Los_Angeles", now, "expense", "早餐")
		if err != nil {
			t.Fatal(err)
		}
		if !same(recurring, want[i].Recurring) {
			t.Errorf("%s 的固定收支建議\nGo   %+v\nNode %+v", owner, recurring, want[i].Recurring)
		}
		if !same(categories, want[i].Categories) {
			t.Errorf("%s 的分類建議\nGo   %+v\nNode %+v", owner, categories, want[i].Categories)
		}
		if len(recurring) > 1 && len(categories) > 1 {
			several++
		}
	}
	if several < 10 {
		t.Errorf("只有 %d 人同時有多個建議，看不出順序", several)
	}
}

// same 把 nil 和空清單視為相同，兩者的 JSON 都是 []。
func same[T any](a, b []T) bool { return len(a) == 0 && len(b) == 0 || reflect.DeepEqual(a, b) }
