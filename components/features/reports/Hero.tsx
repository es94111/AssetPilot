'use client';

import { Money } from '@/components/ui/Money';
import { Skeleton } from '@/components/ui/Skeleton';
import { rangeText } from '../transactions/list/filters';
import { comparableTotal, dailyAverage, recordedDays, type Period } from './model';
import { reasonOf, type View } from './useReport';
import { useReportWords } from './words';

/** 先講答案：這段期間多少、比哪一段多或少、主要是哪一類。 */
export function Hero({ view, period, today }: { view: View | null; period: Period; today: string }) {
  const kind = view?.query.kind ?? 'expense', currency = view?.query.currency ?? 'TWD';
  const { t, when, than, compare } = useReportWords(currency, today);
  if (!view) {
    return (
      <section className="rp-hero" aria-busy="true">
        {/* 每一行都和讀好之後一樣高，下面的圖才不會往下跳。 */}
        <div><Skeleton className="h-[1.375rem] w-24" /><Skeleton className="h-14 w-56 max-w-full" /><Skeleton className="h-6 w-72 max-w-full" /></div>
        <div className="rp-facts" aria-hidden="true">{[0, 1, 2].map((i) => <div key={i}><Skeleton className="h-[1.125rem] w-16" /><Skeleton className="h-6 w-20 tablet:h-8" /></div>)}</div>
        <Skeleton className="rp-basis h-[1.125rem] w-52" />
        <span className="sr-only" role="status">{t('common.loading')}</span>
      </section>
    );
  }
  const { data, query } = view;
  const { comparison } = data;
  const change = comparison ? comparableTotal(data, query, comparison.through) - comparison.total : null;
  const name = comparison ? than(query, comparison) : '';
  const reason = reasonOf(view);
  const average = dailyAverage(data, query, today);
  const total = Number(data.total);
  const none = recordedDays(data) === 0;
  return (
    <section className="rp-hero" aria-labelledby="rp-total" data-report-hero="">
      <div className="min-w-0">
        <h2 id="rp-total" className="type-body text-text2">{t(`ui.reports.total.${kind}`, { when: when(period, query) })}</h2>
        <p className="rp-total" data-testid="report-total"><Money value={total} currency={currency} symbol fit /></p>
        {none ? null : comparison && change !== null ? (
          <p className="type-row" data-testid="report-conclusion">
            {compare(kind, name, change)}{reason !== null && t('ui.reports.mainly', { name: reason || t('ui.home.uncategorized') })}
          </p>
        ) : comparison === null && <p className="type-body text-text2" data-testid="report-conclusion">{t('ui.reports.nothingBefore')}</p>}
      </div>
      {!none && (
        <dl className="rp-facts">
          {comparison && <div><dt>{name}</dt><dd><Money value={comparison.total} currency={currency} /></dd></div>}
          {average !== null && <div><dt>{t(`ui.reports.average.${kind}`)}</dt><dd><Money value={average} currency={currency} /></dd></div>}
          <div><dt>{t(`ui.reports.days.${kind}`)}</dt><dd>{t('ui.reports.dayCount', { count: recordedDays(data) })}</dd></div>
        </dl>
      )}
      {comparison && !none && <p className="rp-basis">{t('ui.reports.basis', { now: rangeText(query.from, comparison.through < query.to ? comparison.through : query.to, today), before: rangeText(comparison.from, comparison.to, today) })}</p>}
    </section>
  );
}
