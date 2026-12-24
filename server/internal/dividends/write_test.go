package dividends

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

func frozen() int64 { return 1000 }

// 時鐘不動時，每一筆的建立時間仍要不同，先股票股利、再股利再投資。
func TestInsertOrdersEveryRow(t *testing.T) {
	s := testdb.New(t)
	seed(t, s)
	drip := stocks.Drip{Reinvest: true, ReinvestShares: 5, ReinvestPrice: 9.5}
	record := Record{StockID: "tw", Date: day, Cash: 100, StockShares: 3, Drip: drip, AccountID: new("sec"), Note: "備註",
		StockBuy: Buy{AccountID: new(""), Note: "配"}, DripBuy: Buy{Note: "再"}}
	kept := record
	kept.StockBuy = Buy{ID: "mine", KeepTime: true, Note: "沒有時間"}
	kept.DripBuy = Buy{ID: "also", KeepTime: true, CreatedAt: new(int64(7)), Note: "原本的時間"}
	var first, second, third Saved
	err := s.InTx(t.Context(), func(tx pgx.Tx) (err error) {
		clock := NewClock(frozen)
		if first, err = Insert(t.Context(), tx, "u", record, clock); err != nil {
			return err
		}
		if second, err = Insert(t.Context(), tx, "u", Record{StockID: "tw", Date: day, Cash: 1}, clock); err != nil {
			return err
		}
		third, err = Insert(t.Context(), tx, "u", kept, clock)
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	if second.StockBuyID != "" || second.DripBuyID != "" || third.StockBuyID != "mine" || third.DripBuyID != "also" {
		t.Errorf("識別碼得到 %+v %+v", second, third)
	}
	times := func(table, column, id string) string {
		return testdb.One[string](t, s, "SELECT COALESCE(string_agg(COALESCE(created_at::text, '空'), ' ' ORDER BY created_at, id), '') FROM "+table+" WHERE "+column+" = $1", id)
	}
	for _, c := range []struct{ got, want string }{
		{times("stock_dividends", "id", first.ID), "1000"},
		{times("stock_transactions", "id", first.StockBuyID), "1001"},
		{times("stock_transactions", "id", first.DripBuyID), "1002"},
		{times("stock_dividends", "id", second.ID), "1003"},
		{times("stock_dividends", "id", third.ID), "1004"},
		{times("stock_transactions", "linked_dividend_id", third.ID), "7 空"},
		{buys(t, s, first.ID), "2026-01-05 3@0 '' 配 / 2026-01-05 5@9.5 空 再"},
	} {
		if c.got != c.want {
			t.Errorf("得到 %q，應為 %q", c.got, c.want)
		}
	}
}

// 任何一筆失敗時，股利與合成買進都不能留下。
func TestInsertIsAllOrNothing(t *testing.T) {
	s := testdb.New(t)
	seed(t, s)
	testdb.Exec(t, s, `ALTER TABLE stock_transactions ADD CHECK (price <> 9.5)`)
	err := s.InTx(t.Context(), func(tx pgx.Tx) error {
		_, err := Insert(t.Context(), tx, "u", Record{StockID: "tw", Date: day, Cash: 100, StockShares: 3,
			Drip: stocks.Drip{Reinvest: true, ReinvestShares: 5, ReinvestPrice: 9.5}}, NewClock(frozen))
		return err
	})
	if err == nil || rows(t, s) != "0 0" {
		t.Errorf("得到 %v，留下 %s", err, rows(t, s))
	}
}

func TestLastBuyAccount(t *testing.T) {
	s := testdb.New(t)
	seed(t, s)
	last := func() string {
		id, err := LastBuyAccount(context.WithoutCancel(t.Context()), s.Pool, "u", "tw")
		if err != nil {
			t.Fatal(err)
		}
		return id
	}
	addTrades(t, s, trade{id: "a", date: "2026-01-09", shares: 1, account: "gone"},
		trade{id: "b", date: "2026-01-08", shares: 1, account: "theirs"}, trade{id: "c", date: "2026-01-07", shares: 1},
		trade{id: "d", date: "2026-01-06", shares: -1, account: "sec"})
	if got := last(); got != "" {
		t.Errorf("沒有可用的帳戶時得到 %q", got)
	}
	addTrades(t, s, trade{id: "e", date: "2026-01-02", shares: 1, account: "bank"}, trade{id: "f", date: "2026-01-03", shares: 1, account: "sec"})
	if got := last(); got != "sec" {
		t.Errorf("得到 %q", got)
	}
}
