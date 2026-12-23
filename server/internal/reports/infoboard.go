package reports

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"slices"
	"strconv"

	"github.com/cockroachdb/apd/v3"
	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/dbq"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/rates"
	"github.com/es94111/AssetPilot/server/internal/stocks"
	"github.com/es94111/AssetPilot/server/internal/textx"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

// monthValues 是 1 月到 12 月的金額，台幣整數。還沒到的月份是 0。
type monthValues [12]float64

// BoardRow 是資訊看板的一列。
type BoardRow struct {
	Group  string      `json:"group"`
	Item   string      `json:"item"`
	Values monthValues `json:"values"`
	Tone   string      `json:"tone,omitzero"` // 只有投資類的支出是 investment
}

// BoardSection 是資訊看板的一個區塊。TotalMode 是 change（看增減）或 sum（看合計）。
type BoardSection struct {
	Title      string     `json:"title"`
	TotalLabel string     `json:"totalLabel"`
	TotalMode  string     `json:"totalMode"`
	Tone       string     `json:"tone"`
	Rows       []BoardRow `json:"rows"`
}

// InfoBoard 對應 FullMoonInfoBoardData，是登入的人今年各月的資產、收入、負債與支出。
type InfoBoard struct {
	Year                int            `json:"year"`
	VisibleThroughMonth int            `json:"visibleThroughMonthIndex"` // 本月，1 月是 0
	Sections            []BoardSection `json:"sections"`
	HasRecordedData     bool           `json:"hasRecordedData"`
}

// LoadInfoBoard 對應 getFullMoonInfoBoardData。userID 傳 Identity.ActorID，看板不隨帳本改變。
//
// 可能會向證交所補抓月結收盤價，不能在資料庫交易裡呼叫。
func LoadInfoBoard(ctx context.Context, d *core.Deps, userID string) (InfoBoard, error) {
	var b board
	err := d.Store.ReadSnapshot(ctx, func(tx pgx.Tx) error {
		var err error
		b, err = readBoard(ctx, tx, d, userID)
		return err
	})
	if err != nil {
		return InfoBoard{}, err
	}
	var symbols []string
	for _, s := range b.stocks {
		if s.taiwan() {
			symbols = append(symbols, s.Symbol)
		}
	}
	// 只有已經結束的月份鎖定收盤價，本月用目前股價。
	closes, err := loadClosePrices(ctx, d, symbols, b.months[:b.visible])
	if err != nil {
		return InfoBoard{}, err
	}
	return b.build(closes), nil
}

// board 是從資料庫讀出、還沒算市值的看板。
type board struct {
	year, visible int
	months        []string // 今年各月的 YYYY-MM
	assets, debts []BoardRow
	income        []BoardRow
	expense       []BoardRow
	stocks        []boardStock
}

type boardStock struct {
	dbq.ReportsBoardStocksRow
	rate   float64
	trades []dbq.ReportsBoardTradesRow
}

func (s boardStock) taiwan() bool { return textx.Upper(cmp.Or(deref(s.Market), "TW")) == "TW" }

func readBoard(ctx context.Context, tx pgx.Tx, d *core.Deps, userID string) (board, error) {
	db := NodePlan(tx)
	q := dbq.New(db)
	timezone, err := q.ReportsTimezone(ctx, userID)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return board{}, err
	}
	today, err := usertime.Today(d.Now(), deref(timezone))
	if err != nil {
		return board{}, err
	}
	var b board
	if b.year, err = strconv.Atoi(today[:4]); err != nil {
		return board{}, err
	}
	month, err := strconv.Atoi(today[5:7])
	if err != nil {
		return board{}, err
	}
	b.visible = month - 1
	for m := range 12 {
		b.months = append(b.months, fmt.Sprintf("%04d-%02d", b.year, m+1))
	}
	r := boardReader{db: db, q: q, board: &b, userID: userID, rate: rateLookup(ctx, tx, userID)}
	if err := r.accounts(ctx); err != nil {
		return board{}, err
	}
	if err := r.stocks(ctx); err != nil {
		return board{}, err
	}
	if b.income, err = r.categories(ctx, "income"); err != nil {
		return board{}, err
	}
	if err := r.dividends(ctx); err != nil {
		return board{}, err
	}
	b.expense, err = r.categories(ctx, "expense")
	return b, err
}

// rateLookup 查詢匯率，每個幣別只查一次。
func rateLookup(ctx context.Context, db dbq.DBTX, userID string) func(code *string) (string, float64, error) {
	known := map[string]float64{}
	return func(code *string) (string, float64, error) {
		currency := money.NormalizeCurrency(deref(code))
		if _, ok := known[currency]; !ok {
			rate, err := rates.ToTWD(ctx, db, userID, currency)
			if err != nil {
				return "", 0, err
			}
			known[currency] = rate
		}
		return currency, known[currency], nil
	}
}

func (b *board) build(closes map[monthClose]float64) InfoBoard {
	assets := b.assets
	for _, s := range b.stocks {
		row := BoardRow{Group: "投資", Item: textx.Trim(s.Symbol + " " + s.Name)}
		// 用十進位計算，和持股頁相同。
		c, next := apd.MakeErrDecimal(money.Default), 0
		var shares apd.Decimal
		for m := range b.visible + 1 {
			for end := LastDate(b.months[m]); next < len(s.trades) && s.trades[next].Date <= end; next++ {
				switch t := s.trades[next]; t.Type {
				case "buy":
					c.Add(&shares, &shares, Decimal(t.Shares))
				case "sell":
					c.Sub(&shares, &shares, Decimal(t.Shares))
				}
			}
			price := max(0, deref(s.CurrentPrice))
			if locked, ok := closes[monthClose{s.Symbol, b.months[m]}]; ok && s.taiwan() && m < b.visible {
				price = locked
			}
			if shares.Sign() > 0 {
				var value apd.Decimal
				c.Mul(&value, c.Mul(&value, &shares, Decimal(price)), Decimal(s.rate))
				row.Values[m] = stocks.RoundPlaces(&value, 0)
			}
		}
		if row.Values != (monthValues{}) { // 今年都沒有持股就不列出
			assets = append(assets, row)
		}
	}
	out := InfoBoard{Year: b.year, VisibleThroughMonth: b.visible, Sections: []BoardSection{
		{"資產市值", "資產總計", "change", "asset", assets},
		{"收入", "收入總計", "sum", "income", b.income},
		{"負債", "負債總計", "sum", "debt", b.debts},
		{"支出", "支出總計", "sum", "expense", b.expense},
	}}
	for _, s := range out.Sections {
		out.HasRecordedData = out.HasRecordedData || slices.ContainsFunc(s.Rows, func(r BoardRow) bool { return r.Values != (monthValues{}) })
	}
	return out
}
