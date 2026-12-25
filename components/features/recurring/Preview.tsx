'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { comingDates, firstDue, nextPeriod, pendingBetween, type Schedule } from '@/lib/recurringSchedule';
import { weekKey } from '../home/format';
import { useDates } from '../plan/dates';
import { Notice } from '../plan/parts';

const COUNT = 3, MANY = 9999;

/** 存好之後會記在哪幾天。算法和伺服器相同，已經過去的也會補記，要先講清楚。 */
export function Preview({ schedule, today }: { schedule: Schedule; today: string }) {
  const { t } = useT();
  const { day, soon, away } = useDates(today);
  const first = firstDue(schedule);
  if (!first) return null;
  const past = pendingBetween(schedule, '', today, MANY);
  const dates = comingDates(past.length ? nextPeriod(past[past.length - 1], schedule.frequency, schedule.startDate) : first, schedule, COUNT);
  const number = Number(schedule.startDate.slice(8));
  const short = schedule.frequency === 'monthly' && number > 28 ? t('ui.recurring.form.monthEnd', { day: number })
    : schedule.frequency === 'yearly' && schedule.startDate.endsWith('-02-29') ? t('ui.recurring.form.leap') : '';
  return (
    <div data-recurring-preview="" className="space-y-3">
      {past.length > 1 && <Notice>{t('ui.recurring.form.pastMany', { from: day(past[0]), to: day(past[past.length - 1]), count: past.length })}</Notice>}
      <section aria-labelledby="rule-preview" className="rounded-control bg-surface2 px-3.5 py-3 forced-colors:border">
        <h3 id="rule-preview" className="type-body font-semibold">{t('ui.recurring.form.preview')}</h3>
        {past.length === 1 && <p className="type-body mt-1 text-pretty text-text2">{past[0] === today ? t('ui.recurring.form.pastToday') : t('ui.recurring.form.pastOne', { date: day(past[0]) })}</p>}
        <ol className="mt-1.5 grid gap-1">
          {dates.map((date) => (
            <li key={date} className="type-body flex flex-wrap justify-between gap-x-3"><span className="font-medium tabular-nums">{soon(date)}（{t(weekKey(date))}）</span><span className="text-text2">{away(date)}</span></li>
          ))}
        </ol>
        {short && <p className="type-sub mt-1.5 text-text2">{short}</p>}
      </section>
    </div>
  );
}
