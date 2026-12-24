import { localeTag } from '@/lib/i18n/localeTag';

const number = (value: number | string | null | undefined) => {
  const n = Number(value);
  return Number.isFinite(n) ? n : 0;
};

function write(value: number, currency: string, locale: string, digits: number) {
  const symbol = currency === 'TWD' ? 'NT$' : '$';
  const magnitude = Math.abs(value).toLocaleString(localeTag(locale), { minimumFractionDigits: digits, maximumFractionDigits: digits });
  // 四捨五入後是 0 就不寫負號。負號一律放在貨幣符號前面。
  const negative = value < 0 && /[1-9]/.test(magnitude);
  return `${negative ? '-' : ''}${symbol} ${magnitude}`;
}

const code = (currency: string | null | undefined) => String(currency || 'TWD').trim().toUpperCase();

/** 金額：市值、損益、股利、手續費。台幣取整數，外幣兩位小數。 */
export function stockMoney(value: number | string | null | undefined, currency: string | null | undefined, locale: string) {
  return write(number(value), code(currency), locale, code(currency) === 'TWD' ? 0 : 2);
}

/** 每股價格：股價、均價。台股也有小數（68.4、22.85），不能像金額一樣取整數。 */
export function sharePrice(value: number | string | null | undefined, currency: string | null | undefined, locale: string) {
  const n = number(value);
  return write(n, code(currency), locale, code(currency) === 'TWD' && Number.isInteger(Math.round(n * 100) / 100) ? 0 : 2);
}

/** 損益：正數加上 + 號。 */
export function stockGain(value: number | string | null | undefined, currency: string | null | undefined, locale: string) {
  const text = stockMoney(value, currency, locale);
  return number(value) > 0 ? `+${text}` : text;
}
