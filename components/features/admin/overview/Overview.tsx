'use client';

import { ChevronRight, CircleAlert, CircleCheck, CircleHelp, LoaderCircle, RefreshCw, TriangleAlert, Wrench } from 'lucide-react';
import type { RefObject } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card, CardHeader } from '@/components/ui/Card';
import { Row } from '@/components/ui/Row';
import { Skeleton, SkeletonRows } from '@/components/ui/Skeleton';
import { useHold } from '@/hooks/useHold';
import { isNetworkError } from '@/lib/clientApi';
import { cn } from '@/lib/utils';
import { Note } from '../parts';
import { GROUPS, hrefOf } from '../sections';
import { useAdminTime } from '../time';
import { attention, type Attention, type Tone } from './attention';
import type { OverviewData } from './useOverview';
import { useValues } from './useValues';

const TONES: Record<Tone, [typeof CircleAlert, string]> = {
  bad: [CircleAlert, 'bg-danger-soft text-danger'], warn: [TriangleAlert, 'bg-warn-soft text-warn'],
  setup: [Wrench, 'bg-surface2 text-text2'], busy: [LoaderCircle, 'bg-surface2 text-text2'],
};

/** 後台首頁：有沒有事要處理，再來是每一區目前的值。 */
export function Overview({ canWrite, heading, ...data }: OverviewData & { canWrite: boolean; heading: RefObject<HTMLHeadingElement | null> }) {
  const { t } = useT();
  const { when } = useAdminTime();
  const values = useValues(data);
  // 要處理的事會把下面的清單往下推，所以讀完才一起出現。
  const hold = useHold(data.waiting);
  const items = attention(data.snapshot, data.now);
  const count = items.filter((item) => item.tone !== 'busy').length;
  // 還有沒讀到的就不能說都正常。
  const state = count ? 'todo' : data.waiting ? 'checking' : data.failed ? 'unknown' : 'fine';
  const Icon = { todo: TriangleAlert, checking: LoaderCircle, unknown: CircleHelp, fine: CircleCheck }[state];
  return (
    <>
      <Card padded={false} aria-labelledby="admin-status" data-admin-status={state}>
        <div className="flex flex-wrap items-center gap-x-4 gap-y-3 p-4 tablet:p-5 desktop:px-6">
          <Icon aria-hidden="true" strokeWidth={1.75} className={cn('size-8 shrink-0', state === 'fine' ? 'text-income' : state === 'todo' ? 'text-warn' : 'text-text2')} />
          <div className="min-w-0 flex-1 basis-32" role="status">
            <h2 ref={heading} tabIndex={-1} id="admin-status" className="type-title outline-none">{t(`ui.admin.status.${state}${state === 'todo' && !canWrite ? 'Viewer' : ''}`, { count })}</h2>
            <p className="type-body text-text2">{state === 'checking' ? t('ui.admin.status.checkingHint') : state === 'fine' ? t('ui.admin.status.fineHint', { time: when(data.now) }) : t('ui.admin.status.checked', { time: when(data.now) })}</p>
          </div>
          <Button type="button" variant="outline" loading={data.refreshing && !data.waiting} disabled={data.waiting} onClick={data.reload}><RefreshCw aria-hidden="true" strokeWidth={1.75} /><span className="max-tablet:sr-only">{t('ui.admin.status.again')}</span></Button>
        </div>
        {!hold && items.length > 0 && (
          <ul className="ad-rows border-t border-line py-1">
            {items.map((item, index) => <li key={`${item.id}-${index}`}><Item item={item} /></li>)}
          </ul>
        )}
        {(data.failed > 0 || !canWrite) && (
          <div className="grid gap-2 px-4 pb-4 tablet:px-5 desktop:px-6">
            {data.failed > 0 && <Note tone="warn">{t(isNetworkError(data.offline) ? 'ui.admin.status.offline' : 'ui.admin.status.partly', { count: data.failed })}</Note>}
            {!canWrite && <p className="type-sub text-text2">{t('ui.admin.status.noBackupView')}</p>}
          </div>
        )}
      </Card>
      {hold ? <Card padded={false} className="py-3"><SkeletonRows count={8} /></Card> : GROUPS.map((group) => (
        <Card key={group.id} padded={false} aria-labelledby={`admin-${group.id}`}>
          <CardHeader id={`admin-${group.id}`} title={t(`ui.admin.groups.${group.id}`)} className="px-4 pt-4 pb-1 desktop:px-6" />
          <ul className="ad-rows pb-2">
            {group.items.map(({ id, icon: SectionIcon }) => {
              // 手機只有兩行的位置，第二行放目前的值，說明在點進去之後。
              const value = values[id], shown = value === undefined ? <Skeleton className="inline-block h-4 w-20" /> : value ?? t('ui.admin.value.unread');
              return (
                <li key={id}>
                  <Row
                    href={hrefOf(id)} className="desktop:px-6" icon={<span className="ad-icon grid size-10 shrink-0 place-items-center rounded-control bg-surface2 text-text2"><SectionIcon aria-hidden="true" strokeWidth={1.75} className="size-[1.375rem]" /></span>}
                    title={t(`ui.admin.sections.${id}`)} detail={<><span className="max-tablet:hidden">{t(`ui.admin.short.${id}`)}</span><span className="tablet:hidden">{shown}</span></>}
                    amount={<span className="type-body text-text2 max-tablet:hidden">{shown}</span>}
                    trailing={<ChevronRight aria-hidden="true" className="size-5 shrink-0 text-text3" />}
                  />
                </li>
              );
            })}
          </ul>
        </Card>
      ))}
    </>
  );
}

function Item({ item }: { item: Attention }) {
  const { t } = useT();
  const { when, date, span } = useAdminTime();
  const [Icon, tone] = TONES[item.tone];
  const { gap, purpose, ...rest } = item.vars ?? {};
  const vars = {
    ...rest, time: item.at ? when(item.at) : '', date: item.at ? date(item.at) : '',
    gap: gap === undefined ? '' : span(Number(gap)), name: purpose ? t(`ui.admin.keys.purpose.${purpose}`) : '',
  };
  return (
    <Row
      href={hrefOf(item.section)} className="desktop:px-6"
      icon={<span className={cn('ad-icon grid size-10 shrink-0 place-items-center rounded-control', tone)}><Icon aria-hidden="true" strokeWidth={1.75} className="size-[1.375rem]" /></span>}
      title={t(`ui.admin.todo.${item.id}.title`, vars)} detail={t(`ui.admin.todo.${item.id}.hint`, vars)}
      trailing={<ChevronRight aria-hidden="true" className="size-5 shrink-0 text-text3" />}
    />
  );
}
