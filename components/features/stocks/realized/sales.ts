// 已賣出損益的合計與分組。算法和 App 相同：mobile/lib/screens/stocks/profit_tab.dart。不碰畫面，直接用 node 測試。
import { hasRate, type Holding } from '../shared/model';
import { sum } from '../shared/tradeMath';

/** GET /api/stock-realized-pl 的一筆賣出。 */
export interface Sale {
  transactionId: string; sellDate: string; stockId: string; market: string; currency: string; symbol: string; name: string;
  shares: number; sellPrice: number; costPrice: number; feeAndTax: number; totalCost: number; totalCostTwd: number;
  realizedPL: number;
  /** 沒有匯率時伺服器會用 1 換算，要先用 withRates 換成 null。 */
  realizedPLTwd: number | null;
  returnRate: number;
}
export function asSales(data: unknown): Sale[] | null {
  const entries = (data as { entries?: unknown } | null)?.entries;
  return Array.isArray(entries) ? entries as Sale[] : null;
}

/** 沒有匯率的外幣不知道是多少台幣，不能當成 1 比 1。 */
export function withRates(sales: readonly Sale[], stocks: readonly Holding[]): Sale[] {
  const rated = new Set(stocks.filter(hasRate).map((stock) => stock.id));
  return sales.map((sale) => (sale.currency === 'TWD' || rated.has(sale.stockId) ? sale : { ...sale, realizedPLTwd: null }));
}

export interface SaleTotal {
  count: number;
  /** 約當台幣，和清單上的加起來一樣。都沒有匯率時是 null。 */
  profit: number | null;
  /** 原幣合計，只有一種幣別時才有。 */
  own: { value: number; currency: string } | null;
  /** 報酬率：一種幣別用原幣算；好幾種幣別都有匯率時用台幣算。沒有成本時是 null。 */
  rate: number | null;
  missing: string[];
}

export function totalOf(sales: readonly Sale[]): SaleTotal {
  const known = sales.filter((sale) => sale.realizedPLTwd !== null);
  const missing = [...new Set(sales.filter((sale) => sale.realizedPLTwd === null).map((sale) => sale.currency))];
  const currencies = new Set(sales.map((sale) => sale.currency));
  const profit = sales.length && !known.length ? null : sum(...known.map((sale) => sale.realizedPLTwd as number));
  const own = currencies.size === 1 ? { value: sum(...sales.map((sale) => sale.realizedPL)), currency: sales[0].currency } : null;
  const [gain, cost] = own ? [own.value, sum(...sales.map((sale) => sale.totalCost))] : missing.length ? [0, 0] : [profit ?? 0, sum(...sales.map((sale) => sale.totalCostTwd))];
  return { count: sales.length, profit, own, rate: cost > 0 ? (gain / cost) * 100 : null, missing };
}

export interface SaleGroup { id: string; sales: Sale[]; total: SaleTotal }
/** 依個股時賺最多的在前、賠最多的在後，沒有匯率的在最後；依年份時新的在前。 */
export function groupSales(sales: readonly Sale[], by: 'stock' | 'year'): SaleGroup[] {
  const groups = new Map<string, Sale[]>();
  for (const sale of sales) {
    const id = by === 'stock' ? sale.stockId : sale.sellDate.slice(0, 4);
    groups.set(id, [...(groups.get(id) ?? []), sale]);
  }
  const rows = [...groups].map(([id, list]) => ({ id, sales: list, total: totalOf(list) }));
  if (by === 'year') return rows.sort((a, b) => b.id.localeCompare(a.id));
  return rows.sort((a, b) => (b.total.profit ?? -Infinity) - (a.total.profit ?? -Infinity));
}
