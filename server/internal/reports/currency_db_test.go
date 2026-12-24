package reports_test

import (
	"io"
	"log/slog"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/reports"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

type transport func(*http.Request) (*http.Response, error)

func (f transport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

// 只讀使用者自己的匯率，並採用其他使用者同步時留在共用快取裡、30 分鐘內的匯率。
func TestLoadCurrencyContext(t *testing.T) {
	s, now := testdb.New(t), time.Date(2026, 12, 23, 4, 0, 0, 0, time.UTC)
	calls := 0
	d := &core.Deps{
		Env: config.FromMap(nil), Store: s, Log: slog.New(slog.DiscardHandler), Now: func() time.Time { return now },
		HTTP: &http.Client{Transport: transport(func(*http.Request) (*http.Response, error) {
			calls++
			return &http.Response{StatusCode: 200, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(
				`{"result":"success","conversion_rates":{"USD":0.03125,"CAD":0.05}}`))}, nil
		})},
	}
	for _, id := range []string{"u", "other"} {
		testdb.User(t, s, id)
	}
	testdb.Exec(t, s, `INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES
		('u', 'JPY', '0.25', 1000, 1), ('u', 'EUR', '35.10', 2000, 0), ('other', 'CAD', '9', 1, 0), ('other', 'SEK', '3', 1, 1)`)
	check := func(base, rate, source, fetched string) {
		t.Helper()
		got, err := reports.LoadCurrencyContext(t.Context(), d, s.Pool, "u", base)
		if err != nil {
			t.Fatal(err)
		}
		if rate == "" {
			if got != nil {
				t.Errorf("%s 應該沒有匯率，得到 %+v", base, got)
			}
			return
		}
		if got == nil {
			t.Fatalf("%s 沒有匯率", base)
		}
		at := ""
		if got.Rate.FetchedAt != nil {
			at = *got.Rate.FetchedAt
		}
		if got.Rate.BaseCurrency != base || got.Rate.RateToBase != rate || got.Rate.Source != source || at != fetched {
			t.Errorf("%s 得到 %+v %s", base, got.Rate, at)
		}
	}
	check("TWD", "1", reports.SourceIdentity, "")
	check("JPY", "0.25", reports.SourceManual, "1970-01-01T00:00:01.000Z")
	check("EUR", "35.1", reports.SourceAPI, "1970-01-01T00:00:02.000Z")
	check("USD", "31.5", reports.SourceDefault, "")
	check("CAD", "", "", "")
	check("SEK", "", "", "") // 別人設定的匯率
	if calls != 0 {
		t.Errorf("報表對外連線了 %d 次", calls)
	}

	if _, err := rates.From(d).Sync(t.Context(), "other", []string{"USD", "CAD"}); err != nil {
		t.Fatal(err)
	}
	const synced = "2026-12-23T04:00:00.000Z"
	now = now.Add(30*time.Minute - time.Millisecond)
	check("USD", "32", reports.SourceAPI, synced)
	check("CAD", "20", reports.SourceAPI, synced)
	check("JPY", "0.25", reports.SourceManual, "1970-01-01T00:00:01.000Z")
	now = now.Add(time.Millisecond) // 滿 30 分鐘就過期
	check("USD", "31.5", reports.SourceDefault, "")
	check("CAD", "", "", "")
}
