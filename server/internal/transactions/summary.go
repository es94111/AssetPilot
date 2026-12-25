package transactions

import (
	"context"
	"encoding/json/jsontext"

	"github.com/jackc/pgx/v5"

	"github.com/es94111/AssetPilot/server/internal/store"
)

// listSummary 是全部符合條件的交易的合計，不只這一頁。
// 轉帳與不計入統計的交易不算，和首頁、報表的收支一致。
type listSummary struct {
	Income  jsontext.Value          `json:"income"`
	Expense jsontext.Value          `json:"expense"`
	Net     jsontext.Value          `json:"net"`
	Days    map[string]flowResponse `json:"days"` // 這一頁出現的日期，小計包含落在其他頁的交易
}

type flowResponse struct {
	Income  jsontext.Value `json:"income"`
	Expense jsontext.Value `json:"expense"`
}

type flow struct{ income, expense float64 }

func (f *filter) summarize(ctx context.Context, tx pgx.Tx, page []map[string]any) (*listSummary, error) {
	counted := *f
	counted.add(countedInStats + " AND COALESCE(t.exclude_from_stats, 0) = 0")
	split := counted
	if f.reportAmount != nil {
		counted.add(" AND NOT (t.id = ANY(?::text[]))", f.splitIDs)
	}
	// nosemgrep: go.lang.security.injection.tainted-sql-string.tainted-sql-string -- 條件由固定的片段組成，值都用參數傳入
	rows, err := tx.Query(ctx, `SELECT t.date,
			COALESCE(SUM(t.amount) FILTER (WHERE t.type = 'income'), 0)::float8,
			COALESCE(SUM(t.amount) FILTER (WHERE t.type = 'expense'), 0)::float8
		FROM transactions t WHERE `+counted.where+" GROUP BY t.date", counted.args...)
	if err != nil {
		return nil, err
	}
	days := map[string]flow{}
	var date string
	var sum flow
	if _, err := pgx.ForEachRow(rows, []any{&date, &sum.income, &sum.expense}, func() error {
		days[date] = sum
		return nil
	}); err != nil {
		return nil, err
	}
	if f.reportAmount != nil { // 發票拆到其他分類的部分不算
		split.add(" AND t.id = ANY(?::text[])", f.splitIDs)
		rows, err := tx.Query(ctx, "SELECT t.id, t.category_id, t.amount, t.date FROM transactions t WHERE "+split.where, split.args...)
		if err != nil {
			return nil, err
		}
		items, err := pgx.CollectRows(rows, store.RowMap)
		if err != nil {
			return nil, err
		}
		for _, item := range items {
			day := days[text(item["date"])]
			day.expense += f.reportAmount(item) // 依報表分類篩選時只有支出
			days[text(item["date"])] = day
		}
	}

	var total flow
	for _, day := range days {
		total.income += day.income
		total.expense += day.expense
	}
	out := &listSummary{store.JSNumber(total.income), store.JSNumber(total.expense), store.JSNumber(total.income - total.expense), map[string]flowResponse{}}
	for _, row := range page {
		if day, ok := days[text(row["date"])]; ok {
			out.Days[text(row["date"])] = flowResponse{store.JSNumber(day.income), store.JSNumber(day.expense)}
		}
	}
	return out, nil
}
