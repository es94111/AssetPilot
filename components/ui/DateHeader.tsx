'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { Money } from '@/components/ui/Money';
import type { MoneyValue } from '@/lib/money';
import { cn } from '@/lib/utils';

const DAY = 86_400_000;
const weekday = new Intl.DateTimeFormat('zh-TW', { weekday: 'short', timeZone: 'UTC' });
const parse = (date: string) => new Date(`${date.slice(0, 10)}T00:00:00Z`);

export interface DateHeaderProps {
  /** YYYY-MM-DD。 */
  date: string;
  /** 帳本時區的今天，YYYY-MM-DD，用 lib/userTime.ts 算。給了才會標「今天、昨天」。 */
  today?: string;
  /** 當天的收支合計：收入減支出。 */
  total?: MoneyValue | null;
  /** 標題層級，預設 h3。 */
  level?: 2 | 3 | 4;
  className?: string;
}

/** 依日期分組的清單標題：`12/24 週四 今天`，右邊是當天合計。捲動時停在上緣。 */
export function DateHeader({ date, today, total, level = 3, className }: DateHeaderProps) {
  const { t } = useT();
  const day = parse(date);
  const Heading = `h${level}` as 'h2' | 'h3' | 'h4';
  const daysAgo = today ? Math.round((parse(today).getTime() - day.getTime()) / DAY) : null;
  const near = daysAgo === 0 ? t('ui.core.today') : daysAgo === 1 ? t('ui.core.yesterday') : daysAgo === -1 ? t('ui.core.tomorrow') : '';
  const sameYear = !today || today.slice(0, 4) === date.slice(0, 4);
  const written = `${sameYear ? '' : `${day.getUTCFullYear()}/`}${day.getUTCMonth() + 1}/${day.getUTCDate()}`;
  return (
    // 外框有固定的頂列時設定 --sticky-top，日期就會停在它下面。
    <div
      className={cn(
        'type-body sticky top-[var(--sticky-top,0px)] z-10 flex min-h-9 flex-wrap items-center justify-between gap-x-3 bg-[color-mix(in_srgb,var(--surface2)_62%,var(--surface))] px-4 py-1.5 font-semibold text-text',
        className,
      )}
    >
      <Heading className="flex items-baseline gap-2">
        <time dateTime={date.slice(0, 10)}>{written} {weekday.format(day)}</time>
        {near && <span className="font-medium text-text2">{near}</span>}
      </Heading>
      {total !== undefined && <Money value={total} className="ms-auto font-medium text-text2" />}
    </div>
  );
}
