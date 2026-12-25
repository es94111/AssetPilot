'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { Money } from '@/components/ui/Money';
import { formatPercent, type MoneyValue } from '@/lib/money';
import { cn } from '@/lib/utils';

export interface ChangeProps {
  /** 漲跌金額，可以是 null。只想顯示百分比就不要給。 */
  value?: MoneyValue | null;
  /** 漲跌百分比，例如 -3.81。 */
  percent?: MoneyValue | null;
  currency?: string;
  symbol?: boolean;
  /** 金額的寫法。股價漲跌用 price。 */
  format?: 'full' | 'short' | 'price';
  /** 加淡色底，放在大數字旁邊時用。 */
  tag?: boolean;
  className?: string;
}

/**
 * 漲跌專用，寫成「+15,680 ▲1.11%」，和 App 的 ApChange 相同。方向同時用符號、顏色與報讀文字表示，不只靠顏色。
 * 紅漲綠跌或綠漲紅跌由設定決定，這裡不用判斷。收入與支出請用 <Money>。
 */
export function Change({ value, percent, currency, symbol, format = 'full', tag = false, className }: ChangeProps) {
  const { t } = useT();
  const noValue = value === null || value === undefined || value === '';
  const noPercent = percent === null || percent === undefined || percent === '';
  if (noValue && noPercent) return <span className={cn('text-text3', className)}>—</span>;

  const amount = Number(noValue ? percent : value);
  const direction = amount > 0 ? 'up' : amount < 0 ? 'down' : 'flat';
  return (
    <span
      data-direction={direction}
      className={cn(
        'inline-flex items-baseline whitespace-nowrap tabular-nums',
        direction === 'up' && 'text-up',
        direction === 'down' && 'text-down',
        direction === 'flat' && 'text-text2',
        tag && 'type-tiny items-center rounded-tag px-2 py-0.5 font-semibold',
        tag && { up: 'bg-up-soft', down: 'bg-down-soft', flat: 'bg-surface2' }[direction],
        className,
      )}
    >
      <span className="sr-only">{t(`ui.core.${direction}`)}</span>
      {!noValue && <Money value={value} sign="always" currency={currency} symbol={symbol} format={format} />}
      {!noPercent && (
        <span className={cn('inline-flex items-baseline', !noValue && 'ms-[0.5em]')}>
          {direction !== 'flat' && <i className="ui-tri" data-down={direction === 'down' ? '' : undefined} aria-hidden="true" />}
          {formatPercent(percent)}
        </span>
      )}
    </span>
  );
}
