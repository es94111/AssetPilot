'use client';

import { ChevronDown } from 'lucide-react';
import Link from 'next/link';
import { useMemo, useState, type ReactNode } from 'react';
import { rankSegments, Segments, type Segment } from '@/components/charts';
import { useT } from '@/components/i18n/I18nProvider';
import { Collapse } from '@/components/ui/Collapse';
import { EmptyState } from '@/components/ui/EmptyState';
import { Money } from '@/components/ui/Money';
import { Segmented } from '@/components/ui/Segmented';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { categoryColor, categoryStyle } from '@/lib/categoryStyle';
import { useHideAmounts } from '@/lib/displayPreferences';
import type { HomeCategory, HomeData } from '@/types/api';
import { useSay } from './format';
import { monthRange, reportsHref, transactionsHref } from './links';
import { ModuleCard } from './ModuleShell';

type Kind = 'expense' | 'income';
const NONE = '__none__';

/** 花在哪裡：前五名加其他，和上月同期比，可以切換成收入。 */
export function Spending({ home, month }: { home: HomeData | null; month: string }) {
  const { t } = useT();
  const [kind, setKind] = useState<Kind>('expense');
  return (
    <ModuleCard id="spending" title={t('ui.home.spending.title')} link={{ href: month ? reportsHref(month) : '/finance/reports', label: t('ui.home.spending.report') }}>
      <Segmented
        label={t('ui.home.spending.kind')}
        value={kind}
        onChange={setKind}
        options={[{ value: 'expense', label: t('ui.chart.expense') }, { value: 'income', label: t('ui.chart.income') }]}
        className="mb-4"
      />
      {home ? <Ranking key={kind} home={home} kind={kind} /> : (
        <Loading>
          <Skeleton className="mb-1 h-6 w-48" /><Skeleton className="mb-2 h-[1.375rem] w-32" /><Skeleton className="mb-1.5 h-3.5 w-full" />
          <div className="-mb-2">{Array.from({ length: 6 }, (_, i) => <div key={i} className="flex h-12 items-center justify-between"><Skeleton className="w-20" /><Skeleton className="w-16" /></div>)}</div>
        </Loading>
      )}
    </ModuleCard>
  );
}

function Ranking({ home, kind }: { home: HomeData; kind: Kind }) {
  const { t } = useT();
  const say = useSay();
  const [hidden] = useHideAmounts();
  const [open, setOpen] = useState(false);
  const rows = kind === 'expense' ? home.categories : home.incomeCategories;
  const { items, byId } = useMemo(() => ({
    items: rows.map((row) => ({
      id: row.categoryId ?? NONE, name: row.name || t('ui.home.uncategorized'), amount: row.amount,
      color: categoryColor(categoryStyle({ name: row.name, color: row.color, kind }).tone),
    })),
    byId: new Map<string, HomeCategory>(rows.map((row) => [row.categoryId ?? NONE, row])),
  }), [rows, kind, t]);
  const segments = useMemo(() => rankSegments(items), [items]);
  if (!segments.length) return <EmptyState compact title={t(kind === 'expense' ? 'ui.home.spending.empty' : 'ui.home.spending.emptyIncome')} />;

  const before = home.previous && (home.previous.income || home.previous.expense) ? home.previous[kind] : null;
  // 日期在今天以後的支出不算，才是同一段期間。
  const more = (kind === 'expense' ? home.expense - home.expenseAfterToday : home.income) - (before ?? 0);
  const than = home.current ? 'Same' : 'Last';
  const conclusion = before === null ? undefined
    : more === 0 ? t(`ui.home.spending.equal${than}`)
      : t(`ui.home.spending.${kind}${more > 0 ? 'More' : 'Less'}${than}`, { amount: say(Math.abs(more)) });
  const range = monthRange(home.yearMonth);

  const line = (id: string, name: string, amount: number, previous: number, color: string | null) => (
    <Line key={id} href={transactionsHref(range, kind, id === NONE ? null : id)} name={name} amount={amount} previous={previous} color={color} />
  );
  const row = (segment: Segment) => {
    if (!segment.merged.length) return line(segment.id, segment.name, segment.amount, byId.get(segment.id)?.previous ?? 0, segment.color);
    const previous = segment.merged.reduce((sum, item) => sum + (byId.get(item.id)?.previous ?? 0), 0);
    return (
      <li key="other">
        <button type="button" aria-expanded={open} onClick={() => setOpen(!open)} className={ROW}>
          <Body name={<span className="whitespace-nowrap">{t('ui.chart.other', { count: segment.merged.length })}<ChevronDown aria-hidden="true" className={`ms-1 inline size-4 align-[-0.15em] transition-transform duration-[var(--m-expand)] ${open ? 'rotate-180' : ''}`} /></span>} amount={segment.amount} previous={previous} color={segment.color} />
        </button>
        <Collapse open={open}><ul className="ps-5">{segment.merged.map((item) => line(item.id, item.name, item.amount, byId.get(item.id)?.previous ?? 0, null))}</ul></Collapse>
      </li>
    );
  };
  return (
    <>
      <Segments items={items} list={false} hidden={hidden} conclusion={conclusion} name={t(kind === 'expense' ? 'ui.home.spending.chart' : 'ui.home.spending.chartIncome', { month: Number(home.yearMonth.slice(5)) })} />
      <ul className="-mx-2 mt-2 -mb-2">{segments.map(row)}</ul>
    </>
  );
}

const ROW = 'flex min-h-12 w-full items-center gap-2.5 rounded-tag px-2 py-1.5 text-start transition-colors duration-[var(--m-press)] hover:bg-surface2/60 active:bg-surface2';

function Line({ href, ...body }: { href: string; name: string; amount: number; previous: number; color: string | null }) {
  return <li><Link href={href} className={ROW}><Body {...body} /></Link></li>;
}

function Body({ name, amount, previous, color }: { name: ReactNode; amount: number; previous: number; color: string | null }) {
  const { t } = useT();
  const say = useSay();
  const change = amount - previous;
  return (
    <>
      {color && <i aria-hidden="true" className="size-2.5 shrink-0 rounded-[3px] forced-color-adjust-none" style={{ background: color }} />}
      <span className="flex min-w-0 flex-1 flex-wrap items-baseline justify-end gap-x-3">
        <span className="type-body min-w-0 grow basis-[5rem] text-text [overflow-wrap:anywhere]">{name}</span>
        <span className="type-sub whitespace-nowrap text-text2">
          {previous === 0 ? t('ui.home.spending.new') : (
            <>
              <span className="sr-only">{t('ui.home.spending.versus')} </span>
              {change === 0 ? t('ui.home.spending.same') : t(change > 0 ? 'ui.appHome.rowMore' : 'ui.appHome.rowLess', { amount: say(Math.abs(change)) })}
            </>
          )}
        </span>
        <Money value={amount} className="type-amount-row min-w-20 text-end" />
      </span>
    </>
  );
}
