'use client';

import { ChevronRight } from 'lucide-react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useMemo, useState } from 'react';
import { Heatmap } from '@/components/charts';
import { useT } from '@/components/i18n/I18nProvider';
import { Money } from '@/components/ui/Money';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { monthCells } from '@/lib/chartScale';
import { useHideAmounts } from '@/lib/displayPreferences';
import type { HomeData } from '@/types/api';
import { useIsPhone } from '../transactions/list/urlState';
import { weekKey } from './format';
import { transactionsHref } from './links';
import { ModuleCard } from './ModuleShell';

/** 每日消費：點一天，下面寫那天花多少，再決定要不要看明細。手機再點一次同一天也會打開。 */
export function DailySpend({ home, month }: { home: HomeData | null; month: string }) {
  const { t } = useT();
  const [hidden] = useHideAmounts();
  const router = useRouter();
  const phone = useIsPhone();
  const [chosen, setChosen] = useState<string | null>(null);
  const amounts = useMemo(
    () => Object.fromEntries((home?.daily ?? []).map((amount, i) => [`${home!.yearMonth}-${String(i + 1).padStart(2, '0')}`, amount])),
    [home],
  );
  const shown = home?.yearMonth ?? (month || '2026-01');
  // 本月先放今天，換月份後之前選的那天就不算了。
  const picked = chosen?.startsWith(shown) ? chosen : home?.current ? home.today : null;
  const spent = picked ? amounts[picked] ?? 0 : 0;
  const pick = (date: string) => {
    if (phone && date === chosen && amounts[date] > 0) router.push(transactionsHref({ from: date, to: date }, 'expense'));
    else setChosen(date);
  };
  return (
    <ModuleCard id="heatmap" title={t('ui.home.heatmap.title')} link={{ href: '/finance/calendar', label: t('ui.home.heatmap.calendar') }}>
      {!home ? <Wait month={shown} /> : <Heatmap month={shown} today={home.today} amounts={amounts} hidden={hidden} selected={chosen === picked ? picked ?? undefined : undefined} onPick={pick} />}
      <div className="mt-3 -mb-2 flex min-h-12 flex-wrap items-center gap-x-3 border-t border-line pt-1" aria-live="polite">
        {picked && home ? (
          <>
            <span className="type-body text-text2">{t('ui.chart.day', { month: Number(picked.slice(5, 7)), day: Number(picked.slice(8)), week: t(weekKey(picked)) })}</span>
            {spent > 0
              ? <Money value={spent} className="type-amount-row" />
              : <span className="type-body text-text">{t(picked > home.today ? 'ui.chart.notYet' : 'ui.chart.noSpend')}</span>}
            {spent > 0 && (
              <Link href={transactionsHref({ from: picked, to: picked }, 'expense')} className="type-body -me-1 ms-auto inline-flex min-h-12 items-center gap-0.5 rounded-tag px-1 font-medium text-accent-text hover:underline hover:underline-offset-4">
                {t('ui.home.heatmap.open')}<ChevronRight aria-hidden="true" className="size-4" />
              </Link>
            )}
          </>
        ) : <span className="type-body text-text2">{home ? t(phone ? 'ui.appHome.heatmapHint' : 'ui.home.heatmap.hint') : ''}</span>}
      </div>
      {phone && picked && <p className="type-sub mt-1 text-text2">{t('ui.appHome.heatmapHint')}</p>}
    </ModuleCard>
  );
}

/** 和真的月曆一樣高：上面兩行字，下面每星期一列。 */
function Wait({ month }: { month: string }) {
  const weeks = Math.ceil(monthCells(month, 1).length / 7);
  return (
    <Loading>
      <Skeleton className="mb-2 h-[1.375rem] w-40" />
      <Skeleton className="mb-1 h-[1.3125rem] w-full" />
      <div className="space-y-1">{Array.from({ length: weeks }, (_, i) => <Skeleton key={i} className="h-9 w-full" />)}</div>
    </Loading>
  );
}
