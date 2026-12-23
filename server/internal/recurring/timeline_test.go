package recurring_test

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"math/rand/v2"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/recurring"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// bill 是一筆固定收支應有的狀態，不使用正式程式的排程。
type bill struct {
	id, frequency, start, last string
	paused                     bool
	posted, log                []string
	undo                       [2]string // 改錯的內容要改回的週期與起始日
}

func dateOf(day string) time.Time { at, _ := time.Parse(time.DateOnly, day); return at }
func dayOf(at time.Time) string   { return at.Format(time.DateOnly) }

// next 從起始日逐期列舉，取第一個「所在期間在 last 之後」的日子。
func (b *bill) next() string {
	from := dateOf(b.start)
	if b.last == "" {
		return b.start
	}
	prev := dateOf(b.last)
	inMonth := func(months int) time.Time { // 沒有那一天的月份用月底
		first := time.Date(from.Year(), from.Month()+time.Month(months), 1, 0, 0, 0, 0, time.UTC)
		return first.AddDate(0, 0, min(from.Day(), first.AddDate(0, 1, -1).Day())-1)
	}
	monday := func(at time.Time) time.Time { return at.AddDate(0, 0, -(int(at.Weekday())+6)%7) }
	for k := 0; ; k++ {
		day, later := from, false
		switch b.frequency {
		case "daily":
			day = from.AddDate(0, 0, k)
			later = day.After(prev)
		case "weekly":
			day = from.AddDate(0, 0, 7*k)
			later = monday(day).After(monday(prev))
		case "monthly":
			day = inMonth(k)
			later = day.Format("200601") > prev.Format("200601")
		case "yearly":
			day = inMonth(12 * k)
			later = day.Year() > prev.Year()
		}
		if later {
			return dayOf(day)
		}
	}
}

// change 隨機修改一次。回傳要送出的請求。
func (b *bill) change(r *rand.Rand, today string) (method, path, body string) {
	pick := func(list ...string) string { return list[r.IntN(len(list))] }
	edit := func(frequency, start string) (string, string, string) {
		b.frequency, b.start = frequency, start
		b.log = append(b.log, today+" 改成 "+frequency+" "+start)
		return "PUT", "", fmt.Sprintf(`{"type":"expense","amount":70,"frequency":%q,"startDate":%q}`, frequency, start)
	}
	if b.undo[0] != "" {
		v := b.undo
		b.undo = [2]string{}
		return edit(v[0], v[1])
	}
	switch r.IntN(14) {
	case 0, 1: // 暫停或恢復。恢復時今天以前的都跳過
		b.paused = !b.paused
		b.log = append(b.log, today+map[bool]string{true: " 暫停", false: " 恢復"}[b.paused])
		for !b.paused && b.next() < today {
			b.last = b.next()
		}
		return "PATCH", "/toggle", ""
	case 2: // 改起始日
		return edit(b.frequency, dayOf(dateOf(today).AddDate(0, 0, r.IntN(60)-30)))
	case 3:
		return edit(b.frequency, dayOf(dateOf(b.start).AddDate(0, 0, r.IntN(9)-4)))
	case 4: // 改週期
		return edit(pick("daily", "weekly", "monthly", "yearly"), b.start)
	case 5, 6: // 改錯，下一次再改回來
		b.undo = [2]string{b.frequency, b.start}
		return edit(pick("weekly", "monthly", "yearly"), pick(b.start, b.start, dayOf(dateOf(today).AddDate(1, 0, 0))))
	}
	return "", "", ""
}

