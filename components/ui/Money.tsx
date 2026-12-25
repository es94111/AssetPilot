'use client';

import { useLayoutEffect, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useHideAmounts } from '@/lib/displayPreferences';
import { formatMoney, moneyParts, type MoneyOptions, type MoneyValue } from '@/lib/money';
import { cn } from '@/lib/utils';

export interface MoneyProps extends MoneyOptions {
  /** 沒有資料時給 null，會顯示「—」。 */
  value: MoneyValue | null | undefined;
  /**
   * 這筆錢的方向，決定顏色與正負號：支出是主文字加「−」，收入是藍色加「+」，
   * 轉帳是次文字、不寫號。value 給正數或負數都可以。合計、餘額不要給。
   */
  kind?: 'expense' | 'income' | 'transfer';
  /** short：1.2 萬；price：股價。 */
  format?: 'full' | 'short' | 'price';
  /** 放不下時先縮字，還是放不下才寫成「萬、億」。大數字要開，父層要有寬度。 */
  fit?: boolean;
  className?: string;
}

const KIND = {
  expense: { sign: 'auto', color: 'text-text' },
  income: { sign: 'always', color: 'text-income' },
  transfer: { sign: 'never', color: 'text-text2' },
} as const;

/** 幣別的大小，和 ui.css 的 .ui-money-cur 相同：數字的一半，但不小於 11px。 */
const currencySize = (size: number) =>
  Math.max(size * 0.5, 0.6875 * parseFloat(getComputedStyle(document.documentElement).fontSize));
/** 縮到原本的七成還放不下，就改用簡寫。簡寫最多縮一半，再小就看不清楚了。 */
const MIN_SCALE = 0.7;
const MIN_SHORT_SCALE = 0.5;
let ruler: CanvasRenderingContext2D | null = null;

function textWidth(element: HTMLElement, currency: string, rest: string) {
  ruler ??= document.createElement('canvas').getContext('2d');
  if (!ruler) return 0;
  const style = getComputedStyle(element);
  const font = (size: number) => `${style.fontWeight} ${size}px ${style.fontFamily}`;
  const size = parseFloat(style.fontSize);
  ruler.font = font(size);
  const width = ruler.measureText(rest).width;
  if (!currency) return width;
  ruler.font = font(currencySize(size));
  return width + ruler.measureText(currency).width + currencySize(size) * 0.16;
}

/** 全站顯示金額的唯一元件：幣別用小字、數字等寬，並跟著「隱藏金額」。 */
export function Money({
  value, kind, format = 'full', fit = false, className, currency, symbol, sign,
}: MoneyProps) {
  const { t } = useT();
  const [hidden] = useHideAmounts();
  const box = useRef<HTMLSpanElement>(null);
  const [fitted, setFitted] = useState({ scale: 1, short: false });

  const missing = value === null || value === undefined || value === '';
  const rule = kind && KIND[kind];
  const amount = missing ? 0 : kind === 'expense' ? -Math.abs(Number(value)) : kind ? Math.abs(Number(value)) : value;
  const options = { currency, symbol, sign: sign ?? rule?.sign };
  const full = moneyParts(amount, options, format);
  const brief = moneyParts(amount, options, 'short');
  const fullText = full.sign + full.digits;
  const briefText = brief.sign + brief.digits;
  const measuring = fit && !hidden && !missing;

  useLayoutEffect(() => {
    const element = box.current;
    if (!measuring || !element) return;
    let current = true;
    const measure = () => {
      if (!current || element.clientWidth === 0) return;
      const room = element.clientWidth * 0.98;
      const scale = room / textWidth(element, full.currency, fullText);
      const next = scale >= MIN_SCALE
        ? { scale: Math.min(1, scale), short: false }
        : { scale: Math.min(1, Math.max(MIN_SHORT_SCALE, room / textWidth(element, brief.currency, briefText))), short: true };
      setFitted((old) => (old.short === next.short && Math.abs(old.scale - next.scale) < 0.005 ? old : next));
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(element);
    void document.fonts.ready.then(measure);
    return () => {
      current = false;
      observer.disconnect();
    };
  }, [measuring, full.currency, brief.currency, fullText, briefText]);

  if (missing) return <span className={cn('text-text3', className)}>—</span>;
  if (hidden) {
    return (
      <span className={cn('ui-money', className)} data-hidden="">
        <span aria-hidden="true" className="ui-money-dots">•••••</span>
        <span className="sr-only">{t('ui.core.amountHidden')}</span>
      </span>
    );
  }

  const short = format === 'short' || (measuring && fitted.short);
  const parts = short ? brief : full;
  const written = (
    <>
      {parts.sign}
      {parts.currency && <span className="ui-money-cur">{parts.currency}</span>}
      {parts.digits}
    </>
  );
  // 簡寫只給眼睛看，報讀軟體念完整金額；滑鼠停留也看得到。
  const content = short ? (
    <>
      <span aria-hidden="true" title={formatMoney(amount, options)}>{written}</span>
      <span className="sr-only">{formatMoney(amount, options)}</span>
    </>
  ) : written;

  if (!fit) return <span className={cn('ui-money', rule?.color, className)}>{content}</span>;
  return (
    <span ref={box} className={cn('ui-money ui-money-fit', rule?.color, className)}>
      <span style={fitted.scale < 1 ? { fontSize: `${fitted.scale}em` } : undefined}>{content}</span>
    </span>
  );
}
