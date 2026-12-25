/**
 * 金額的唯一寫法。規則和手機 App 相同，用 shared/design/money-cases.json 一起測。
 * 畫面上請用 <Money>、<Change>（會跟著「隱藏金額」），只有純文字的地方才直接呼叫這裡。
 */

export type MoneyValue = number | string;
export type MoneySign = 'auto' | 'always' | 'never';

export interface MoneyOptions {
  /** ISO 幣別代碼，沒給就是台幣。 */
  currency?: string;
  /** always：正數也寫「+」；never：不寫正負號。 */
  sign?: MoneySign;
  /** 台幣平常不寫幣別，和外幣放在一起時才設 true。 */
  symbol?: boolean;
}

export interface MoneyParts {
  sign: '' | '+' | '−';
  currency: string;
  digits: string;
}

const MINUS = '−';
const SYMBOLS: Record<string, string> = { TWD: 'NT$', USD: 'US$', JPY: '¥', KRW: '₩' };
const WHOLE_CURRENCIES = new Set(['TWD', 'JPY', 'KRW']);
const formatters = new Map<string, Intl.NumberFormat>();

function digits(value: number, minimum: number, maximum = minimum) {
  const key = `${minimum}-${maximum}`;
  let formatter = formatters.get(key);
  if (!formatter) {
    formatter = new Intl.NumberFormat('zh-TW', {
      minimumFractionDigits: minimum,
      maximumFractionDigits: maximum,
    });
    formatters.set(key, formatter);
  }
  return formatter.format(Math.abs(value));
}

function toNumber(value: MoneyValue) {
  const number = typeof value === 'number' ? value : Number(value);
  return Number.isFinite(number) ? number : 0;
}

/** 四捨五入後變成 0 的數字不寫正負號。 */
function signOf(value: number, written: string, sign: MoneySign): MoneyParts['sign'] {
  if (sign === 'never' || !/[1-9]/.test(written)) return '';
  if (value < 0) return MINUS;
  return sign === 'always' ? '+' : '';
}

function shortDigits(value: number) {
  const whole = Number(digits(value, 0).replaceAll(',', ''));
  if (whole < 10_000) return digits(whole, 0);
  const inWan = digits(whole / 10_000, 0, 1);
  // 9,999.95 萬以上會進位成 10,000 萬，直接寫億。
  if (whole < 100_000_000 && inWan !== '10,000') return `${inWan} 萬`;
  return `${digits(whole / 100_000_000, 0, 2)} 億`;
}

function priceDigits(value: number) {
  const written = digits(value, 2);
  return written.endsWith('.00') ? written.slice(0, -3) : written;
}

/** 把金額拆成正負號、幣別、數字三段，讓幣別可以用比較小的字。 */
export function moneyParts(
  value: MoneyValue,
  { currency = 'TWD', sign = 'auto', symbol = false }: MoneyOptions = {},
  format: 'full' | 'short' | 'price' = 'full',
): MoneyParts {
  const number = toNumber(value);
  const code = currency.trim().toUpperCase() || 'TWD';
  const written = format === 'short'
    ? shortDigits(number)
    : format === 'price'
      ? priceDigits(number)
      : digits(number, WHOLE_CURRENCIES.has(code) ? 0 : 2);
  return {
    sign: signOf(number, written, sign),
    currency: code === 'TWD' && !symbol ? '' : SYMBOLS[code] ?? `${code} `,
    digits: written,
  };
}

/** 完整金額：`−170`、`US$12.50`。 */
export function formatMoney(value: MoneyValue, options?: MoneyOptions) {
  const parts = moneyParts(value, options);
  return parts.sign + parts.currency + parts.digits;
}

/** 放不下時的簡寫：`185.9 萬`、`1.23 億`。旁邊或點開後要看得到完整金額。 */
export function formatShort(value: MoneyValue) {
  const parts = moneyParts(value, {}, 'short');
  return parts.sign + parts.digits;
}

/** 股價與淨值：有小數就寫兩位。 */
export function formatPrice(value: MoneyValue) {
  const parts = moneyParts(value, {}, 'price');
  return parts.sign + parts.digits;
}

/** 百分比只寫大小，方向由 ▲▼ 或正負號表示。 */
export function formatPercent(value: MoneyValue) {
  return `${digits(toNumber(value), 2)}%`;
}
