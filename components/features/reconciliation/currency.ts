import { formatPrice } from '@/lib/money';
import type { AccountOption } from './types';

/** 台幣平常只寫整數，對帳要看得到銀行的幾角幾分。 */
export const exact = formatPrice;

/** 台幣帳只記整數，伺服器的算法是先取兩位小數再四捨五入。 */
export const wholeTwd = (value: number) => Math.floor(Math.round(value * 100) / 100 + 0.5);

const codeOf = (value?: string | null) => (value || 'TWD').trim().toUpperCase();

/**
 * 明細的金額是哪一種錢，分不出來時是空字串，要請人選。
 *
 * OFX 有寫幣別。CSV 沒有，伺服器一律當成台幣；OFX 沒寫時也是。所以寫著台幣時還要看帳戶：
 * 外幣帳戶的明細可能是外幣，也可能是換算好的台幣。
 */
export function statementCurrency(session: { currency?: string; accountId?: string | null }, accounts: readonly AccountOption[] | null): string {
  const written = codeOf(session.currency);
  if (written !== 'TWD') return /^[A-Z]{3}$/.test(written) ? written : '';
  if (!accounts) return '';
  const asked = session.accountId ? accounts.filter(({ id }) => id === session.accountId) : accounts;
  return (asked.length || !session.accountId) && asked.every(({ currency }) => codeOf(currency) === 'TWD') ? 'TWD' : '';
}

const COMMON = ['TWD', 'USD', 'JPY', 'EUR', 'CNY', 'HKD', 'GBP', 'AUD', 'CAD', 'SGD', 'KRW', 'THB'];
export const currencyChoices = (current: string, accounts: readonly AccountOption[] | null) => [...new Set([...(current ? [current] : []), ...(accounts ?? []).map(({ currency }) => codeOf(currency)), ...COMMON])];
