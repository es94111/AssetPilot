import type { CSSProperties, ReactNode } from 'react';
import { cn } from '@/lib/utils';

export interface ProgressProps {
  /** 已經用掉或存到的數量。 */
  value: number;
  max: number;
  /** 還沒花、但已經排定的部分，例如月底要扣的房租。用斜線表示。 */
  kept?: number;
  /** 今天在這段期間的位置，0～1。 */
  today?: number;
  /** 這條在量什麼，會被報讀，例如「餐飲預算」。 */
  label: string;
  /** 報讀的內容，例如「用了 82%，剩 1,800」。預設只念百分比。金額要先看有沒有隱藏。 */
  valueText?: string;
  /** budget：80% 起變警示色、超過變紅；goal：越多越好，不變色。 */
  kind?: 'budget' | 'goal';
  /** 不照百分比決定顏色時指定，例如房租付完是 100%，不用提醒。 */
  tone?: 'text' | 'warn';
  /** 長條下面的文字，用 <Money> 寫數字。 */
  children?: ReactNode;
  className?: string;
}

/** 預算與存錢目標的進度。超過時長條代表全部花費，斜線是超過的部分，直線是預算的位置。 */
export function Progress({
  value, max, kept = 0, today, label, valueText, kind = 'budget', tone: given, children, className,
}: ProgressProps) {
  const spent = Math.max(0, value);
  const ratio = max > 0 ? spent / max : spent > 0 ? Infinity : 0;
  const over = kind === 'budget' && ratio > 1;
  // 超過時以花掉的總額當作整條，才畫得出超過多少。
  const whole = over ? spent : Math.max(max, 1);
  const percent = (part: number) => `${Math.min(100, Math.max(0, (part / whole) * 100))}%`;
  const tone = given ?? (kind === 'budget' && ratio >= 0.8 ? 'warn' : 'text');
  const rounded = Number.isFinite(ratio) ? Math.floor(ratio * 100) : 100;
  return (
    <div className={cn('min-w-0', className)} style={{ '--progress': `var(--${tone})` } as CSSProperties}>
      <div
        role="progressbar"
        aria-label={label}
        aria-valuemin={0}
        aria-valuemax={100}
        aria-valuenow={Math.min(100, rounded)}
        aria-valuetext={valueText ?? `${rounded}%`}
        data-tone={tone}
        className="ui-progress"
      >
        <div className="ui-progress-track">
          <i className="ui-progress-fill" style={{ width: over ? percent(max) : percent(spent) }} />
          {over
            ? <i className="ui-progress-over" style={{ width: percent(spent - max) }} />
            : kept > 0 && <i className="ui-progress-kept" style={{ width: percent(Math.min(kept, max - spent)) }} />}
        </div>
        {over && max > 0 && <span className="ui-progress-mark" style={{ insetInlineStart: percent(max) }} />}
        {!over && today !== undefined && (
          <span className="ui-progress-mark" style={{ insetInlineStart: `${Math.min(1, Math.max(0, today)) * 100}%` }} />
        )}
      </div>
      {children && <div className="type-sub mt-2 flex flex-wrap justify-between gap-x-3 text-text2">{children}</div>}
    </div>
  );
}
