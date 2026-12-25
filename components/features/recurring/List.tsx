'use client';

import { Fragment } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card, CardHeader } from '@/components/ui/Card';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { Money } from '@/components/ui/Money';
import { Row } from '@/components/ui/Row';
import { useDates } from '../plan/dates';
import type { Item } from './model';
import { useTrouble } from './Trouble';

const HEAD = 'px-4 pt-4 pb-1 tablet:px-5 tablet:pt-5 desktop:px-6';

const icon = (item: Item) => <CategoryIcon name={item.category?.name ?? ''} parent={item.parent?.name} color={item.category?.color} kind={item.rule.type === 'income' ? 'income' : 'expense'} />;
const money = (item: Item) => <Money value={item.amount} kind={item.rule.type === 'income' ? 'income' : 'expense'} />;
const original = (item: Item) => (item.original === null ? undefined : item.rule.type === 'income' ? <Money value={item.original} currency={item.rule.currency} sign="always" symbol /> : <Money value={-item.original} currency={item.rule.currency} symbol />);

/** 沒有自動記帳的，排在整頁最前面。 */
export function TroubleCard({ items, today, canWrite, busy, onOpen, onFix, onCatchUp }: { items: readonly Item[]; today: string; canWrite: boolean; busy: boolean; onOpen: (item: Item) => void; onFix: (item: Item) => void; onCatchUp: () => void }) {
  const { t } = useT();
  const tell = useTrouble(today);
  if (!items.length) return null;
  const missed = items.filter((item) => item.group === 'missed');
  return (
    <Card padded={false} aria-labelledby="recurring-trouble" data-recurring-trouble="">
      <CardHeader
        id="recurring-trouble" title={t('ui.recurring.trouble', { count: items.length })} className={HEAD}
        action={canWrite && missed.length > 0 ? <Button type="button" variant="secondary" size="sm" loading={busy} onClick={onCatchUp}>{t('ui.recurring.catchUp')}</Button> : undefined}
      />
      <ul className="plan-rows">
        {items.map((item) => (
          <li key={item.rule.id}>
            <Row icon={icon(item)} title={item.name} amount={money(item)} amountDetail={original(item)} onClick={() => onOpen(item)} />
            <div className="flex flex-wrap items-center gap-x-3 gap-y-2 ps-[calc(var(--pad)+3.25rem)] pe-(--pad) pb-3">
              <p className="type-body min-w-0 flex-1 basis-56 text-pretty font-medium text-warn">{tell(item, canWrite)}</p>
              {canWrite && item.group === 'stopped' && <Button type="button" variant="secondary" size="sm" aria-label={`${t('ui.recurring.fixNow')}：${item.name}`} onClick={() => onFix(item)}>{t('ui.recurring.fixNow')}</Button>}
            </div>
          </li>
        ))}
      </ul>
    </Card>
  );
}

/** 依下次日期排：接下來 7 天、之後、已暫停。 */
export function RuleList({ items, today, canWrite, resuming, onOpen, onResume }: { items: readonly Item[]; today: string; canWrite: boolean; resuming: string; onOpen: (item: Item) => void; onResume: (item: Item) => void }) {
  const { t } = useT();
  const { soon: near, away } = useDates(today);
  // 日期和週期不從中間斷行，帳戶名稱很長時才會。
  const detail = (item: Item) => (
    <>
      {[...(item.next ? [away(item.next), near(item.next)] : []), t(`features.recurring.frequencyLabels.${item.rule.frequency}`)].map((part, index) => <Fragment key={part}>{index > 0 && '・'}<span className="whitespace-nowrap">{part}</span></Fragment>)}
      {[item.account?.name, item.rule.excludeFromStats && t('ui.recurring.statsOut')].filter(Boolean).map((part) => `・${part}`).join('')}
    </>
  );
  const soon = items.filter((item) => item.group === 'soon'), later = items.filter((item) => item.group === 'later'), paused = items.filter((item) => item.group === 'paused');
  const row = (item: Item) => <li key={item.rule.id}><Row icon={icon(item)} title={item.name} detail={detail(item)} amount={money(item)} amountDetail={original(item)} onClick={() => onOpen(item)} /></li>;
  const part = (id: string, title: string, list: Item[]) => list.length > 0 && (
    <Card padded={false} aria-labelledby={id}><CardHeader id={id} title={title} className={HEAD} /><ul className="plan-rows">{list.map(row)}</ul></Card>
  );
  return (
    <>
      {part('recurring-soon', t('ui.recurring.soon'), soon)}
      {part('recurring-later', t(soon.length ? 'ui.recurring.later' : 'ui.recurring.upcoming'), later)}
      {paused.length > 0 && (
        <Card padded={false} aria-labelledby="recurring-paused">
          <CardHeader id="recurring-paused" title={t('ui.recurring.paused')} className={HEAD} />
          <p className="type-body px-4 pb-2 text-text2 tablet:px-5 desktop:px-6">{t('ui.recurring.pausedHint')}</p>
          <ul className="plan-rows">
            {paused.map((item) => (
              <li key={item.rule.id} className="relative">
                <Row
                  icon={icon(item)} title={item.name} detail={[t(`features.recurring.frequencyLabels.${item.rule.frequency}`), item.account?.name ?? ''].filter(Boolean).join('・')} amount={<span className="text-text2">{money(item)}</span>} amountDetail={original(item)}
                  onClick={() => onOpen(item)} className={canWrite ? 'recurring-paused' : undefined}
                />
                {canWrite && <Button type="button" variant="outline" size="sm" className="absolute end-(--pad) top-1/2 -translate-y-1/2" loading={resuming === item.rule.id} aria-label={`${t('ui.recurring.resume')}：${item.name}`} onClick={() => onResume(item)}>{t('ui.recurring.resume')}</Button>}
              </li>
            ))}
          </ul>
        </Card>
      )}
    </>
  );
}
