// 手續費與稅率的設定：畫面上用 % 和「折」，伺服器用小數。不碰畫面，直接用 node 測試。
import Decimal from 'decimal.js';
import { estimateFee, estimateTax, parseNumber, type FeeSettings } from '../shared/tradeMath';

export const FEE_KEYS = ['feeRate', 'feeDiscount', 'feeMinLot', 'feeMinOdd'] as const satisfies readonly (keyof FeeSettings)[];
export const TAX_KEYS = ['sellTaxRateStock', 'sellTaxRateEtf', 'sellTaxRateWarrant', 'sellTaxMin'] as const satisfies readonly (keyof FeeSettings)[];
export const ALL_KEYS = [...FEE_KEYS, ...TAX_KEYS] as const;
type Key = keyof FeeSettings;

/** scale：畫面上的數字是伺服器的幾倍。most：畫面上最多可以填多少，和伺服器的上限相同。 */
export const FIELDS: Record<Key, { scale: number; most: number; unit: 'percent' | 'zhe' | 'yuan' }> = {
  feeRate: { scale: 100, most: 2, unit: 'percent' }, feeDiscount: { scale: 10, most: 10, unit: 'zhe' },
  feeMinLot: { scale: 1, most: 1000, unit: 'yuan' }, feeMinOdd: { scale: 1, most: 1000, unit: 'yuan' },
  sellTaxRateStock: { scale: 100, most: 2, unit: 'percent' }, sellTaxRateEtf: { scale: 100, most: 2, unit: 'percent' },
  sellTaxRateWarrant: { scale: 100, most: 2, unit: 'percent' }, sellTaxMin: { scale: 1, most: 100, unit: 'yuan' },
};
export type FeeDraft = Record<Key, string>;

/** GET /api/stock-settings。少了任何一項就當成讀不到，不能拿預設值代替。 */
export function asFees(data: unknown): FeeSettings | null {
  const reply = data as Partial<FeeSettings> | null;
  return reply && ALL_KEYS.every((key) => Number.isFinite(reply[key])) ? reply as FeeSettings : null;
}

export const shown = (key: Key, value: number) => new Decimal(value).mul(FIELDS[key].scale).toFixed();
export const feeDraft = (settings: FeeSettings) => Object.fromEntries(ALL_KEYS.map((key) => [key, shown(key, settings[key])])) as FeeDraft;

export type FeeError = 'number' | 'positive' | 'range' | 'whole';
export function feeError(key: Key, text: string): FeeError | null {
  const value = parseNumber(text), { scale, most } = FIELDS[key];
  if (value === null) return 'number';
  // 手續費率與折扣是 0 時伺服器不接受。
  if ((key === 'feeRate' || key === 'feeDiscount') && value === 0) return 'positive';
  if (scale === 1 && !Number.isInteger(value)) return 'whole';
  return value > most ? 'range' : null;
}

/** 填得都對才有結果。 */
export function readFees(draft: FeeDraft): FeeSettings | null {
  if (ALL_KEYS.some((key) => feeError(key, draft[key]))) return null;
  return Object.fromEntries(ALL_KEYS.map((key) => [key, new Decimal(parseNumber(draft[key])!).div(FIELDS[key].scale).toNumber()])) as unknown as FeeSettings;
}

export const EXAMPLE = 100_000;
/** 成交十萬元的一般股票，手續費與賣出的交易稅各多少。看得出有沒有填錯位數。 */
export function feeExample(settings: FeeSettings) {
  const sale = { shares: 1000, price: EXAMPLE / 1000, market: 'TW', stockType: 'stock', symbol: '2330', date: '2026-01-02' } as const;
  return { fee: estimateFee(sale, settings), tax: estimateTax(sale, settings) };
}
