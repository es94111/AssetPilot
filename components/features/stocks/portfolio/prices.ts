import type { LedgerApi } from '../shared/ledgerApi';
import type { Holding } from '../shared/model';

interface Quote { stockId: string; status: string; currentPrice: unknown }
export interface PriceResult { updated: Holding[]; failed: Holding[] }

/** 更新股價，由伺服器去查。查不到的保留原本的價格，並回報是哪幾檔。下市的不查。 */
export async function updatePrices(api: LedgerApi, stocks: readonly Holding[]): Promise<PriceResult> {
  const wanted = stocks.filter((stock) => !stock.delisted);
  if (!wanted.length) return { updated: [], failed: [] };
  const found = await api.post('/api/stocks/batch-fetch', { stockIds: wanted.map((stock) => stock.id) });
  if (!Array.isArray(found?.results)) throw new Error('unexpected response');
  const updates = (found.results as Quote[]).filter((item) => item.status === 'ok' && Number(item.currentPrice) > 0).map((item) => ({ stockId: item.stockId, currentPrice: Number(item.currentPrice) }));
  if (updates.length) {
    const reply = await api.post('/api/stocks/batch-price', { updates });
    if (reply?.ok !== true) throw new Error('unexpected response');
  }
  const done = new Set(updates.map((update) => update.stockId));
  return { updated: wanted.filter((stock) => done.has(stock.id)), failed: wanted.filter((stock) => !done.has(stock.id)) };
}
