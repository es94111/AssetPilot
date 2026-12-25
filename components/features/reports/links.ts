import { UNCATEGORIZED, type Child, type Group, type Kind, type Range } from './model';

/** 交易頁的網址。條件和報表的算法相同，點進去的合計才會一樣：只看計入統計的，支出依發票品項分類。 */
function href({ from, to }: Range, kind: Kind, more: Record<string, string> = {}) {
  return `/finance/transactions?${new URLSearchParams({ type: kind, dateFrom: from, dateTo: to, includedInStats: '1', ...more })}`;
}
const source = (kind: Kind): Record<string, string> => (kind === 'expense' ? { categorySource: 'report' } : {});

export const dayHref = (kind: Kind, date: string) => href({ from: date, to: date }, kind);
export const rangeHref = (kind: Kind, range: Range) => href(range, kind);
/** 整個父分類，包含子分類。 */
export const groupHref = (kind: Kind, range: Range, group: Pick<Group, 'id'>) => href(range, kind, { categoryId: group.id, ...source(kind) });
/** 一個子分類；直接記在父分類的只看那些，不含子分類。 */
export const childHref = (kind: Kind, range: Range, group: Pick<Group, 'id'>, child: Child) => href(range, kind, {
  categoryId: child.id || group.id, ...(child.direct && group.id !== UNCATEGORIZED ? { categoryMatch: 'exact' } : {}), ...source(kind),
});
