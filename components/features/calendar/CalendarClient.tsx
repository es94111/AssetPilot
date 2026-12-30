'use client';

import { ChevronLeft, ChevronRight } from 'lucide-react';
import { useMemo } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Button, IconButton } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Money } from '@/components/ui/Money';
import { Segmented } from '@/components/ui/Segmented';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useSlide } from '@/lib/motion';
import { getCalendarRange, listCalendarDates, shiftCalendarAnchor } from '@/lib/calendarDates';
import { useLedgerToday } from '../accounts/useLedgerToday';
import { Stale } from '../home/Notices';
import { useHomeData } from '../home/useHomeData';
import { rangeText } from '../transactions/list/filters';
import './calendar.css';
import { DayPanel } from './DayPanel';
import { Grid, Legend } from './Grid';
import { anchorOf, buildDays, firstDay, summarize, weeksWith, type Ahead, type CalendarPayload, type Totals } from './model';
import { useCalendarUrl } from './useCalendarUrl';

/** 開啟時停在帳本時區的今天，所以要先知道是哪個帳本。 */
export default function CalendarClient() {
  const { t } = useT();
  const { timezone, error, retry } = useActiveLedger();
  const today = useLedgerToday(timezone, () => {});
  return (
    <div className="cal-page">
      <PageHeader title={t('ui.shell.nav.transactions')} />
      {today ? <CalendarView today={today} timezone={timezone} /> : error ? <LoadErrorState error={error} onRetry={retry} /> : <Loading><Skeleton className="h-[36rem] w-full rounded-card" /></Loading>}
    </div>
  );
}

function CalendarView({ today, timezone }: { today: string; timezone: string }) {
  const { t } = useT();
  const { day, view, go } = useCalendarUrl(today);
  const anchor = anchorOf(day, view, today);
  const calendar = useHomeData<CalendarPayload>(`/api/calendar?date=${anchor}&view=${view}&weekStart=monday`);
  const { data } = calendar;
  const inside = useMemo(() => (date: string) => view === 'week' || date.slice(0, 7) === anchor.slice(0, 7), [anchor, view]);
  const days = useMemo(() => buildDays(weeksWith(listCalendarDates(data?.range ?? getCalendarRange(anchor, view) ?? { from: anchor, to: anchor }), inside), data, inside), [anchor, data, inside, view]);
  const totals = useMemo(() => (data ? summarize(days.filter(({ date }) => inside(date)), today) : null), [data, days, inside, today]);
  const selected = days.find(({ date }) => date === day);
  const grid = useSlide<HTMLDivElement>(view === 'month' ? anchor.slice(0, 7) : anchor);

  const move = (direction: -1 | 1) => {
    const next = shiftCalendarAnchor(anchor, view, direction);
    if (next) go({ day: firstDay(next, view, today) });
  };
  const [year, month] = anchor.split('-').map(Number);
  const title = view === 'month' ? t('ui.shell.month.label', { year, month }) : rangeText(days[0].date, days.at(-1)!.date, today);
  const name = t(`ui.calendar.this.${view}`);
  const current = anchor === today;

  return (
    <>
      <div className="cal-bar">
        <div className="cal-step" role="group" aria-label={title}>
          <IconButton label={t(`ui.calendar.previous.${view}`)} icon={<ChevronLeft strokeWidth={1.75} />} onClick={() => move(-1)} />
          <h2 aria-live="polite">{title}</h2>
          <IconButton label={t(`ui.calendar.next.${view}`)} icon={<ChevronRight strokeWidth={1.75} />} onClick={() => move(1)} />
        </div>
        {day !== today && <Button type="button" variant="outline" className="px-3" onClick={() => go({ day: today })}>{t('ui.core.today')}</Button>}
        <Segmented label={t('features.calendar.viewMode')} value={view} onChange={(next) => go({ view: next })} options={[{ value: 'month', label: t('features.calendar.month') }, { value: 'week', label: t('features.calendar.week') }]} className="ms-auto" />
      </div>
      {calendar.error && !data ? <LoadErrorState error={calendar.error} onRetry={calendar.reload} /> : (
        <>
          {!!calendar.error && data && <div className="mb-4"><Stale error={calendar.error} at={calendar.at} timezone={timezone} onRetry={calendar.reload} /></div>}
          <div className="cal-say" data-testid="calendar-summary">
            {totals ? <Say totals={totals} name={current ? name : view === 'month' ? t('ui.reports.when.month', { month }) : title} future={days.filter(({ date }) => inside(date))[0].date > today} /> : <Skeleton className="inline-block w-64 max-w-full align-middle" />}
          </div>
          <div className="cal-layout" aria-busy={!data || undefined}>
            <Card className="cal-card overflow-x-clip">
              <div ref={grid}>
                <Grid days={days} view={view} today={today} selected={day} inside={inside} onSelect={(date) => go({ day: date })} />
                <Legend days={days} />
              </div>
            </Card>
            <DayPanel key={day} date={day} day={selected} today={today} loading={!data} />
          </div>
        </>
      )}
    </>
  );
}

/** 一句話：到今天花了多少、收入多少，接下來還排了多少。預計的和已經發生的分開寫。 */
function Say({ totals, name, future }: { totals: Totals; name: string; future: boolean }) {
  const { t } = useT();
  const { expense, income, ahead, aheadIncome, due } = totals;
  const planned = (text: string, { count, amount, foreign }: Ahead) => count > 0 && (
    <span>{t(text, { count })}{amount > 0 && <>{t('ui.calendar.planned')} <b><Money value={amount} /></b></>}{foreign > 0 && t('ui.calendar.foreign', { count: foreign })}</span>
  );
  return (
    <>
      {!future && (expense > 0 || income > 0 ? (
        <span>{name}{t('ui.calendar.spent')} <b><Money value={expense} /></b>{income > 0 && <>{t('ui.calendar.earned')} <b><Money value={income} /></b></>}</span>
      ) : <span>{t('ui.calendar.nothing', { name })}</span>)}
      {planned(future ? 'ui.calendar.futureExpense' : 'ui.calendar.aheadExpense', ahead)}
      {planned(future ? 'ui.calendar.futureIncome' : 'ui.calendar.aheadIncome', aheadIncome)}
      {future && !ahead.count && !aheadIncome.count && <span>{t('ui.calendar.nothingAhead')}</span>}
      {due > 0 && <span className="text-warn">{t('ui.calendar.due', { count: due })}</span>}
    </>
  );
}
