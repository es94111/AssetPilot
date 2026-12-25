// tests/e2e/support/portfolio.ts — 投資總覽的假持股
//
// 漲跌、匯率、下市這些狀態不能靠外部報價產生，用固定格式的回應代替 GET /api/stocks。
import type { Page, Route } from '@playwright/test';

/** 2026-12-20（週日）臺北 10:00。前一個交易日是 12 月 18 日，週五。 */
export const SUNDAY = new Date('2026-12-20T02:00:00Z');
export const FRIDAY = '2026-12-18';

type Fields = Record<string, unknown> & { totalShares?: number; currentPrice?: number; totalCost?: number; fxRateToTwd?: number };

/** 一檔持股。市值、損益照股數、股價和成本算，賣出費用當成 0，數字才好對。 */
export function holding(symbol: string, name: string, fields: Fields = {}) {
  const { totalShares = 1000, currentPrice = 100, totalCost = 90_000, fxRateToTwd: rate = 1 } = fields;
  const marketValue = totalShares * currentPrice, profit = marketValue - totalCost;
  return {
    id: `fake-${symbol}`, symbol, name, market: 'TW', currency: 'TWD', stockType: 'stock', note: '', delisted: false,
    totalShares, currentPrice, avgCost: totalShares ? totalCost / totalShares : 0, totalCost, totalCostTwd: totalCost * rate,
    marketValue, marketValueTwd: marketValue * rate, estSellFee: 0, estSellTax: 0, estimatedNet: marketValue,
    estimatedProfit: profit, estimatedProfitTwd: profit * rate, returnRate: totalCost ? (profit / totalCost) * 100 : 0,
    realizedPL: 0, realizedPLTwd: 0, totalDividend: 0, totalDividendTwd: 0, dividendMonths: [], fxRateToTwd: rate,
    previousClose: currentPrice, dayChange: 0, dayChangePercent: 0, dayGainTwd: 0 as number | null, quoteDate: FRIDAY, updatedAt: SUNDAY.getTime(), ...fields,
  };
}
export type FakeHolding = ReturnType<typeof holding>;

/** 三檔：賺的、賠的、美股。帳面 29,000、已賣出 -1,500、股利 3,200，總報酬 30,700。 */
export const threeHoldings = () => [
  // 其中有今天才買的，所以今天賺賠不是 25 × 100。
  holding('2330', '台積電', { dayGainTwd: 1800, totalShares: 100, currentPrice: 1465.5, totalCost: 116_550, dayChange: 25, dayChangePercent: 1.74, totalDividend: 3200, totalDividendTwd: 3200 }),
  holding('2603', '長榮', { totalShares: 1000, currentPrice: 180, totalCost: 197_000, dayChange: -1.9, dayChangePercent: -1.05, realizedPL: -1500, realizedPLTwd: -1500 }),
  holding('AAPL', 'Apple', { market: 'US', currency: 'USD', totalShares: 5, currentPrice: 280, totalCost: 900, fxRateToTwd: 32, dayChange: -1, dayChangePercent: -0.35 }),
];

export const portfolioOf = (stocks: FakeHolding[], summary: Record<string, unknown> = {}) => ({
  stocks,
  portfolioSummary: {
    totalMarketValue: stocks.reduce((sum, stock) => sum + stock.marketValueTwd, 0), totalCost: stocks.reduce((sum, stock) => sum + stock.totalCostTwd, 0),
    totalDividendTwd: stocks.reduce((sum, stock) => sum + stock.totalDividendTwd, 0), realizedTwd: stocks.reduce((sum, stock) => sum + (stock.realizedPLTwd ?? 0), 0),
    dayChangeTwd: 440, dayChangePercent: 0.12, dayChangeComplete: true, dayDate: FRIDAY, totalReturnTwd: null, ...summary,
  },
});

/** 用假的持股打開投資總覽。買賣與股利紀錄預設是空的，股價歷史是一條往上的線。 */
export async function openPortfolio(page: Page, answer: unknown | ((route: Route) => unknown), path = '/stocks/portfolio') {
  await page.route((url) => url.pathname === '/api/stocks', (route) => (typeof answer === 'function' ? answer(route) : route.fulfill({ json: answer })));
  await page.route(/\/api\/stock-(transactions|dividends)\?/, (route) => route.fulfill({ json: [] }));
  await page.route(/\/api\/stocks\/[^/]+\/history/, (route) => route.fulfill({ json: { transactions: [], candles: candles() } }));
  await page.goto(path);
}

export function candles(days = 260, last = 1465.5) {
  const end = Date.parse(`${FRIDAY}T00:00:00Z`);
  return Array.from({ length: days }, (_, i) => {
    const close = last - (days - 1 - i);
    return { date: new Date(end - (days - 1 - i) * 86_400_000).toISOString().slice(0, 10), open: close, high: close + 2, low: close - 2, close, volume: 1000 };
  });
}
