'use client';

import Link from 'next/link';
import { useEffect, useMemo, useRef, useState } from 'react';
import { CalendarDays } from 'lucide-react';
import { apiGet } from '@/lib/clientApi';
import { formatLedgerAmount } from '@/lib/formatLedgerAmount';
import { useT } from '@/components/i18n/I18nProvider';
import { localeTag } from '@/lib/i18n/localeTag';

function monthBounds(yearMonth: string) {
  const [year, month] = yearMonth.split('-').map(Number);
  const lastDay = new Date(year, month, 0).getDate();
  return {
    year,
    month,
    lastDay,
    from: `${yearMonth}-01`,
    to: `${yearMonth}-${String(lastDay).padStart(2, '0')}`,
  };
}

function heatLevel(amount: number, max: number): number {
  if (amount <= 0 || max <= 0) return 0;
  return Math.min(4, Math.max(1, Math.ceil((amount / max) * 4)));
}

export default function MonthlyExpenseHeatmap({ yearMonth, locale }: { yearMonth: string; locale: string }) {
  const { t } = useT();
  const { year, month, lastDay, from, to } = useMemo(() => monthBounds(yearMonth), [yearMonth]);
  const [dailyMap, setDailyMap] = useState<Record<string, number>>({});
  const [loaded, setLoaded] = useState(false);
  const [failed, setFailed] = useState(false);
  const [touchPreviewDate, setTouchPreviewDate] = useState<string | null>(null);
  const touchPreviewDateRef = useRef<string | null>(null);
  const pendingTouchDateRef = useRef<string | null>(null);
  const dateFormatter = useMemo(
    () => new Intl.DateTimeFormat(localeTag(locale), {
      month: 'long',
      day: 'numeric',
      timeZone: 'UTC',
    }),
    [locale],
  );
  const monthFormatter = useMemo(
    () => new Intl.DateTimeFormat(localeTag(locale), {
      year: 'numeric',
      month: 'long',
      timeZone: 'UTC',
    }),
    [locale],
  );
  const weekdays = useMemo(() => {
    const formatter = new Intl.DateTimeFormat(localeTag(locale), {
      weekday: 'short',
      timeZone: 'UTC',
    });
    return Array.from({ length: 7 }, (_, index) =>
      formatter.format(new Date(Date.UTC(2024, 0, 1 + index, 12))),
    );
  }, [locale]);

  useEffect(() => {
    let active = true;
    setLoaded(false);
    setFailed(false);
    setTouchPreviewDate(null);
    touchPreviewDateRef.current = null;
    pendingTouchDateRef.current = null;
    const query = new URLSearchParams({ type: 'expense', from, to });
    void apiGet(`/api/reports?${query}`).then((response: { dailyMap?: Record<string, unknown> }) => {
      if (!active) return;
      const next: Record<string, number> = {};
      for (const [date, raw] of Object.entries(response.dailyMap || {})) {
        const amount = Number(raw);
        if (date >= from && date <= to && Number.isFinite(amount) && amount >= 0) next[date] = amount;
      }
      setDailyMap(next);
      setLoaded(true);
    }).catch(() => {
      if (!active) return;
      setDailyMap({});
      setLoaded(true);
      setFailed(true);
    });
    return () => { active = false; };
  }, [from, to]);

  const max = Math.max(0, ...Object.values(dailyMap));
  const offset = (new Date(Date.UTC(year, month - 1, 1)).getUTCDay() + 6) % 7;
  const blanks = Array.from({ length: offset }, (_, index) => <span key={`blank-${index}`} aria-hidden="true" />);
  const days = Array.from({ length: lastDay }, (_, index) => {
    const day = index + 1;
    const date = `${yearMonth}-${String(day).padStart(2, '0')}`;
    const amount = dailyMap[date] || 0;
    const query = new URLSearchParams({
      type: 'expense',
      dateFrom: date,
      dateTo: date,
      includedInStats: '1',
    });
    const value = formatLedgerAmount(amount, locale);
    const dateLabel = dateFormatter.format(new Date(`${date}T00:00:00.000Z`));
    return (
      <Link
        key={date}
        href={`/finance/transactions?${query}`}
        onPointerDown={event => {
          if (event.pointerType === 'touch') pendingTouchDateRef.current = date;
        }}
        onPointerCancel={() => {
          if (pendingTouchDateRef.current === date) pendingTouchDateRef.current = null;
        }}
        onClick={event => {
          if (pendingTouchDateRef.current !== date) return;
          pendingTouchDateRef.current = null;
          if (touchPreviewDateRef.current === date) {
            touchPreviewDateRef.current = null;
            setTouchPreviewDate(null);
            return;
          }
          event.preventDefault();
          touchPreviewDateRef.current = date;
          setTouchPreviewDate(date);
        }}
        data-date={date}
        data-level={heatLevel(amount, max)}
        className="dashboard-heatmap-day"
        aria-label={t('features.reports.heatmap.cellActionLabel', {
          date: dateLabel,
          amount: value,
          action: t('ux.viewAllTransactions'),
        })}
        title={`${dateLabel} · ${value}`}
      >
        <span className="dashboard-heatmap-date">{day}</span>
        <span className="dashboard-heatmap-tile" aria-hidden="true" />
      </Link>
    );
  });

  return (
    <section className="section-card dashboard-home-module" aria-label={t('dashboard.personalize.modules.heatmap')}>
      <div className="section-card-header">
        <div className="flex min-w-0 items-center gap-3">
          <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--expense-bg)', color: 'var(--expense)' }} aria-hidden="true">
            <CalendarDays size={21} />
          </span>
          <div className="min-w-0">
            <h2 className="section-card-title">{t('dashboard.personalize.modules.heatmap')}</h2>
            <p className="mt-0.5 text-xs" style={{ color: 'var(--text-muted)' }}>{monthFormatter.format(new Date(Date.UTC(year, month - 1, 1, 12)))} · {t('features.reports.heatmap.hint')}</p>
          </div>
        </div>
        <span className="text-sm font-semibold tabular-nums" style={{ color: 'var(--text-secondary)' }}>
          {failed ? t('features.reports.heatmap.loadFailed') : loaded ? formatLedgerAmount(Object.values(dailyMap).reduce((sum, amount) => sum + amount, 0), locale) : '…'}
        </span>
      </div>
      <div className="dashboard-heatmap-wrap" aria-busy={!loaded}>
        <div className="dashboard-heatmap-grid dashboard-heatmap-weekdays" aria-hidden="true">
          {weekdays.map((weekday, index) => <span key={`${weekday}-${index}`}>{weekday}</span>)}
        </div>
        <div className="dashboard-heatmap-grid">
          {blanks}
          {days}
        </div>
        <p className="dashboard-heatmap-touch-preview" role="status" aria-live="polite" aria-atomic="true">
          {touchPreviewDate
            ? t('features.reports.heatmap.cellLabel', {
                date: dateFormatter.format(new Date(`${touchPreviewDate}T00:00:00.000Z`)),
                amount: formatLedgerAmount(dailyMap[touchPreviewDate] || 0, locale),
              })
            : ''}
        </p>
        <div className="dashboard-heatmap-legend" aria-hidden="true">
        <span>{t('features.reports.heatmap.less')}</span>
          {[0, 1, 2, 3, 4].map(level => <i key={level} data-level={level} />)}
          <span>{t('features.reports.heatmap.more')}</span>
        </div>
      </div>
    </section>
  );
}