// 固定收支走過 2026 年：隨機修改、改錯再改回來、暫停、恢復，中間隨機停機最多 60 天。
// 每一期都要剛好入帳一次：不重複、不漏記，暫停期間不補。
func TestBillsOverTime(t *testing.T) {
	const count = 80 // 寫這個測試時用 150 筆，6,077 次入帳都相同
	type request struct {
		User   string `json:"user"`
		Method string `json:"method"`
		Path   string `json:"path"`
		Body   string `json:"body"`
		Now    int64  `json:"now"`
	}
	r := rand.New(rand.NewPCG(2026, 12))
	stores := map[string]*store.Store{"Go": testdb.New(t), "Node": testdb.New(t)}
	var bills []*bill
	for i := range count {
		b := &bill{id: fmt.Sprintf("b%03d", i), frequency: []string{"daily", "weekly", "monthly", "monthly", "yearly"}[r.IntN(5)]}
		b.start = []string{"2025-12-31", "2025-10-31", "2025-11-29", dayOf(dateOf("2025-11-22").AddDate(0, 0, r.IntN(60)))}[r.IntN(4)]
		bills = append(bills, b)
	}
	for _, s := range stores {
		testdb.User(t, s, "u")
		for i, b := range bills {
			testdb.Exec(t, s, `INSERT INTO recurring (id, user_id, type, amount, frequency, start_date, is_active, created_at, updated_at) VALUES ($1, 'u', 'expense', 70, $2, $3, 1, $4, 1)`, b.id, b.frequency, b.start, i)
		}
	}
	var requests []request
	for now := dateOf("2026-01-08"); now.Year() == 2026; now = now.AddDate(0, 0, []int{1, 3, 10, 25, 60}[r.IntN(5)]) {
		at, today := now.Add(4*time.Hour).UnixMilli(), dayOf(now)
		for _, b := range bills {
			for range 1 + r.IntN(2) { // 有時同一天就改回來
				if method, path, body := b.change(r, today); method != "" {
					requests = append(requests, request{"u", method, api + "/" + b.id + path, body, at})
				}
			}
			for !b.paused && b.next() <= today {
				b.last = b.next()
				b.posted = append(b.posted, b.last)
			}
		}
		requests = append(requests, request{"u", "POST", api + "/process", "", at})
	}

	var clock time.Time
	site := testapi.New(t, stores["Go"], func(rt *httpapi.Router, d *core.Deps) {
		d.Now = func() time.Time { return clock }
		recurring.Register(rt, d, nil)
	})
	for _, q := range requests {
		clock = time.UnixMilli(q.Now)
		if got := site.Do(q.User, q.Method, q.Path, q.Body); got.Code != 200 {
			t.Fatalf("Go %+v：%d %s", q, got.Code, got.Body)
		}
	}
	in, err := json.Marshal(map[string]any{"now": requests[0].Now, "market": "", "requests": requests})
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, "node", "--experimental-transform-types", "--import", "./tests/setup/register.mjs", "server/testdata/stock-routes.mjs")
	cmd.Dir = "../../.."
	cmd.Env = []string{
		"PATH=" + os.Getenv("PATH"), "NODE_ENV=test", "TZ=UTC", "DATABASE_URL=" + stores["Node"].Pool.Config().ConnString(),
		"ENV_PATH=" + filepath.Join(t.TempDir(), ".env"), "JWT_SECRET=synthetic-only", "API_TOKEN_ENCRYPTION_KEY=synthetic-only",
		"ASSETPILOT_GO_JOBS=recurring,stock-recurring,stock-price", // 只由請求入帳，不在背景自動執行
	}
	var stderr bytes.Buffer
	cmd.Stdin, cmd.Stderr = bytes.NewReader(in), &stderr
	out, err := cmd.Output()
	if err != nil {
		t.Fatalf("Node 執行失敗：%v\n%s", err, stderr.String())
	}
	var answers []struct {
		Status int    `json:"status"`
		Text   string `json:"text"`
	}
	lines := bytes.Split(bytes.TrimSpace(out), []byte("\n"))
	if err := json.Unmarshal(lines[len(lines)-1], &answers); err != nil {
		t.Fatal(err)
	}
	for i, a := range answers {
		if a.Status != 200 {
			t.Fatalf("Node %+v：%+v", requests[i], a)
		}
	}

	total := 0
	for _, b := range bills {
		total += len(b.posted)
		for name, s := range stores {
			got := strings.Fields(testdb.One[string](t, s, `SELECT COALESCE(string_agg(scheduled_date, ' ' ORDER BY scheduled_date), '') FROM transactions WHERE source_recurring_id = $1`, b.id))
			slices.Sort(b.posted)
			if !slices.Equal(got, b.posted) {
				without := func(a, b []string) []string {
					return slices.DeleteFunc(slices.Clone(a), func(day string) bool { return slices.Contains(b, day) })
				}
				t.Errorf("%s %s，經過 %q\n多記 %q\n漏記 %q", name, b.id, b.log, without(got, b.posted), without(b.posted, got))
			}
		}
	}
	t.Logf("%d 筆固定收支、%d 個請求、%d 次入帳", count, len(requests), total)
}
