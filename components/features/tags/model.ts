import { AUTO, GREY } from '../categories/model';

export interface Tag { id: string; name: string; color: string; isActive: boolean; usageCount: number }
export interface Totals { expense: number; income: number; count: number }
export interface TagStats {
  perTag: (Totals & { tagId: string })[];
  combined: Totals;
  crossAnalysis: (Totals & { month: string; categoryId: string | null })[];
}

/** 和伺服器的 NameMaxLength 相同。 */
export const NAME_MAX = 30;
/** 沒選過顏色的標籤存的是分類的舊預設色，這裡當成灰色。 */
export const tagColor = (color: string | null | undefined) => (!color || color.toLowerCase() === AUTO ? GREY : color.toLowerCase());

/** 和伺服器一樣，全形半形、大小寫、多餘空白不同也算同名。 */
export const nameKey = (name: string) => name.normalize('NFKC').trim().replace(/\s+/g, ' ').toLowerCase();
export const tagNameTaken = (tags: readonly Tag[], id: string, name: string) => tags.some((tag) => tag.id !== id && nameKey(tag.name) === nameKey(name));

export const tagHref = (id: string) => `/finance/transactions?${new URLSearchParams({ tagIds: id })}`;

export function statsUrl({ from, to, ids, all }: { from: string; to: string; ids: readonly string[]; all: boolean }) {
  const query = new URLSearchParams({ ...(from && { dateFrom: from }), ...(to && { dateTo: to }), ...(ids.length && { tagIds: ids.join(','), tagMode: all && ids.length > 1 ? 'all' : 'any' }) });
  return `/api/tags/stats${query.size ? `?${query}` : ''}`;
}

export interface Month extends Totals { month: string; rows: TagStats['crossAnalysis'] }
/** 依月份由新到舊，每個月裡金額大的在前面。 */
export function byMonth(cross: TagStats['crossAnalysis']): Month[] {
  const months = new Map<string, Month>();
  for (const row of cross) {
    const month = months.get(row.month) ?? { month: row.month, expense: 0, income: 0, count: 0, rows: [] };
    month.expense += row.expense;
    month.income += row.income;
    month.count += row.count;
    month.rows.push(row);
    months.set(row.month, month);
  }
  const size = (row: Totals) => Math.max(row.expense, row.income);
  return [...months.values()].sort((a, b) => b.month.localeCompare(a.month)).map((month) => ({ ...month, rows: month.rows.sort((a, b) => size(b) - size(a)) }));
}
