'use client';

import type { ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Money, type MoneyProps } from '@/components/ui/Money';
import { currencyWord } from '@/lib/currencyName';
import { cn } from '@/lib/utils';
import { isDate, dayName, type Holding } from './model';

const toneOf = (value: number) => (value > 0 ? 'text-up' : value < 0 ? 'text-down' : 'text-text');

/** 損益金額：一定寫正負號，顏色跟著漲跌設定。不知道時是「—」，不會寫成 0。旁邊的百分比用 <Change>。 */
export function Gain({ value, plain, className, ...props }: { value: number | null | undefined; /** 不上色，放在等式裡用。 */ plain?: boolean } & Omit<MoneyProps, 'value' | 'kind' | 'sign'>) {
  const missing = value === null || value === undefined;
  return <Money {...props} value={value} sign="always" className={cn(!missing && !plain && toneOf(Math.abs(value) < 0.005 ? 0 : value), className)} />;
}

/** 股數最多寫到小數四位，整數不寫小數。 */
export const formatShares = (shares: number) => shares.toLocaleString('zh-TW', { maximumFractionDigits: 4 });

/** 「買進」，外幣寫成「買進（美元）」。同一個字出現兩次時才分得出來。 */
export function useCurrencyLabel() {
  const { t } = useT();
  return (key: string, currency: string) => (currency === 'TWD' ? t(key) : t('ui.invest.inCurrency', { name: t(key), currency: currencyWord(currency) ?? currency }));
}

/** 「今天」「週五」「12/18」。 */
export function useDayName(today: string) {
  const { t } = useT();
  return (date: string | null | undefined) => {
    if (!isDate(date)) return '';
    const day = dayName(date, today);
    return day.kind === 'today' ? t('ui.invest.today') : day.kind === 'weekday' ? t(`ui.invest.weekday.${day.day}`) : day.text;
  };
}

/** 小標籤：美股、ETF、已下市。台股的一般股票最常見，不寫。 */
export function StockTags({ stock, className }: { stock: Pick<Holding, 'market' | 'stockType' | 'delisted'>; className?: string }) {
  const { t } = useT();
  const tags = [
    stock.market === 'US' && t('features.stocks.common.marketUs'),
    stock.stockType === 'etf' && t('features.stocks.common.stockType.etf'),
    stock.stockType === 'warrant' && t('features.stocks.common.stockType.warrant'),
  ].filter(Boolean);
  if (!tags.length && !stock.delisted) return null;
  return (
    <span className={cn('inline-flex flex-wrap gap-1 align-middle', className)}>
      {tags.map((tag) => <span key={String(tag)} className="type-tiny rounded-tag bg-surface2 px-1.5 py-px whitespace-nowrap text-text2 forced-colors:border">{tag}</span>)}
      {stock.delisted && <span className="type-tiny rounded-tag bg-warn-soft px-1.5 py-px whitespace-nowrap text-warn forced-colors:border">{t('ui.invest.delisted')}</span>}
    </span>
  );
}

/** 個股標題：名稱、代號、標籤。名稱很長會換行，不會被切掉。 */
export function StockTitle({ stock, as: Tag = 'h2', className }: { stock: Pick<Holding, 'name' | 'symbol' | 'market' | 'stockType' | 'delisted'>; as?: 'h2' | 'h3' | 'p'; className?: string }) {
  return (
    <div className={cn('flex min-w-0 flex-wrap items-baseline gap-x-2 gap-y-1', className)}>
      <Tag className="type-section min-w-0 text-[1.25rem]! leading-7! [overflow-wrap:anywhere]">
        {stock.name || stock.symbol}
        {stock.name && stock.name !== stock.symbol && <span className="ms-2 text-base font-normal text-text2 tabular-nums">{stock.symbol}</span>}
      </Tag>
      <StockTags stock={stock} className="self-center" />
    </div>
  );
}

/** 標籤在上、數字在下的一格。放在 <dl> 裡。 */
export function Fact({ label, children, note }: { label: ReactNode; children: ReactNode; note?: ReactNode }) {
  return (
    <div className="min-w-0">
      <dt className="type-sub text-text2">{label}</dt>
      <dd className="type-amount-row min-w-0 [overflow-wrap:anywhere]">{children}</dd>
      {note && <dd className="type-sub text-text2">{note}</dd>}
    </div>
  );
}
