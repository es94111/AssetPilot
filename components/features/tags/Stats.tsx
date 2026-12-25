'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card, CardHeader } from '@/components/ui/Card';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { Chip } from '@/components/ui/Chip';
import Disclosure from '@/components/ui/Disclosure';
import { EmptyState } from '@/components/ui/EmptyState';
import { Field, SelectField } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { Row } from '@/components/ui/Row';
import { Segmented } from '@/components/ui/Segmented';
import { SkeletonRows } from '@/components/ui/Skeleton';
import { isCalendarIsoDate } from '@/lib/calendarDates';
import { cn } from '@/lib/utils';
import type { Category } from '../categories/model';
import { useHomeData } from '../home/useHomeData';
import { Facts, Notice, useLast } from '../plan/parts';
import { datePresets } from '../transactions/list/filters';
import { byMonth, statsUrl, tagColor, type Tag, type TagStats, type Totals } from './model';

const PERIODS = ['year', 'month', 'lastMonth', 'threeMonths', 'all', 'custom'] as const;
type Period = (typeof PERIODS)[number];
/** 標籤很多時先放最常用的。 */
const FIRST = 8;

/** 一段期間裡，每個標籤花了多少、收了多少。改條件就會自己更新。 */
export function Stats({ tags, categories, today }: { tags: readonly Tag[]; categories: readonly Category[]; today: string }) {
  const { t } = useT();
  const [period, setPeriod] = useState<Period>('year');
  const [dates, setDates] = useState({ from: '', to: '' });
  const [picked, setPicked] = useState<string[]>([]);
  const [all, setAll] = useState(false);
  const [open, setOpen] = useState(false);

  const preset = datePresets(today).find(({ id }) => id === period);
  const range = period === 'custom' ? dates : { from: preset?.from ?? '', to: preset?.to ?? '' };
  const bad = Boolean(range.from && range.to && range.from > range.to);
  const partial = [range.from, range.to].some((date) => date && !isCalendarIsoDate(date));
  const used = [...tags].filter(({ usageCount }) => usageCount > 0).sort((a, b) => b.usageCount - a.usageCount);
  // 別處刪掉的標籤不能留在條件裡，畫面上會看不到是哪一個。
  const ids = picked.filter((id) => used.some((tag) => tag.id === id));
  const stats = useHomeData<TagStats>(bad || partial ? null : statsUrl({ ...range, ids, all }));
  const shown = useLast(stats.data);

  const choices = open || used.length <= FIRST + 2 ? used : used.filter((tag, index) => index < FIRST || ids.includes(tag.id));
  const tagOf = (id: string) => tags.find((tag) => tag.id === id);
  const money = (row: Totals) => (row.expense || !row.income ? <Money value={row.expense} /> : <Money value={row.income} kind="income" />);
  /** 兩種都有時，主要寫支出，收入寫在下面。 */
  const other = (row: Totals) => (row.expense && row.income ? <>{t('ui.tags.stats.incomeToo')} <Money value={row.income} kind="income" /></> : undefined);
  const detail = (row: Totals) => t('ui.tags.count', { count: row.count.toLocaleString() });

  const results = () => {
    if (!shown) return stats.error ? <ErrorState error={stats.error} onRetry={stats.reload} className="px-0 py-4" /> : <SkeletonRows count={3} />;
    if (!shown.combined.count) return <EmptyState compact title={t('ui.tags.stats.none')} />;
    const months = byMonth(shown.crossAnalysis);
    return (
      <div className={cn('space-y-6 transition-opacity', !stats.data && !stats.error && 'opacity-50')} aria-busy={stats.loading || undefined}>
        {Boolean(stats.error) && <Notice role="status" action={<Button type="button" variant="outline" size="sm" onClick={stats.reload}>{t('ui.core.tryAgain')}</Button>}>{t('ui.tags.stats.failed')}</Notice>}
        <section aria-labelledby="tag-total">
          <h3 id="tag-total" className="type-sub mb-1.5 text-text2">{t('ui.tags.stats.total')}</h3>
          <Facts items={[
            { label: t('features.common.expense'), value: <Money value={shown.combined.expense} /> },
            { label: t('features.common.income'), value: <Money value={shown.combined.income} kind="income" /> },
            { label: t('features.tags.stats.count'), value: detail(shown.combined) },
          ]} />
        </section>
        <section aria-labelledby="tag-each">
          <h3 id="tag-each" className="type-row">{t('ui.tags.stats.perTag')}</h3>
          <ul className="tag-rows">
            {[...shown.perTag].sort((a, b) => b.expense - a.expense || b.income - a.income).map((row) => (
              <li key={row.tagId}><Row icon={<CategoryIcon size="sm" name="" color={tagColor(tagOf(row.tagId)?.color)} />} title={tagOf(row.tagId)?.name ?? '—'} detail={detail(row)} amount={money(row)} amountDetail={other(row)} /></li>
            ))}
          </ul>
        </section>
        <section aria-labelledby="tag-months">
          <h3 id="tag-months" className="type-row mb-2">{t('ui.tags.stats.byMonth')}</h3>
          <div className="grid gap-2">
            {months.map((month) => (
              <Disclosure key={month.month} title={t('ui.tags.stats.monthTitle', { year: month.month.slice(0, 4), month: Number(month.month.slice(5)) })} hint={money(month)}>
                <ul className="tag-rows">
                  {month.rows.map((row) => {
                    const category = categories.find(({ id }) => id === row.categoryId), parent = categories.find(({ id }) => id === category?.parentId);
                    return (
                      <li key={row.categoryId ?? ''}>
                        <Row
                          icon={<CategoryIcon size="sm" name={category?.name ?? ''} parent={parent?.name} color={category?.color} kind={category?.type} />}
                          title={category?.name ?? t('ui.home.uncategorized')} detail={detail(row)} amount={money(row)} amountDetail={other(row)}
                        />
                      </li>
                    );
                  })}
                </ul>
              </Disclosure>
            ))}
          </div>
        </section>
        <p className="type-sub text-pretty text-text2">{t('ui.tags.stats.note')}</p>
      </div>
    );
  };

  return (
    <Card aria-labelledby="tag-stats" className="desktop:p-6" data-tag-stats="">
      <CardHeader id="tag-stats" title={t('ui.tags.stats.title')} />
      <div className="mb-6 space-y-4">
        <SelectField label={t('ui.tags.stats.period')} value={period} onChange={(event) => setPeriod(event.target.value as Period)} options={PERIODS.map((value) => ({ value, label: t(`ui.tags.stats.${value}`) }))} />
        {period === 'custom' && (
          <div className="grid grid-cols-[repeat(auto-fit,minmax(min(9rem,100%),1fr))] gap-3">
            <Field type="date" label={t('ui.tags.stats.from')} value={dates.from} onChange={(event) => setDates((now) => ({ ...now, from: event.target.value }))} />
            <Field type="date" label={t('ui.tags.stats.to')} value={dates.to} error={bad ? t('ui.tags.stats.badRange') : undefined} onChange={(event) => setDates((now) => ({ ...now, to: event.target.value }))} />
          </div>
        )}
        {used.length > 1 && (
          <div role="group" aria-labelledby="tag-pick">
            <p id="tag-pick" className="mb-1.5 text-sm leading-5 font-semibold">{t('ui.tags.stats.pick')}</p>
            <div className="flex flex-wrap gap-2">
              {choices.map((tag) => <Chip key={tag.id} selected={ids.includes(tag.id)} onClick={() => setPicked(ids.includes(tag.id) ? ids.filter((id) => id !== tag.id) : [...ids, tag.id])}>{tag.name}</Chip>)}
              {choices.length < used.length && <Button type="button" variant="ghost" size="sm" onClick={() => setOpen(true)}>{t('ui.tags.stats.more', { count: used.length })}</Button>}
            </div>
          </div>
        )}
        {ids.length > 1 && <Segmented label={t('ui.tags.stats.mode')} value={all ? 'all' : 'any'} onChange={(next) => setAll(next === 'all')} options={[{ value: 'any', label: t('ui.tags.stats.any') }, { value: 'all', label: t('ui.tags.stats.allOf') }]} />}
      </div>
      {results()}
    </Card>
  );
}
