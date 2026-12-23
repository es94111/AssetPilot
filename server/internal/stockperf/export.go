package stockperf

import (
	"strconv"

	"github.com/es94111/AssetPilot/server/internal/stocks/performance"
)

// exportRow 是 CSV 與 Excel 的一列。沒有數值的列也會寫 0，和 Node 相同。
type exportRow struct {
	section, item, date, symbol, direction string
	value                                  float64
	note                                   string
}

// exportRows 對應 buildExportRows：期間、損益彙總、報酬率、現金流、走勢。
func exportRows(v body, base string) []exportRow {
	const section = "期間"
	rows := []exportRow{
		{section: section, item: "開始日期", date: v.Period.From}, {section: section, item: "結束日期", date: v.Period.To},
		{section: section, item: "天數", value: float64(v.Period.Days)}, {section: section, item: "市場", note: v.Market},
		{section: section, item: "原幣", note: v.Currency}, {section: section, item: "基準幣別", note: base},
	}
	rows = append(rows, summaryRows(v.Summary, v.Currency)...)
	if v.FX != nil && v.FX.Summary != nil && base != v.Currency {
		rows = append(rows, summaryRows(*v.FX.Summary, base)...)
	}
	rows = append(rows, returnRows(v)...)
	for _, f := range v.Flows {
		direction := "流出"
		if f.Direction == "in" {
			direction = "流入"
		}
		rows = append(rows, exportRow{section: "現金流", item: f.Kind, date: f.Date, symbol: f.Symbol, direction: direction, value: amount(&f.Amount)})
	}
	for _, p := range v.Trend {
		rows = append(rows, exportRow{section: "走勢", item: "每日估值", date: p.Date, value: amount(p.MarketValue), note: "累積淨投入: " + p.NetContributions})
	}
	return rows
}

// amount 把計算結果的十進位文字轉成數字，沒有值時是 0。
func amount(s *string) float64 {
	if s == nil {
		return 0
	}
	x, _ := strconv.ParseFloat(*s, 64) // 由 performance 產生，一定是數字
	return x
}

func summaryRows(s performance.Summary, currency string) []exportRow {
	section := "損益彙總 (" + currency + ")"
	fixed := func(item, value string) exportRow {
		return exportRow{section: section, item: item, value: amount(&value)}
	}
	valued := func(item string, value *string) exportRow {
		row := exportRow{section: section, item: item, value: amount(value)}
		if value == nil {
			row.note = "無法估值"
		}
		return row
	}
	return []exportRow{
		valued("期初市值", s.StartValue), valued("期末市值", s.EndValue),
		fixed("投入資金", s.Contributions), fixed("取回資金", s.Withdrawals), fixed("淨現金流", s.NetFlow),
		valued("總損益", s.TotalGain), fixed("已實現損益", s.Realized), valued("未實現損益變動", s.UnrealizedChange),
		fixed("現金股利", s.Dividends), fixed("手續費與稅", s.FeesAndTaxes),
	}
}

func returnRows(v body) []exportRow {
	const section = "報酬率"
	annualized := exportRow{section: section, item: "XIRR 年化報酬率", note: "無法計算 (" + v.XIRR.Reason + ")"}
	if v.XIRR.Status == "ok" {
		annualized.value, annualized.note = amount(&v.XIRR.Rate), "疊代次數: "+strconv.Itoa(*v.XIRR.Iterations)
	}
	weighted := exportRow{section: section, item: "TWR 時間加權報酬率", value: amount(v.TWR.TWR), note: "無法計算"}
	switch v.TWR.Status {
	case "ok":
		weighted.note = "子期間數: " + strconv.Itoa(v.TWR.SubPeriods)
	case "incomplete":
		weighted.note = "部分子期間缺價跳過 (" + strconv.Itoa(len(v.TWR.Skipped)) + " 期)"
	}
	b := v.Benchmark
	compared := exportRow{section: section, item: "Benchmark (" + b.Meta.Symbol + ")", value: amount(b.Return)}
	if b.Available {
		compared.note = b.Meta.Source + " (" + *b.StartDate + " ~ " + *b.EndDate + ")"
	} else {
		compared.note = *b.Reason
	}
	return []exportRow{annualized, weighted, compared, {section: section, item: "超額報酬 (TWR - Benchmark)", value: amount(b.Difference)}}
}
