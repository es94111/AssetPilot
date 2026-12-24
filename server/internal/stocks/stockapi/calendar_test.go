package stockapi

import (
	"context"
	"errors"
	"io"
	"log/slog"
	"maps"
	"net/http"
	"slices"
	"strings"
	"sync/atomic"
	"testing"
	"testing/synctest"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/golden"
)

// load 換到上一層資料夾再讀取，因為 golden.Load 只認得 internal 下一層的位置。
func load[T any](t *testing.T, name string) []T {
	t.Helper()
	t.Chdir("..")
	return golden.Load[T](t, name)
}

func TestNextDateMatchesNode(t *testing.T) {
	type nextCase struct {
		Date, Freq, Start string
		Out               string // Node 的 null 也讀成空字串
	}
	t.Chdir("..")
	for _, c := range append(golden.Load[nextCase](t, "stock-recurring-next"), golden.Load[nextCase](t, "stock-recurring-anchored")...) {
		if got := nextDate(c.Date, c.Freq, c.Start); got != c.Out {
			t.Errorf("%q %s 起始日 %q 得到 %q，應為 %q", c.Date, c.Freq, c.Start, got, c.Out)
		}
	}
}

// 每月 31 日的計畫過了 2 月要回到 31 日。
func TestNextDateKeepsMonthEnd(t *testing.T) {
	day, got := "2026-01-31", []string{}
	for range 4 {
		day = nextDate(day, "monthly", "2026-01-31")
		got = append(got, day)
	}
	if want := []string{"2026-02-28", "2026-03-31", "2026-04-30", "2026-05-31"}; !slices.Equal(got, want) {
		t.Errorf("得到 %v，應為 %v", got, want)
	}
}

// 1990 到 2100 年的每一天都核對。
func TestUSTradingDaysMatchNode(t *testing.T) {
	checked := map[string]bool{}
	for _, c := range load[struct {
		Dates    []string
		Moved    map[string]string
		Holidays []string
	}](t, "stock-us-days") {
		for _, day := range c.Dates {
			want, moved := c.Moved[day]
			if !moved {
				want = day
			}
			if got := usTradingDay(day); got != want {
				t.Errorf("%s 順延到 %s，應為 %s", day, got, want)
			}
			if c.Holidays == nil {
				continue
			}
			checked[day] = true
			at, err := time.Parse(time.DateOnly, day)
			if err != nil {
				t.Fatal(err)
			}
			if got := usHoliday(at.Year(), day); got != slices.Contains(c.Holidays, day) {
				t.Errorf("%s 是否休市得到 %v", day, got)
			}
		}
	}
	if want := int(time.Date(2101, 1, 1, 0, 0, 0, 0, time.UTC).Sub(time.Date(1990, 1, 1, 0, 0, 0, 0, time.UTC)).Hours() / 24); len(checked) != want {
		t.Errorf("只核對了 %d 天，應為 %d 天", len(checked), want)
	}
}

// 2021-12-31 正常開市，下一次元旦在星期六是 2028-01-01。
func TestUSOpenBeforeSaturdayNewYear(t *testing.T) {
	for _, day := range []string{"2010-12-31", "2021-12-31", "2027-12-31"} {
		if got := usTradingDay(day); got != day {
			t.Errorf("%s 有開市，卻順延到 %s", day, got)
		}
	}
}

func TestTWTradingDaysMatchNode(t *testing.T) {
	for _, c := range load[struct {
		Date     string
		Holidays []string
		Out      string
	}](t, "stock-tw-days") {
		closed := map[string]bool{}
		for _, d := range c.Holidays {
			closed[d] = true
		}
		if got := twTradingDay(c.Date, closed); got != c.Out {
			t.Errorf("%s 休市 %v 得到 %s，應為 %s", c.Date, c.Holidays, got, c.Out)
		}
	}
}

type roundTrip func(*http.Request) (*http.Response, error)

func (f roundTrip) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func reply(status int, body string) *http.Response {
	return &http.Response{StatusCode: status, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(body))}
}

// 每組依序讓時間前進再查詢，核對內容，以及這一步有沒有連線。
func TestHolidayCacheMatchesNode(t *testing.T) {
	type step struct {
		Wait    int64
		Status  int
		Body    string
		Fetched bool
		Out     []string
	}
	for i, c := range load[struct{ Steps []step }](t, "stock-tw-holidays") {
		now, calls, current := time.Date(2026, 12, 23, 0, 0, 0, 0, time.UTC), 0, step{}
		h := holidays{d: &core.Deps{
			Log: slog.New(slog.DiscardHandler), Now: func() time.Time { return now },
			HTTP: &http.Client{Transport: roundTrip(func(r *http.Request) (*http.Response, error) {
				calls++
				if r.URL.String() != holidayURL || r.Header.Get("User-Agent") != "Mozilla/5.0" || r.Header.Get("Accept") != "application/json" {
					t.Errorf("送出 %s %v", r.URL, r.Header)
				}
				if current.Status == 0 {
					return nil, errors.New("斷線")
				}
				return reply(current.Status, current.Body), nil
			})},
		}}
		for n, s := range c.Steps {
			now, current, calls = now.Add(time.Duration(s.Wait)*time.Millisecond), s, 0
			days, err := h.load(t.Context())
			got := slices.Sorted(maps.Keys(days))
			if err != nil || !slices.Equal(got, s.Out) || (calls == 1) != s.Fetched || calls > 1 {
				t.Fatalf("第 %d 組第 %d 步得到 %v，連線 %d 次，%v\n應為 %v，連線 %v", i, n, got, calls, err, s.Out, s.Fetched)
			}
		}
	}
}

func TestHolidaysFetchOnce(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		var calls atomic.Int64
		h := holidays{d: &core.Deps{
			Log: slog.New(slog.DiscardHandler), Now: time.Now,
			HTTP: &http.Client{Transport: roundTrip(func(r *http.Request) (*http.Response, error) {
				if calls.Add(1) == 1 {
					time.Sleep(time.Second)
					return reply(200, `[{"Date":"1150101","Name":"元旦"}]`), nil
				}
				<-r.Context().Done() // 之後都沒有回應
				return nil, r.Context().Err()
			})},
		}}
		together := func() {
			for range 20 {
				go func() {
					if days, err := h.load(context.Background()); err != nil || !days["2026-01-01"] {
						t.Errorf("得到 %v %v", days, err)
					}
				}()
			}
			time.Sleep(10 * time.Second)
			synctest.Wait()
		}
		together()
		time.Sleep(holidayTTL)
		started := time.Now()
		together() // 逾時後沿用舊的內容
		if n := calls.Load(); n != 2 {
			t.Errorf("抓了 %d 次，應為 2 次", n)
		}
		if failed := h.failedAt.Sub(started); failed != holidayTimeout {
			t.Errorf("等了 %v 才放棄，應為 %v", failed, holidayTimeout)
		}
	})
}
