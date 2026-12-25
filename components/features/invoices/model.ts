import type { InvoiceSummary } from '@/types/api';

/** 發票兩個月一期，月份用雙數月：115 年 11–12 月是 `11512`，和伺服器同步時用的寫法相同。 */
export function periodOf(date: string): string {
  const [year, month] = date.split('-').map(Number);
  return `${year - 1911}${String(month + (month % 2)).padStart(2, '0')}`;
}

export function periodParts(period: string) {
  const month = Number(period.slice(-2));
  return { year: Number(period.slice(0, -2)), from: month - 1, to: month };
}

/** 這一期的第一天，YYYY-MM-DD。清單由新到舊，讀到比它早的就可以停。 */
export function periodStart(period: string): string {
  const { year, from } = periodParts(period);
  return `${year + 1911}-${String(from).padStart(2, '0')}-01`;
}

/** 從今天這一期往前數 count 期。 */
export function recentPeriods(today: string, count: number): string[] {
  let { year, to } = periodParts(periodOf(today));
  return Array.from({ length: count }, () => {
    const period = `${year}${String(to).padStart(2, '0')}`;
    to -= 2;
    if (to === 0) { to = 12; year -= 1; }
    return period;
  });
}

/** `AB-00150120`。 */
export const numberText = (value: string) => value.replace(/^([A-Z]{2})(\d{8})$/, '$1-$2');

/** 店名、號碼、金額，任一個符合就算。空白分開的每個字都要找得到。 */
export function matchesSearch(invoice: InvoiceSummary, query: string): boolean {
  const words = query.toLowerCase().replace(/(\d),(?=\d)/g, '$1').split(/\s+/).filter(Boolean);
  const text = [invoice.sellerName, invoice.invoiceNumber, numberText(invoice.invoiceNumber), invoice.invoiceTotal].join(' ').toLowerCase();
  return words.every((word) => text.includes(word));
}

type Binding = Pick<InvoiceSummary, 'bindingStatus' | 'fullyVoucherCovered' | 'ignored'>;
/** 等使用者決定的發票，和伺服器的 counts.pending、首頁與鈴鐺的數字用同一個規則。 */
export const isPending = (invoice: Binding) => invoice.bindingStatus === 'unlinked' && !invoice.fullyVoucherCovered && !invoice.ignored;

/** 交易清單的一筆，只列出找候選用得到的欄位。 */
export interface Expense {
  id: string; date: string; amount: number; type: string; currency?: string; note?: string;
  accountId?: string | null; categoryId?: string | null; isFxFee?: boolean; linkedInvoice?: unknown;
}

export type MatchTier = 'exact' | 'days' | 'amount';
export interface Match {
  expense: Expense;
  /** exact：同一天、金額一樣。days：金額一樣，差幾天。amount：同一天，金額不同。 */
  tier: MatchTier;
  /** 記帳比發票晚幾天，負數是早。 */
  days: number;
  /** 記帳比發票多多少，負數是少，可能用了折抵。 */
  off: number;
  sameShop: boolean;
}

/** 記帳日可能晚幾天：刷卡入帳、事後補記。 */
export const DAYS_BEFORE = 3;
export const DAYS_AFTER = 7;
const DAY = 86_400_000;
export const shiftDate = (date: string, days: number) => new Date(Date.parse(`${date}T00:00:00Z`) + days * DAY).toISOString().slice(0, 10);
const plain = (text: string) => text.toLowerCase().replace(/[\s\p{P}\p{S}]|股份|有限|公司|分公司|門市|店$/gu, '');

/**
 * 這張發票最可能是哪幾筆支出，最像的在前面。只提出理由說得出來的：金額一樣，或同一天而且金額相差不到三成。
 * 已經有發票、外幣、手續費與有小數的支出都不能綁，和伺服器的規則相同。
 */
export function findMatches(invoice: Pick<InvoiceSummary, 'issueDate' | 'invoiceTotal' | 'sellerName'>, expenses: readonly Expense[]): Match[] {
  const shop = plain(invoice.sellerName);
  const found: Match[] = [];
  for (const expense of expenses) {
    const amount = Number(expense.amount);
    if (expense.type !== 'expense' || (expense.currency ?? 'TWD') !== 'TWD' || expense.isFxFee || expense.linkedInvoice) continue;
    if (!Number.isInteger(amount) || amount <= 0) continue;
    const days = Math.round((Date.parse(expense.date) - Date.parse(invoice.issueDate)) / DAY);
    if (days < -DAYS_BEFORE || days > DAYS_AFTER) continue;
    const off = amount - invoice.invoiceTotal;
    const tier = off === 0 ? (days === 0 ? 'exact' : 'days') : days === 0 && Math.abs(off) <= invoice.invoiceTotal * 0.3 ? 'amount' : null;
    if (!tier) continue;
    const note = plain(expense.note ?? '');
    found.push({ expense, tier, days, off, sameShop: shop.length > 1 && note.length > 1 && (note.includes(shop) || shop.includes(note)) });
  }
  const order: MatchTier[] = ['exact', 'days', 'amount'];
  return found.sort((a, b) => order.indexOf(a.tier) - order.indexOf(b.tier) || Number(b.sameShop) - Number(a.sameShop)
    || Math.abs(a.days) - Math.abs(b.days) || Math.abs(a.off) - Math.abs(b.off));
}

/** 只有一筆最像的才算「最可能」。兩筆一樣像時不能替人決定。 */
export function standsOut([first, second]: readonly Match[]): boolean {
  if (!first) return false;
  if (!second) return first.tier !== 'amount' || first.sameShop;
  return first.tier !== second.tier ? first.tier === 'exact' : first.sameShop && !second.sameShop;
}

/** 相鄰的發票依期別分組，順序不變。 */
export function groupByPeriod<T extends { issueDate: string }>(invoices: readonly T[]): { period: string; invoices: T[] }[] {
  const groups: { period: string; invoices: T[] }[] = [];
  for (const invoice of invoices) {
    const period = periodOf(invoice.issueDate);
    const last = groups.at(-1);
    if (last?.period === period) last.invoices.push(invoice);
    else groups.push({ period, invoices: [invoice] });
  }
  return groups;
}

/** 決定好一張之後接著看哪一張：後面的第一張，沒有就回到最前面。 */
export function nextAfter(ids: readonly string[], id: string): string | null {
  const at = ids.indexOf(id);
  return ids[at + 1] ?? ids.find((other) => other !== id) ?? null;
}
