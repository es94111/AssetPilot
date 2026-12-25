'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { CardHeader } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { Money } from '@/components/ui/Money';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { Ticket, TicketPart } from '@/components/ui/Ticket';
import type { HomeData, HomeUpcoming } from '@/types/api';
import { shortDate, useSay, weekKey } from './format';

const SHOWN = 3;
const HREF = '/finance/recurring';

/** 同一天收入在前、支出在後，同類照金額大到小。 */
const inOrder = (a: HomeUpcoming, b: HomeUpcoming) => a.date.localeCompare(b.date) || Number(b.type === 'income') - Number(a.type === 'income') || b.amount - a.amount;

/** 接下來 7 天要付和會進來的錢，做成票券。和選的月份無關。 */
export function Upcoming({ home }: { home: HomeData | null }) {
  const { t } = useT();
  const say = useSay();
  const next = home?.upcoming, items = [...(next?.items ?? [])].sort(inOrder);
  const title = <CardHeader id="home-upcoming" title={t('ui.home.upcoming.title')} link={{ href: HREF, label: t('ui.home.upcoming.link') }} className="pb-0" />;
  const totals = next && [
    next.expense > 0 ? t('ui.home.upcoming.out', { amount: say(next.expense) }) : '',
    next.income > 0 ? t('ui.home.upcoming.in', { amount: say(next.income) }) : '',
  ].filter(Boolean).join(t('ui.home.comma'));
  return (
    <section aria-labelledby="home-upcoming" data-home-module="upcoming">
      <Ticket>
        <TicketPart className="pt-4 desktop:px-6 desktop:pt-5">
          {title}
          {!next && <Loading><Skeleton className="mt-1 h-[1.125rem] w-40" /></Loading>}
          {next && next.items.length > 0 && <p className="type-sub mt-1 text-text2">{t('ui.home.upcoming.count', { count: next.items.length })}{totals && `${t('ui.home.comma')}${totals}`}</p>}
          {next && !next.items.length && <EmptyState compact title={t('ui.home.upcoming.empty')} className="py-5" />}
        </TicketPart>
        {!next && <TicketPart className="desktop:px-6"><div className="flex h-11 items-center gap-4"><Skeleton className="h-8 w-14" /><Skeleton className="w-24" /><Skeleton className="ms-auto w-16" /></div></TicketPart>}
        {items.slice(0, SHOWN).map((item) => <TicketPart key={`${item.id}${item.date}`} className="desktop:px-6"><Item item={item} /></TicketPart>)}
        {next && next.items.length > SHOWN && <TicketPart className="py-3 desktop:px-6"><p className="type-sub text-text2">{t('ui.home.upcoming.more', { count: next.items.length - SHOWN })}</p></TicketPart>}
      </Ticket>
    </section>
  );
}

function Item({ item }: { item: HomeUpcoming }) {
  const { t } = useT();
  const when = item.daysAway === 0 ? t('ui.core.today') : item.daysAway === 1 ? t('ui.core.tomorrow') : t('ui.home.upcoming.days', { days: item.daysAway });
  return (
    <div className="flex flex-wrap items-center justify-end gap-x-4 gap-y-1">
      <time dateTime={item.date} className="min-w-14 shrink-0">
        <span className="block text-[1.375rem] leading-7 font-semibold tabular-nums">{shortDate(item.date)}</span>
        <span className="type-tiny block text-text2">{t('ui.home.weekday', { day: t(weekKey(item.date)) })}</span>
      </time>
      <span className="min-w-0 grow basis-[6rem] [overflow-wrap:anywhere]">
        <span className="type-row block">{item.title}</span>
        <span className="type-sub block text-text2">{[when, item.accountName].filter(Boolean).join(' · ')}</span>
      </span>
      <Money value={item.amount} kind={item.type === 'income' ? 'income' : 'expense'} className="type-amount-row" />
    </div>
  );
}
