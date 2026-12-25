/**
 * 記一筆選帳戶的順序，規則和手機 App 相同，兩邊用 shared/design/account-order-cases.json 同一份例子測試。
 *
 * 1. 最近 30 天（含今天）自己記過的支出與收入，用越多次的帳戶越前面。
 *    轉帳、手續費、固定收支和未來的都不算，那些不是當下選的。
 * 2. 次數相同或沒有用過的，照傳進來的順序。
 * 3. 證券交割戶一律放最後，用過也一樣。
 */
import { addCalendarDays } from './calendarDates';

export const ACCOUNT_DAYS = 30;

export interface AccountUseRow {
  type: string;
  date: string;
  accountId?: string | null;
  isFxFee?: boolean;
  sourceRecurringId?: string | null;
}

/** 每個帳戶在最近 30 天用了幾次。 */
export function countAccountUses(rows: readonly AccountUseRow[], today: string): Record<string, number> {
  const from = addCalendarDays(today, -ACCOUNT_DAYS) ?? today;
  const uses: Record<string, number> = {};
  for (const { type, date, accountId, isFxFee, sourceRecurringId } of rows) {
    if (!accountId || (type !== 'expense' && type !== 'income') || isFxFee || sourceRecurringId || date < from || date > today) continue;
    uses[accountId] = (uses[accountId] ?? 0) + 1;
  }
  return uses;
}

export function orderAccounts<T extends { id: string; category?: string }>(accounts: readonly T[], uses: Record<string, number> = {}): T[] {
  const last = (account: T) => Number(account.category === 'securities');
  // sort 不會打亂同分的順序。
  return [...accounts].sort((a, b) => last(a) - last(b) || (uses[b.id] ?? 0) - (uses[a.id] ?? 0));
}
