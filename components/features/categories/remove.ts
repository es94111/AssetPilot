import { ApiResponseError } from '@/lib/clientApi';
import { UnclearReply, type LedgerApi } from '@/lib/saveOnce';
import { CATEGORIES_URL, usedBy, type UsedCategory } from './model';

interface Row { id: string; isFxFee?: boolean; updatedAt?: number }
interface Rule { categoryId: string | null; note?: string; type: string; isActive?: boolean }

/** 還用到這個分類的東西。total 包含子分類的交易。 */
export interface Used { total: number; rules: string[]; plans: string[] }

/** 有些交易不能從這裡改（例如落單的國外刷卡手續費），分類就還不能刪。 */
export class LeftOver extends Error {
  readonly count: number;
  constructor(count: number) {
    super(String(count));
    this.count = count;
  }
}

/** 刪除前先看清楚。交易筆數一定要讀到，其他的讀不到就不寫。 */
export async function findUses(api: LedgerApi, ids: readonly string[], yearMonth: string, words: { unnamed: string; budget: string }): Promise<Used> {
  const mine = (row: { categoryId?: string | null }) => Boolean(row.categoryId && ids.includes(row.categoryId));
  const optional = (url: string) => api.get(url).then((list) => (Array.isArray(list) ? list : []), () => []);
  const [list, rules, budgets, goals] = await Promise.all([
    api.get(CATEGORIES_URL), optional('/api/recurring'), optional(`/api/budgets?yearMonth=${yearMonth}`), optional('/api/goals'),
  ]);
  // 重新讀一次，不用清單上的數字：打開頁面以後可能又記了幾筆。
  const total = Array.isArray(list) ? usedBy(list as UsedCategory[], ids[0]).total : NaN;
  if (!Number.isFinite(total)) throw new UnclearReply();
  return {
    total,
    rules: (rules as Rule[]).filter((rule) => mine(rule) && rule.isActive !== false).map((rule) => rule.note?.trim() || words.unnamed),
    plans: [...(budgets.some(mine) ? [words.budget] : []), ...(goals as { categoryId?: string | null; name: string }[]).filter(mine).map(({ name }) => name)],
  };
}

/**
 * 把交易改到 target，全部改完才刪除。可以重複執行：每次都從還沒改的開始，已經刪掉也算完成。
 * 每一筆都附上看到的版本，別人剛改過的那一批會整批不做。
 */
export async function moveAndDelete(api: LedgerApi, id: string, target: string | null, onProgress: (done: number, left: number) => void = () => {}): Promise<number> {
  let done = 0;
  const tried = new Set<string>();
  while (target) {
    const list = await api.get(`/api/transactions?categoryId=${encodeURIComponent(id)}&limit=500`);
    if (!Array.isArray(list?.items)) throw new UnclearReply();
    // 手續費跟著原交易一起改，不能單獨選。
    const rows = (list.items as Row[]).filter((row) => !row.isFxFee && !tried.has(row.id));
    if (!rows.length) {
      if (Number(list.total) > 0) throw new LeftOver(Number(list.total));
      break;
    }
    onProgress(done, Number(list.total));
    await api.send('POST', '/api/transactions/batch-update', {
      ids: rows.map((row) => row.id), patch: { categoryId: target },
      expected_updated_at: Object.fromEntries(rows.flatMap((row) => (row.updatedAt ? [[row.id, row.updatedAt]] : []))),
    });
    for (const row of rows) tried.add(row.id);
    done += rows.length;
  }
  await api.send('DELETE', `/api/categories/${encodeURIComponent(id)}`).catch((error) => { if (!(error instanceof ApiResponseError && error.status === 404)) throw error; });
  return done;
}
