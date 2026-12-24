package rates_test

import (
	"errors"
	"math"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func TestStoredRates(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	for currency, rate := range map[string]string{"USD": "32.123456789", "JPY": " 0.2 ", "EUR": "0", "GBP": "abc", "usd2": "9", "TWD": "7"} {
		testdb.Exec(t, s, "INSERT INTO exchange_rates (user_id, currency, rate_to_twd, updated_at, is_manual) VALUES ('u', $1, $2, 1, 0)", currency, rate)
	}
	ctx, db := t.Context(), s.Pool
	m, err := rates.Load(ctx, db, "u")
	if err != nil || len(m) != 3 || m["TWD"] != 1 || m["USD"] != 32.123456789 || m["JPY"] != 0.2 {
		t.Errorf("Load 得到 %v %v", m, err)
	}
	for currency, want := range map[string]float64{
		"TWD": 1, "": 1, "???": 1, " usd ": 32.123456789, "JPY": 0.2,
		"EUR": 34.2, "GBP": 1, "CNY": 4.35, "XAU": 1, // 設定無效時用內建匯率，內建也沒有時是 1
	} {
		if got, err := rates.ToTWD(ctx, db, "u", currency); err != nil || got != want {
			t.Errorf("ToTWD(%q) = %v %v，應為 %v", currency, got, err, want)
		}
	}
	for _, c := range []struct {
		currency string
		twd      float64
		m        rates.Map
		want     float64
	}{
		{"TWD", 10.123, nil, 10.123}, {"USD", 100, nil, 3.11}, {"USD", 100, rates.Map{"USD": 30}, 3.33},
		{"USD", 100, rates.Map{"USD": 0}, 3.11}, {"USD", math.NaN(), nil, 0}, {"HKD", -100, nil, -24.81},
	} {
		if got, err := rates.FromTWD(ctx, db, "u", c.twd, c.currency, c.m); err != nil || got != c.want {
			t.Errorf("FromTWD(%v, %s) = %v %v，應為 %v", c.twd, c.currency, got, err, c.want)
		}
	}
	// 沒有指定匯率時採用資料庫的原始文字，不先四捨五入成 8 位。
	got, err := rates.Convert(ctx, db, "u", 100, "usd", "")
	if err != nil || got != (rates.Conversion{Currency: "USD", OriginalAmount: 100, FxRate: "32.123456789", TWD: 3212.35}) {
		t.Errorf("%+v %v", got, err)
	}
	if got, err := rates.Convert(ctx, db, "u", 1, "CNY", " "); err != nil || got.FxRate != "4.35" || got.TWD != 4.35 {
		t.Errorf("沒有設定時應採用內建匯率：%+v %v", got, err)
	}
	// 資料庫存了看不懂的匯率時，Node 會把錯誤文字回給使用者，不會改用內建匯率。
	var input rates.InputError
	if _, err := rates.Convert(ctx, db, "u", 1, "GBP", ""); !errors.As(err, &input) || input != "[DecimalError] Invalid argument: abc" {
		t.Errorf("得到 %v", err)
	}
	if _, err := rates.Convert(ctx, db, "u", 1, "EUR", ""); !errors.As(err, &input) || input != "匯率必須為有限且大於 0 的數值" {
		t.Errorf("得到 %v", err)
	}
}

func TestSettings(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	if got, err := rates.LoadSettings(t.Context(), s.Pool, "u"); err != nil || got != (rates.Settings{}) {
		t.Errorf("%+v %v", got, err)
	}
	testdb.Exec(t, s, "INSERT INTO exchange_rate_settings (user_id, auto_update, last_synced_at, updated_at) VALUES ('u', 1, 99, 1)")
	if got, err := rates.LoadSettings(t.Context(), s.Pool, "u"); err != nil || got != (rates.Settings{AutoUpdate: true, LastSyncedAt: 99}) {
		t.Errorf("%+v %v", got, err)
	}
}
