package usersettings_test

import (
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
	"github.com/es94111/AssetPilot/server/internal/usersettings"
)

func TestLoadCurrency(t *testing.T) {
	s := testdb.New(t)
	testdb.User(t, s, "u")
	load := func(now int64) usersettings.Currency {
		t.Helper()
		got, err := usersettings.LoadCurrency(t.Context(), s.Pool, "u", now)
		if err != nil {
			t.Fatal(err)
		}
		return got
	}
	if got := load(5); got != (usersettings.Currency{Pinned: `["TWD"]`, Default: "TWD", UpdatedAt: 5}) {
		t.Errorf("第一次讀取應建立預設值：%+v", got)
	}
	if got := load(9); got.UpdatedAt != 5 {
		t.Errorf("已有設定時不應改寫：%+v", got)
	}
	testdb.Exec(t, s, `UPDATE user_settings SET pinned_currencies = '["USD"]', default_currency = 'usd'`)
	if got := load(12); got != (usersettings.Currency{Pinned: `["USD"]`, Default: "USD", UpdatedAt: 12}) || load(13) != got {
		t.Errorf("小寫代碼應修正成大寫並存回：%+v", got)
	}
	testdb.Exec(t, s, `UPDATE user_settings SET pinned_currencies = '', default_currency = 'ZZZ', updated_at = NULL`)
	if got := load(20); got != (usersettings.Currency{Pinned: `["TWD"]`, Default: "TWD", UpdatedAt: 20}) {
		t.Errorf("不存在的幣別應改成 TWD：%+v", got)
	}
}

func TestLoadCurrencyConcurrently(t *testing.T) {
	s := testdb.NewSize(t, testdb.Workers)
	testdb.User(t, s, "u")
	testdb.Warm(t, s, testdb.Workers)
	testdb.Together(testdb.Workers, func(i int) {
		if got, err := usersettings.LoadCurrency(t.Context(), s.Pool, "u", int64(i+1)); err != nil || got.Default != "TWD" {
			t.Errorf("%+v %v", got, err)
		}
	})
	if n := testdb.One[int](t, s, "SELECT count(*) FROM user_settings"); n != 1 {
		t.Errorf("建立了 %d 筆", n)
	}
}
