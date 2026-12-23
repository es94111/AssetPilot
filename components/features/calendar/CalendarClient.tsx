'use client';

import { useEffect, useId, useMemo, useState } from 'react';
import { useRouter } from 'next/navigation';
import { ChevronLeft, ChevronRight, RefreshCw } from 'lucide-react';
import {
  KawaiiCalendarSakuraIcon,
  KawaiiCategoryIcon,
  KawaiiDividendCoinIcon,
  KawaiiEmptyState,
  KawaiiExpenseBerryIcon,
  KawaiiIncomeLeafIcon,
  KawaiiPlusHeartIcon,
  KawaiiRecurringLoopIcon,
  KawaiiSparkleIcon,
} from '@/components/icons/KawaiiIcons';
import { apiGet } from '@/lib/clientApi';
import { useT } from '@/components/i18n/I18nProvider';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { LoadErrorState, PageSkeleton } from '@/components/ui/AsyncState';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { localeTag } from '@/lib/i18n/localeTag';
import { getCalendarRange, listCalendarDates, shiftCalendarAnchor, type CalendarRange, type CalendarView } from '@/lib/calendarDates';
import type { CalendarEvent } from '@/lib/calendarEvents';
import { todayInUserTz } from '@/lib/userTime';

interface CalendarDailyTotal {
  income: number;
  expense: number;
}

interface CalendarPayload {
  anchor: string;
  view: CalendarView;
  range: CalendarRange;
  timezone: string;
  today: string;
  events: CalendarEvent[];
  dailyTotals: Record<string, CalendarDailyTotal>;
}

const KIND_ORDER: CalendarEvent['kind'][] = ['transaction', 'dividend', 'recurring'];

function formatIsoDate(value: string, locale: string, options: Intl.DateTimeFormatOptions): string {
  return new Intl.DateTimeFormat(localeTag(locale), { ...options, timeZone: 'UTC' }).format(new Date(`${value}T12:00:00.000Z`));
}

function transactionTypeLabel(type: string, t: (key: string) => string): string {
  if (type === 'income') return t('features.calendar.eventTypes.income');
  if (type === 'expense') return t('features.calendar.eventTypes.expense');
  return t('features.calendar.eventTypes.transfer');
}

function currencyAmount(amount: number, currency: string, locale: string): string {
  try {
    return new Intl.NumberFormat(localeTag(locale), {
      style: 'currency',
      currency: /^[A-Z]{3}$/.test(currency) ? currency : 'TWD',
      maximumFractionDigits: currency === 'TWD' ? 0 : 2,
    }).format(amount);
  } catch {
    return `${currency} ${Math.round(amount).toLocaleString(localeTag(locale))}`;
  }
}

/** 開啟時停在使用者時區的今天，所以要先知道登入者是誰。 */
export default function CalendarClient() {
  const { user, error, retry } = useCurrentUser();
  if (user) return <CalendarView initialDate={todayInUserTz(user.timezone)} />;
  return error ? <LoadErrorState error={error} onRetry={retry} /> : <PageSkeleton />;
}

