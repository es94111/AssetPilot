package golden

import (
	"encoding/json/jsontext"
	"net/http"
	"strconv"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/obs"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// 對應 lib/userTime.ts 接受的時區名稱，含大小寫、時差寫法與舊別名。
func TestTimeZone(t *testing.T) {
	for i, c := range load[struct {
		TZ    string
		MS    int64
		Valid bool
		Parts *usertime.TimeParts
	}](t, "time-zone") {
		if got := usertime.ValidZone(c.TZ); got != c.Valid {
			t.Errorf("第 %d 組 ValidZone(%q) = %v", i, c.TZ, got)
		}
		got, err := usertime.Parts(time.UnixMilli(c.MS), c.TZ)
		if (err == nil) != (c.Parts != nil) {
			t.Errorf("第 %d 組 Parts(%q) 錯誤狀態不同：%v", i, c.TZ, err)
		} else if err == nil && got != *c.Parts {
			t.Errorf("第 %d 組 Parts(%q, %d) = %+v，應為 %+v", i, c.TZ, c.MS, got, *c.Parts)
		}
	}
}

// 對應 lib/calendarDates.ts，另核對 userTime.ts 的 isValidIsoDate。
func TestCalendar(t *testing.T) {
	optional := func(s string, ok bool) *string {
		if !ok {
			return nil
		}
		return &s
	}
	for i, c := range load[struct {
		Date      string
		View      usertime.CalendarView
		Direction int
		Days      int
		Out       jsontext.Value
	}](t, "calendar") {
		area, ok := usertime.RangeFor(c.Date, c.View)
		var days []string
		rangeOut := (*usertime.CalendarRange)(nil)
		if ok {
			rangeOut, days = &area, area.Dates()
		}
		checkJSON(t, i, c.Date, map[string]any{
			"valid": usertime.IsCalendarDate(c.Date), "strict": usertime.ValidDate(c.Date),
			"add": optional(usertime.AddDays(c.Date, c.Days)), "range": rangeOut, "dates": days,
			"shift": optional(usertime.ShiftAnchor(c.Date, c.View, c.Direction)),
		}, c.Out)
	}
}

func TestISOTime(t *testing.T) {
	for i, c := range load[struct {
		In  string
		Out *string
	}](t, "iso-time") {
		got, err := usertime.ParseISO(c.In)
		if (err == nil) != (c.Out != nil) || (err == nil && got != *c.Out) {
			t.Errorf("第 %d 組 ParseISO(%q) = %q, %v", i, c.In, got, err)
		}
	}
}

// 對應 lib/iso4217.ts、lib/exchangeRateDefaults.ts 與 lib/moneyDecimal.ts，列舉全部三個字母的代碼。
func TestCurrency(t *testing.T) {
	rates := money.DefaultExchangeRates()
	valid := map[string]bool{}
	for i, c := range load[struct {
		Code, Display string
		Amount        float64
		Valid         bool
		Unit          int64
		Rate          *float64
	}](t, "currency") {
		if got := money.ValidCurrency(c.Code); got != c.Valid {
			t.Errorf("第 %d 組 ValidCurrency(%q) = %v", i, c.Code, got)
		}
		if c.Valid && len(valid) < 1000 && c.Code >= "AAA" && c.Code <= "ZZZ" {
			valid[c.Code] = true
		}
		if got := money.SmallestUnit(c.Code); got != c.Unit {
			t.Errorf("第 %d 組 SmallestUnit(%q) = %d，應為 %d", i, c.Code, got, c.Unit)
		}
		if got := money.FormatDisplay(c.Amount, c.Code); got != c.Display {
			t.Errorf("第 %d 組 FormatDisplay(%v, %q) = %q，應為 %q", i, c.Amount, c.Code, got, c.Display)
		}
		rate, ok := rates[c.Code]
		if ok != (c.Rate != nil) || (ok && rate != *c.Rate) {
			t.Errorf("第 %d 組 %q 的預設匯率為 %v", i, c.Code, rate)
		}
	}
	for _, code := range money.ISO4217() {
		if !valid[code] {
			t.Errorf("幣別清單多出 %s", code)
		}
	}
}

func TestLedgerAmount(t *testing.T) {
	for i, c := range load[struct {
		Value, Currency, Amount string
		Incoming                bool
		Entry                   jsontext.Value
	}](t, "ledger-amount") {
		if c.Currency == "" {
			continue // Node 的空字串與沒有傳入不同，實際呼叫端不會傳空字串
		}
		value := jsin.Number(c.Value)
		if got := money.FormatLedger(value, c.Currency); got != c.Amount {
			t.Errorf("第 %d 組 FormatLedger(%s, %q) = %q，應為 %q", i, c.Value, c.Currency, got, c.Amount)
		}
		checkJSON(t, i, c.Value+c.Currency, money.FormatLedgerEntry(value, value, c.Currency, c.Incoming), c.Entry)
	}
}

func TestOrigin(t *testing.T) {
	for i, c := range load[struct {
		App, Allowed, Node, Request string
		Origin                      *string
		Trusted                     bool
		Passkey                     struct {
			Origin            *string
			FellBackToRequest bool
		}
	}](t, "origin") {
		env := config.FromMap(map[string]string{"APP_URL": c.App, "ALLOWED_ORIGINS": c.Allowed, "NODE_ENV": c.Node})
		text := func(p *string) string {
			if p == nil {
				return ""
			}
			return *p
		}
		if got := config.AppOrigin(env); got != text(c.Origin) {
			t.Errorf("第 %d 組 AppOrigin(%q, %s) = %q，應為 %q", i, c.App, c.Node, got, text(c.Origin))
		}
		origin, fellBack := config.PasskeyOrigin(env, c.Request)
		if origin != text(c.Passkey.Origin) || fellBack != c.Passkey.FellBackToRequest {
			t.Errorf("第 %d 組 PasskeyOrigin(%q) = %q %v，應為 %+v", i, c.Request, origin, fellBack, c.Passkey)
		}
		if got := config.TrustedBrowserOrigin(env, http.Header{"Origin": {c.Request}}); got != c.Trusted {
			t.Errorf("第 %d 組 TrustedBrowserOrigin(%q) = %v", i, c.Request, got)
		}
	}
}

func TestGoJobs(t *testing.T) {
	for i, c := range load[struct {
		Value, Job string
		Go         bool
	}](t, "go-jobs") {
		if got := config.GoRuns(config.FromMap(map[string]string{"ASSETPILOT_GO_JOBS": c.Value}), c.Job); got != c.Go {
			t.Errorf("第 %d 組 GoRuns(%q, %s) = %v", i, c.Value, c.Job, got)
		}
	}
}

func TestSentryConfig(t *testing.T) {
	for i, c := range load[struct {
		DSN, Rate, Environment, Node string
		Out                          jsontext.Value
	}](t, "sentry-config") {
		env := config.FromMap(map[string]string{
			"SENTRY_DSN": c.DSN, "SENTRY_TRACES_SAMPLE_RATE": c.Rate, "SENTRY_ENVIRONMENT": c.Environment, "NODE_ENV": c.Node,
		})
		checkJSON(t, i, strconv.Quote(c.DSN)+c.Rate, obs.SentryBrowserConfig(env), c.Out)
	}
}
