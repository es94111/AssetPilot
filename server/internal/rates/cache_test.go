package rates

import (
	"errors"
	"io"
	"log/slog"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/golden"
)

type fxTransport func(*http.Request) (*http.Response, error)

func (f fxTransport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func TestRateKeyStaysInPathAndOutOfLogs(t *testing.T) {
	const key = "key42/a?b#c"
	for _, badReply := range []bool{false, true} {
		var log strings.Builder
		calls := 0
		d := &core.Deps{
			Env: config.FromMap(map[string]string{"EXCHANGE_RATE_API_KEY": key}),
			Log: slog.New(slog.NewTextHandler(&log, nil)),
			Now: func() time.Time { return time.Unix(1234, 0) },
			HTTP: &http.Client{Transport: fxTransport(func(r *http.Request) (*http.Response, error) {
				calls++
				if r.URL.RequestURI() != "/v6/key42%2Fa%3Fb%23c/latest/TWD" {
					t.Error("金鑰必須是單一路徑片段")
				}
				if badReply {
					return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(key))}, nil
				}
				return nil, errors.New("failed to fetch " + r.URL.String())
			})},
		}
		if got := From(d).fetchGlobal(t.Context()); calls != 1 || got != nil || !strings.Contains(log.String(), "匯率服務查詢失敗") || strings.Contains(log.String(), "key42") {
			t.Error("失敗時應留紀錄，但不能包含網址或供應商回傳的金鑰")
		}
	}
}

func TestInverseMatchesNode(t *testing.T) {
	for i, c := range golden.Load[struct {
		Rate       any
		Out, Error string
	}](t, "fx-inverse") {
		got, err := inverse(map[string]any{"conversion_rates": map[string]any{"USD": c.Rate}}, "USD")
		if c.Error != "" {
			if err == nil || err.Error() != c.Error {
				t.Errorf("第 %d 組 %v 得到 %v，應為錯誤 %s", i, c.Rate, err, c.Error)
			}
		} else if err != nil || got != c.Out {
			t.Errorf("第 %d 組 %v 得到 %q %v，應為 %q", i, c.Rate, got, err, c.Out)
		}
	}
	for _, bad := range []any{nil, "x", map[string]any{}, map[string]any{"conversion_rates": []any{}}} {
		if got, err := inverse(bad, "USD"); got != "" || err != nil {
			t.Errorf("%v 得到 %q %v", bad, got, err)
		}
	}
}
