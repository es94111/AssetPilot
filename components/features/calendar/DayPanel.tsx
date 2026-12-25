'use client';

import { ChevronRight, CircleDollarSign, Plus, Repeat } from 'lucide-react';
import Link from 'next/link';
import type { ReactNode } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { useShell } from '@/components/layout/ShellContext';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { EmptyState } from '@/components/ui/EmptyState';
import { Money } from '@/components/ui/Money';
import { Row } from '@/components/ui/Row';
import { SkeletonRows } from '@/components/ui/Skeleton';
import type { CalendarEvent } from '@/types/api';
import { transactionId, type Day } from './model';
import { useDayWords, useEventWords } from './names';

/** 選到的那一天：合計、每一個項目，和「記在這天」。 */
export function DayPanel({ date, day, today, loading }: { date: string; day?: Day; today: string; loading: boolean }) {
  const { t } = useT();
  const { canWrite } = useActiveLedger();
  const { quickAdd } = useShell();
  const { name } = useDayWords(today);
  const events = day?.events ?? [];
  const add = canWrite && <Button type="button" variant="outline" onClick={() => quickAdd({ date })}><Plus strokeWidth={1.75} aria-hidden="true" />{t('ui.calendar.addHere')}</Button>;
  const hasTransactions = events.some(({ kind }) => kind === 'transaction');
  return (
    <Card padded={false} className="cal-panel" aria-labelledby="calendar-day">
      <header>
        <h3 id="calendar-day" className="type-section"><time dateTime={date}>{date.slice(0, 4) === today.slice(0, 4) ? '' : `${date.slice(0, 4)}/`}{name(date)}</time>{date === today && <span className="type-body ms-2 font-medium text-text2">{t('ui.core.today')}</span>}</h3>
        {day && (day.expense > 0 || day.income > 0) && (
          <p className="cal-panel-sums">
            {day.expense > 0 && <span>{t('ui.chart.expense')} <Money value={day.expense} kind="expense" className="font-semibold" /></span>}
            {day.income > 0 && <span>{t('ui.chart.income')} <Money value={day.income} kind="income" className="font-semibold" /></span>}
          </p>
        )}
      </header>
      {loading ? <SkeletonRows count={3} /> : events.length === 0 ? <EmptyState compact title={t('ui.calendar.noEvents')} action={add || undefined} /> : (
        <>
          <ul>{events.map((event) => <li key={event.id}><EventRow event={event} today={today} /></li>)}</ul>
          <footer>
            {add}
            {hasTransactions && <Link href={`/finance/transactions?dateFrom=${date}&dateTo=${date}`} className="cal-link">{t('ui.calendar.seeDay')}<ChevronRight aria-hidden="true" /></Link>}
          </footer>
        </>
      )}
    </Card>
  );
}

const Mark = ({ children }: { children: ReactNode }) => <span aria-hidden="true" className="cal-mark">{children}</span>;

function EventRow({ event, today }: { event: CalendarEvent; today: string }) {
  const { t } = useT();
  const { title, detail } = useEventWords();
  const words = detail(event);
  if (event.kind === 'dividend') {
    const cash = Number(event.cashDividend) || 0, shares = Number(event.stockDividendShares) || 0;
    return (
      <Row
        href="/stocks/dividends" icon={<Mark><CircleDollarSign strokeWidth={1.75} /></Mark>} title={title(event)} detail={words || undefined}
        amount={cash > 0 ? <Money value={cash} currency={event.currency} kind="income" /> : shares > 0 ? t('ui.calendar.shares', { count: shares.toLocaleString('zh-TW') }) : undefined}
        amountDetail={cash > 0 && shares > 0 ? t('ui.calendar.shares', { count: shares.toLocaleString('zh-TW') }) : undefined}
      />
    );
  }
  const kind = event.type === 'income' ? 'income' : event.type === 'expense' ? 'expense' : 'transfer';
  const amount = event.amount == null ? undefined : <Money value={event.amount} currency={event.currency} kind={kind} />;
  if (event.kind === 'recurring') {
    // 今天以後是預計；到期了還在這裡，代表還沒入帳。
    return <Row href="/finance/recurring" icon={<Mark><Repeat strokeWidth={1.75} /></Mark>} title={title(event)} detail={words || undefined} amount={amount} amountDetail={t(event.date > today ? 'ui.calendar.plannedTag' : 'ui.calendar.dueTag')} className="cal-planned" />;
  }
  return (
    <Row
      href={`/finance/transactions?${new URLSearchParams({ dateFrom: event.date, dateTo: event.date, tx: transactionId(event) })}`}
      icon={<CategoryIcon name={kind === 'transfer' ? '轉帳' : event.categoryName ?? ''} kind={kind === 'income' ? 'income' : 'expense'} />}
      title={title(event)} detail={words || undefined} amount={amount}
    />
  );
}
