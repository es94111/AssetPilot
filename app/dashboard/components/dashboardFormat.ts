import { localeTag } from '@/lib/i18n/localeTag';

export function fmtDate(value: string, locale: string) {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value || '');
  if (!match) return value;
  return new Intl.DateTimeFormat(localeTag(locale), {
    year: 'numeric',
    month: 'short',
    day: 'numeric',
    timeZone: 'UTC',
  }).format(new Date(Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3]))));
}

export function percentOf(total: number, value: number) {
  if (!total) return 0;
  return Math.max(4, Math.round((value / total) * 100));
}

export function percentLabel(total: number, value: number) {
  return total ? `${((value / total) * 100).toFixed(1)}%` : '0.0%';
}

export function dashboardMonthRange(yearMonth: string) {
  const [year, month] = yearMonth.split('-').map(Number);
  const lastDay = new Date(year, month, 0).getDate();
  return { from: `${yearMonth}-01`, to: `${yearMonth}-${String(lastDay).padStart(2, '0')}` };
}

export function transactionHref(
  yearMonth: string,
  filter: { type?: 'income' | 'expense'; categoryId?: string; exactCategory?: boolean },
) {
  const { from, to } = dashboardMonthRange(yearMonth);
  const params = new URLSearchParams({ dateFrom: from, dateTo: to, includedInStats: '1' });
  if (filter.type) params.set('type', filter.type);
  if (filter.categoryId) {
    params.set('categoryId', filter.categoryId);
    // A parent's "（其他）" row covers only transactions booked directly on the parent.
    if (filter.exactCategory) params.set('categoryMatch', 'exact');
    if (filter.type === 'expense') params.set('categorySource', 'report');
  }
  return `/finance/transactions?${params}`;
}

export function comparisonTransactionHref(
  type: 'income' | 'expense',
  categoryId: string | null,
  dateFrom: string,
  dateTo: string
) {
  const params = new URLSearchParams({ type, dateFrom, dateTo, includedInStats: '1' });
  if (categoryId) params.set('categoryId', categoryId);
  else params.set('categoryId', '__uncategorized__');
  if (type === 'expense') params.set('categorySource', 'report');
  return `/finance/transactions?${params}`;
}

export function groupCategoryRows(rows: any[], uncategorizedLabel: string) {
  const groups = new Map<string, any>();
  rows.forEach((row, index) => {
    const parentName = row.parentName || row.name || uncategorizedLabel;
    const parentId = row.parentId || `parent-${parentName}-${index}`;
    if (!groups.has(parentId)) {
      groups.set(parentId, {
        parentId,
        parentName,
        filterId: row.parentId || row.categoryId || '__uncategorized__',
        parentColor: row.parentColor || row.color || 'var(--text-muted)',
        total: 0,
        children: [],
      });
    }
    const group = groups.get(parentId);
    const amount = Number(row.total) || 0;
    group.total += amount;
    group.children.push({
      name: row.name || parentName,
      color: row.color || row.parentColor || 'var(--text-muted)',
      total: amount,
    });
  });
  return Array.from(groups.values()).sort((a, b) => b.total - a.total);
}
