// 圖表的數字寫法。金額本身的規則在 lib/money.ts。
import { formatMoney, formatPercent, formatPrice, formatShort } from '@/lib/money';

export { formatMoney, formatShort };

const MINUS = '−';
const group = (value: number, digits: number) => value.toLocaleString('en-US', { minimumFractionDigits: digits, maximumFractionDigits: digits });

/** 隱藏金額時固定五個點，不露出位數。 */
export const MASK = '•••••';

/** money：金額。price：每股價格。percent：百分比，圖上寫正負號。 */
export type ValueKind = 'money' | 'price' | 'percent';

export function formatValue(value: number, kind: ValueKind = 'money', currency?: string): string {
  if (kind === 'price') return formatPrice(value);
  if (kind === 'percent') return (value > 0 ? '+' : value < 0 ? MINUS : '') + formatPercent(value);
  return formatMoney(value, { currency });
}

/** 有金額但不到最小單位時寫「< 1」，不要看起來像 0。換算成大面額的幣別時會遇到。 */
export function formatTiny(value: number, currency?: string): string {
  const text = formatMoney(value, { currency });
  if (value <= 0 || /[1-9]/.test(text)) return text;
  return `< ${formatMoney(text.includes('.') ? 0.01 : 1, { currency })}`;
}

/** 座標軸的文字。縮寫後會不準（例如 1.25 萬變成 1.3 萬）就整組改寫完整數字。 */
export function axisLabels(ticks: readonly number[], kind: ValueKind = 'money', currency?: string): string[] {
  if (kind === 'percent') {
    const digits = ticks.some((t) => !Number.isInteger(t)) ? 1 : 0;
    return ticks.map((t) => `${t < 0 ? MINUS : ''}${group(Math.abs(t), digits)}%`);
  }
  if (kind === 'price') return ticks.map(formatPrice);
  const exact = ticks.every((t) => { const size = Math.abs(t); return size < 10_000 || (size < 100_000_000 ? size % 1_000 === 0 : size % 1_000_000 === 0); });
  const foreign = currency && currency.toUpperCase() !== 'TWD';
  return ticks.map((t) => (exact && !(foreign && Math.abs(t) < 10_000) ? formatShort(t) : group(Math.abs(t), 0).replace(/^/, t < 0 ? MINUS : '')));
}