function CalendarView({ initialDate }: { initialDate: string }) {
  const labelPrefix = useId();
  const { t, locale } = useT();
  const { canWrite } = useActiveLedger();
  const router = useRouter();
  const [anchor, setAnchor] = useState(initialDate);
  const [view, setView] = useState<CalendarView>('month');
  const [payload, setPayload] = useState<CalendarPayload | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<unknown>(null);
  const [attempt, setAttempt] = useState(0);
  const [selectedDate, setSelectedDate] = useState(initialDate);

  useEffect(() => {
    let active = true;
    setLoading(true);
    setError(null);
    setPayload(null);
    apiGet(`/api/calendar?date=${encodeURIComponent(anchor)}&view=${view}`)
      .then((data: CalendarPayload) => {
        if (!active) return;
        setPayload(data);
        setSelectedDate((current) => current >= data.range.from && current <= data.range.to ? current : anchor);
      })
      .catch((loadError: unknown) => {
        if (active) setError(loadError);
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => { active = false; };
  }, [anchor, view, attempt]);

  const dates = useMemo(() => payload ? listCalendarDates(payload.range) : listCalendarDates(getCalendarRange(anchor, view) || { from: anchor, to: anchor }), [anchor, payload, view]);
  const eventsByDate = useMemo(() => {
    const groups = new Map<string, CalendarEvent[]>();
    for (const event of payload?.events || []) {
      const items = groups.get(event.date) || [];
      items.push(event);
      groups.set(event.date, items);
    }
    return groups;
  }, [payload]);
  const selectedEvents = eventsByDate.get(selectedDate) || [];
  const today = payload?.today || initialDate;
  const title = view === 'month'
    ? formatIsoDate(anchor, locale, { year: 'numeric', month: 'long' })
    : `${formatIsoDate(dates[0] || anchor, locale, { month: 'short', day: 'numeric' })} – ${formatIsoDate(dates.at(-1) || anchor, locale, { year: 'numeric', month: 'short', day: 'numeric' })}`;
  const weekdays = Array.from({ length: 7 }, (_, index) => {
    const date = new Date(Date.UTC(2024, 0, 7 + index, 12));
    return new Intl.DateTimeFormat(localeTag(locale), { weekday: 'short', timeZone: 'UTC' }).format(date);
  });

  function move(direction: -1 | 1) {
    const next = shiftCalendarAnchor(anchor, view, direction);
    if (next) setAnchor(next);
  }

  function goToToday() {
    setAnchor(today);
    setSelectedDate(today);
  }

  function addTransaction() {
    router.push(`/finance/transactions?action=add&date=${encodeURIComponent(selectedDate)}`);
  }

  function summaryForDate(date: string): string[] {
    const dayEvents = eventsByDate.get(date) || [];
    const transactionCount = dayEvents.filter((event) => event.kind === 'transaction').length;
    const dividendCount = dayEvents.filter((event) => event.kind === 'dividend').length;
    const recurringCount = dayEvents.filter((event) => event.kind === 'recurring').length;
    return [
      transactionCount ? t('features.calendar.transactionCount', { count: transactionCount }) : '',
      dividendCount ? t('features.calendar.dividendCount', { count: dividendCount }) : '',
      recurringCount ? t('features.calendar.recurringCount', { count: recurringCount }) : '',
    ].filter(Boolean);
  }

  function totalForDate(date: string): CalendarDailyTotal {
    return payload?.dailyTotals?.[date] || { income: 0, expense: 0 };
  }

  function eventTitle(event: CalendarEvent): string {
    if (event.kind === 'transaction') return transactionTypeLabel(event.type, t);
    if (event.kind === 'dividend') return t('features.calendar.dividend');
    return event.type === 'income'
      ? t('features.calendar.recurringIncome')
      : t('features.calendar.recurringExpense');
  }

  function eventDescription(event: CalendarEvent): string {
    if (event.kind === 'dividend') {
      return [event.stockSymbol, event.stockName, event.note].filter(Boolean).join(' · ') || t('features.calendar.dividend');
    }
    const details = [event.categoryName, event.accountName, event.note].filter(Boolean);
    if (event.kind === 'recurring' && event.frequency) details.push(t(`features.recurring.frequencyLabels.${event.frequency}`));
    return details.join(' · ');
  }

  return (
    <section className="space-y-5" aria-labelledby="calendar-heading">
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div className="flex items-center gap-3">
          <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--primary-light-bg)' }} aria-hidden="true">
            <KawaiiCalendarSakuraIcon size={24} />
          </span>
          <div>
            <h2 id="calendar-heading" className="text-2xl font-bold flex items-center gap-1.5" style={{ color: 'var(--text)' }}>
              <span>{t('features.calendar.title')}</span>
              <KawaiiSparkleIcon size={17} style={{ color: 'var(--primary)' }} aria-hidden="true" />
            </h2>
            <p className="text-sm" style={{ color: 'var(--text-secondary)' }}>{t('features.calendar.subtitle')}</p>
          </div>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <div className="inline-flex rounded-2xl border p-1" style={{ borderColor: 'var(--border)', background: 'var(--surface)' }} role="group" aria-label={t('features.calendar.viewMode')}>
            {(['month', 'week'] as const).map((mode) => (
              <button
                key={mode}
                type="button"
                aria-pressed={view === mode}
                onClick={() => setView(mode)}
                className="min-h-10 rounded-xl px-3.5 text-sm font-semibold transition-colors"
                style={{ background: view === mode ? 'var(--primary-solid)' : 'transparent', color: view === mode ? '#fff' : 'var(--text-secondary)' }}
              >
                {t(`features.calendar.${mode}`)}
              </button>
            ))}
          </div>
          <button type="button" onClick={goToToday} className="inline-flex min-h-11 items-center gap-1.5 rounded-2xl border px-3.5 text-sm font-semibold transition-colors hover:bg-[var(--surface-hover)]" style={{ borderColor: 'var(--border)', background: 'var(--surface)', color: 'var(--text)' }}>
            <KawaiiCalendarSakuraIcon size={15} aria-hidden="true" />
            <span>{t('features.calendar.today')}</span>
          </button>
        </div>
      </div>

      <div className="overflow-hidden rounded-2xl border" style={{ background: 'var(--surface-glass)', borderColor: 'var(--glass-border)', boxShadow: 'var(--shadow)' }}>
        <div className="flex flex-wrap items-center justify-between gap-3 border-b px-3 py-3 sm:px-5" style={{ borderColor: 'var(--border)' }}>
          <div className="flex items-center gap-3">
            <button type="button" onClick={() => move(-1)} aria-label={t('features.calendar.previous')} className="flex min-h-11 min-w-11 items-center justify-center rounded-2xl hover:bg-[var(--surface-hover)] focus-visible:outline-2 focus-visible:outline-primary" style={{ color: 'var(--text)' }}>
              <ChevronLeft size={19} aria-hidden="true" />
            </button>
            <h3 className="min-w-36 text-center text-lg font-bold" aria-live="polite" style={{ color: 'var(--text)' }}>{title}</h3>
            <button type="button" onClick={() => move(1)} aria-label={t('features.calendar.next')} className="flex min-h-11 min-w-11 items-center justify-center rounded-2xl hover:bg-[var(--surface-hover)] focus-visible:outline-2 focus-visible:outline-primary" style={{ color: 'var(--text)' }}>
              <ChevronRight size={19} aria-hidden="true" />
            </button>
          </div>
          <div className="flex items-center gap-2 text-xs" style={{ color: 'var(--text-muted)' }} aria-live="polite">
            {loading && <RefreshCw size={14} className="animate-spin" aria-hidden="true" />}
            {payload?.timezone || ''}
          </div>
        </div>

        {error ? <LoadErrorState error={error} onRetry={() => setAttempt(value => value + 1)} /> : (
          <>
            <div className="grid grid-cols-7 border-b" style={{ borderColor: 'var(--border)', background: 'var(--surface-subtle)' }}>
              {weekdays.map((day, index) => (
                <div key={`${day}-${index}`} className="py-2 text-center text-xs font-semibold sm:py-3 sm:text-sm" style={{ color: 'var(--text-secondary)' }}>{day}</div>
              ))}
            </div>
            <div className="grid grid-cols-7">
              {dates.map((date) => {
                const isCurrentMonth = view === 'week' || date.slice(0, 7) === anchor.slice(0, 7);
                const isSelected = date === selectedDate;
                const dateSummary = summaryForDate(date);
                const dayTotal = totalForDate(date);
                const hasEvents = dateSummary.length > 0;
                const dayNumber = Number(date.slice(8, 10));
                const income = dayTotal.income > 0 ? '+' + currencyAmount(dayTotal.income, 'TWD', locale) : '';
                const expense = dayTotal.expense > 0 ? '\u2212' + currencyAmount(dayTotal.expense, 'TWD', locale) : '';
                const fullDateLabel = [labelPrefix, date].join('-');
                return (
                  <button
                    key={date}
                    type="button"
                    aria-pressed={isSelected}
                    aria-describedby={fullDateLabel}
                    onClick={() => setSelectedDate(date)}
                    className="flex min-h-[5.7rem] min-w-0 flex-col items-start border-b border-e p-1.5 text-start transition-colors focus-visible:z-10 focus-visible:outline-2 focus-visible:outline-primary sm:min-h-28 sm:p-2.5"
                    style={{ borderColor: 'var(--border)', background: isSelected ? 'var(--primary-light-bg)' : 'transparent', color: isCurrentMonth ? 'var(--text)' : 'var(--text-muted)' }}
                  >
                    <div className="flex w-full items-center justify-between gap-1">
                      <span className={`flex h-7 w-7 items-center justify-center rounded-full text-xs font-semibold sm:text-sm ${date === today ? 'bg-[var(--primary-solid)] text-white shadow-xs' : ''}`}>
                        {dayNumber}
                      </span>
                      {hasEvents && <KawaiiSparkleIcon size={11} style={{ color: 'var(--primary)' }} aria-hidden="true" />}
                    </div>
                    {hasEvents && (
                      <span className="mt-1 flex w-full flex-col gap-0.5 overflow-hidden text-[9px] leading-tight sm:text-[11px]">
                        {dateSummary.map((summary) => <span key={summary} className="truncate rounded-md px-1 py-0.5" style={{ background: 'var(--surface-hover)', color: 'var(--text-secondary)' }}>{summary}</span>)}
                      </span>
                    )}
                    {(dayTotal.income > 0 || dayTotal.expense > 0) && (
                      <span className="mt-0.5 flex w-full flex-col gap-0.5 overflow-hidden text-[9px] font-semibold leading-tight tabular-nums sm:text-[11px]">
                        {dayTotal.income > 0 && <span className="inline-flex items-center gap-0.5 truncate" style={{ color: 'var(--income)' }}><KawaiiIncomeLeafIcon size={10} className="hidden shrink-0 sm:inline" aria-hidden="true" />{income}</span>}
                        {dayTotal.expense > 0 && <span className="inline-flex items-center gap-0.5 truncate" style={{ color: 'var(--expense)' }}><KawaiiExpenseBerryIcon size={10} className="hidden shrink-0 sm:inline" aria-hidden="true" />{expense}</span>}
                      </span>
                    )}
                    <span id={fullDateLabel} hidden>{formatIsoDate(date, locale, { dateStyle: 'full' })}</span>
                  </button>
                );
              })}
            </div>
          </>
        )}
      </div>

      {!error && (
        <section className="rounded-2xl border p-4 sm:p-5" aria-labelledby="calendar-day-heading" style={{ background: 'var(--surface-glass)', borderColor: 'var(--glass-border)', boxShadow: 'var(--shadow)' }}>
          <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center gap-3">
              <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--primary-light-bg)' }} aria-hidden="true">
                <KawaiiCalendarSakuraIcon size={20} />
              </span>
              <div>
                <h3 id="calendar-day-heading" className="text-lg font-bold" style={{ color: 'var(--text)' }}>{formatIsoDate(selectedDate, locale, { dateStyle: 'full' })}</h3>
                <p className="mt-0.5 text-sm" style={{ color: 'var(--text-secondary)' }}>
                  {selectedEvents.length ? t('features.calendar.eventCount', { count: selectedEvents.length }) : t('features.calendar.noEvents')}
                </p>
              </div>
            </div>
            {canWrite && <button type="button" onClick={addTransaction} className="inline-flex min-h-11 items-center justify-center gap-2 rounded-2xl bg-[var(--primary-solid)] px-4 text-sm font-semibold text-white shadow-xs transition-colors hover:bg-primary-dark focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary">
              <KawaiiPlusHeartIcon size={17} aria-hidden="true" />{t('features.calendar.addTransaction')}
            </button>}
          </div>

          {selectedEvents.length > 0 ? (
            <div className="space-y-2">
              {KIND_ORDER.flatMap((kind) => selectedEvents.filter((event) => event.kind === kind)).map((event) => (
                <article key={event.id} className="flex flex-col gap-2 rounded-2xl border px-3.5 py-3 sm:flex-row sm:items-center sm:justify-between" style={{ borderColor: 'var(--border)', background: 'var(--surface)' }}>
                  <div className="flex min-w-0 items-center gap-3">
                    <span
                      className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl"
                      style={{
                        background: event.kind === 'dividend' ? 'var(--net-bg)' : event.kind === 'recurring' ? 'var(--primary-light-bg)' : event.type === 'income' ? 'var(--income-bg)' : 'var(--expense-bg)',
                      }}
                      aria-hidden="true"
                    >
                      {event.kind === 'dividend'
                        ? <KawaiiDividendCoinIcon size={20} />
                        : event.kind === 'recurring'
                          ? <KawaiiRecurringLoopIcon size={20} />
                          : <KawaiiCategoryIcon category={event.categoryName} type={event.type} size={20} />}
                    </span>
                    <div className="min-w-0">
                      <div className="flex flex-wrap items-center gap-2">
                        <span className="text-sm font-semibold" style={{ color: 'var(--text)' }}>{eventTitle(event)}</span>
                        <span className="rounded-full px-2 py-0.5 text-[11px] font-medium" style={{ background: 'var(--surface-hover)', color: 'var(--text-secondary)' }}>
                          {event.kind === 'transaction' ? t('features.calendar.transaction') : event.kind === 'dividend' ? t('features.calendar.dividend') : t('features.calendar.readOnlySchedule')}
                        </span>
                      </div>
                      {eventDescription(event) && <p className="mt-1 truncate text-sm" style={{ color: 'var(--text-secondary)' }}>{eventDescription(event)}</p>}
                    </div>
                  </div>
                  {(event.kind === 'transaction' || event.kind === 'recurring') && event.amount != null && (
                    <span className="shrink-0 text-sm font-semibold tabular-nums" style={{ color: event.type === 'expense' ? 'var(--danger)' : 'var(--income)' }}>
                      {currencyAmount(event.amount, event.currency || 'TWD', locale)}
                    </span>
                  )}
                  {event.kind === 'dividend' && (Number(event.cashDividend) > 0 || Number(event.stockDividendShares) > 0) && (
                    <span className="shrink-0 text-sm font-semibold tabular-nums" style={{ color: 'var(--net)' }}>
                      {Number(event.cashDividend) > 0 ? currencyAmount(Number(event.cashDividend), event.currency || 'TWD', locale) : ''}
                      {Number(event.stockDividendShares) > 0 ? ` ${Number(event.stockDividendShares).toLocaleString(localeTag(locale))} ${t('features.calendar.shares')}` : ''}
                    </span>
                  )}
                </article>
              ))}
            </div>
          ) : (
            <div className="flex flex-col items-center rounded-2xl border border-dashed p-6 text-center" style={{ borderColor: 'var(--border)', color: 'var(--text-muted)' }}>
              <KawaiiEmptyState variant="cat" size={88} className="mb-2" aria-hidden="true" />
              <p className="text-sm">{t('features.calendar.noEvents')}</p>
            </div>
          )}
        </section>
      )}
    </section>
  );
}
