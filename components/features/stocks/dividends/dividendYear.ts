// 一年的現金股利，每個月分成已經入帳、等入帳、預估三種，金額都是台幣。
// 算法和 App 相同：mobile/lib/screens/stocks/dividend_year.dart。不碰畫面，直接用 node 測試。
import Decimal from 'decimal.js';
import { hasRate, isHeld, type Holding, type Trade } from '../shared/model';
import type { ListedDividend } from '../shared/records';
import { sellable } from '../shared/tradeMath';

export interface DividendYear {
  received: number[]; waiting: number[]; estimated: number[];
  totalReceived: number; totalWaiting: number; totalEstimated: number;
  /** 沒有匯率、沒有算進去的幣別。 */
  missingRates: string[];
}

const rateOf = (stock: Holding | undefined) => (stock && hasRate(stock) ? stock.fxRateToTwd ?? 1 : null);

export function dividendYear({ year, today, dividends, stocks, trades }: {
  year: number; today: string; dividends: readonly ListedDividend[]; stocks: readonly Holding[]; trades: readonly Trade[];
}): DividendYear {
  const byId = new Map(stocks.map((stock) => [stock.id, stock]));
  const received = Array<number>(12).fill(0), waiting = Array<number>(12).fill(0), estimated = Array<number>(12).fill(0);
  const missing = new Set<string>(), paid = new Set<string>();
  const monthOf = (row: { date: string }) => Number(row.date.slice(5, 7)) - 1;
  const cashOf = (row: ListedDividend) => Number(row.cash_dividend ?? 0);
  for (const row of dividends) {
    if (Number(row.date.slice(0, 4)) !== year || !(cashOf(row) > 0)) continue;
    paid.add(`${row.stock_id}:${monthOf(row)}`);
    const stock = byId.get(row.stock_id), currency = row.currency || stock?.currency || 'TWD';
    const rate = currency === 'TWD' ? 1 : rateOf(stock);
    if (rate === null) { missing.add(currency); continue; }
    (row.date > today ? waiting : received)[monthOf(row)] += Math.round(new Decimal(cashOf(row)).mul(rate).toNumber());
  }
  if (year === Number(today.slice(0, 4))) {
    // 還沒發的月份：現在還持有的股票，照去年同一個月每股發的金額估。
    const thisMonth = Number(today.slice(5, 7)) - 1;
    for (const row of dividends) {
      const stock = byId.get(row.stock_id), rate = rateOf(stock);
      if (Number(row.date.slice(0, 4)) !== year - 1 || monthOf(row) < thisMonth || !(cashOf(row) > 0) || !stock || !isHeld(stock) || stock.delisted || rate === null || paid.has(`${row.stock_id}:${monthOf(row)}`)) continue;
      const { held } = sellable(trades.filter((trade) => trade.stock_id === stock.id), dividends.filter((item) => item.stock_id === stock.id), row.date);
      if (!(held > 0)) continue;
      estimated[monthOf(row)] += Math.round(new Decimal(cashOf(row)).mul(stock.totalShares).div(held).mul(rate).toNumber());
    }
  }
  const total = (values: number[]) => values.reduce((sum, value) => sum + value, 0);
  return { received, waiting, estimated, totalReceived: total(received), totalWaiting: total(waiting), totalEstimated: total(estimated), missingRates: [...missing] };
}
