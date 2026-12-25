// 首頁連到其他頁的網址。交易頁與報表頁用查詢字串接收篩選。

export function monthRange(yearMonth: string) {
  const [year, month] = yearMonth.split('-').map(Number);
  const last = new Date(Date.UTC(year, month, 0)).getUTCDate();
  return { from: `${yearMonth}-01`, to: `${yearMonth}-${String(last).padStart(2, '0')}` };
}

type Kind = 'income' | 'expense';

/** 這段期間裡計入統計的收支，金額加起來和首頁相同。categoryId 是 null 代表沒有分類的。 */
export function transactionsHref({ from, to }: { from: string; to: string }, type?: Kind, categoryId?: string | null) {
  const params = new URLSearchParams({ dateFrom: from, dateTo: to, includedInStats: '1' });
  if (type) params.set('type', type);
  if (categoryId !== undefined) {
    params.set('categoryId', categoryId ?? '__uncategorized__');
    if (type === 'expense') params.set('categorySource', 'report');
  }
  return `/finance/transactions?${params}`;
}

/** 打開這一筆的明細，後面的清單是它所在的月份。看本月時不帶日期，和平常打開交易頁相同。 */
export function transactionHref(id: string, yearMonth: string | null) {
  const range = yearMonth ? monthRange(yearMonth) : null;
  return `/finance/transactions?${new URLSearchParams({ ...(range ? { dateFrom: range.from, dateTo: range.to } : {}), tx: id })}`;
}

export function reportsHref(yearMonth: string) {
  const { from, to } = monthRange(yearMonth);
  return `/finance/reports?${new URLSearchParams({ period: 'custom', from, to })}`;
}
