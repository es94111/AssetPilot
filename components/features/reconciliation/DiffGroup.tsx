'use client';

import { Check } from 'lucide-react';
import Link from 'next/link';
import { useState } from 'react';
import { Button, buttonVariants } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Money } from '@/components/ui/Money';
import { formatMoney } from '@/lib/money';
import { cn } from '@/lib/utils';
import { useWords } from '../accounts/words';
import { shortDate } from '../transactions/list/filters';
import { exact } from './currency';
import { effect, leftover, signed, type Booked, type BookedItems, type DiffItem, type Mark, type Marks } from './gap';
import { originalLine } from './statement';

/** 一次列出幾筆。沒有選帳戶時，帳上多出來的可能有上千筆。 */
const STEP = 50;

export function DiffGroup({ kind, items, today, lines, marks, booked, canWrite, likely, plain, onMark, onAdd, onVisit }: {
  kind: DiffItem['kind']; items: readonly DiffItem[]; ledgerId: string; today: string; lines: readonly number[]; marks: Marks; booked: BookedItems; canWrite: boolean;
  /** 金額剛好等於差額的那一筆。 */
  likely: string | null;
  /** 只列清單，不要標題和外框。 */
  plain?: boolean;
  onMark: (id: string, mark: Mark | null) => void; onAdd: (item: DiffItem) => void; onVisit: (id: string) => void;
}) {
  const { t } = useWords();
  const [limit, setLimit] = useState(STEP);
  const list = (
    <>
      <ul>
        {items.slice(0, limit).map((item) => <Item key={item.id} {...{ item, today, lines, canWrite, onMark, onAdd, onVisit }} mark={marks[item.id]} booked={booked[item.id]} likely={likely === item.id} />)}
      </ul>
      {items.length > limit && (
        <div className="flex flex-wrap items-center justify-center gap-x-4 gap-y-2 border-t border-line p-3">
          <p className="type-sub text-text2">{t('ui.reconcile.item.shown', { count: limit, total: items.length })}</p>
          <Button type="button" variant="outline" onClick={() => setLimit(limit + STEP)}>{t('ui.reconcile.item.more')}</Button>
        </div>
      )}
    </>
  );
  if (plain) return <div className="rec-plain">{list}</div>;
  const id = `reconcile-${kind}`;
  return (
    <section aria-labelledby={id} className="min-w-0">
      <h3 id={id} className="type-section">{t(`ui.reconcile.group.${kind}`, { count: items.length })}</h3>
      <p className="type-body pt-0.5 pb-3 text-text2">{t(`ui.reconcile.group.${items.length ? kind : 'none'}_hint`)}</p>
      {items.length > 0 && <Card padded={false}>{list}</Card>}
    </section>
  );
}

function Item({ item, today, lines, mark, booked, canWrite, likely, onMark, onAdd, onVisit }: {
  item: DiffItem; today: string; lines: readonly number[]; mark?: Mark; booked?: Booked; canWrite: boolean; likely: boolean;
  onMark: (id: string, mark: Mark | null) => void; onAdd: (item: DiffItem) => void; onVisit: (id: string) => void;
}) {
  const { t, say, hidden } = useWords();
  const plain = (value: number) => (hidden ? say(value) : exact(value));
  const kind = item.direction === 'credit' ? 'income' : 'expense';
  const text = (item.kind === 'ledger_only' ? item.ledgerDescription : item.statementDescription)?.trim() || t('ui.reconcile.item.noText');
  const mismatch = item.kind === 'amount_mismatch';
  const off = effect(item);
  const rest = mark === 'added' ? leftover(item, booked) : 0;
  // 帳上和銀行不完全一樣時，說清楚重新對帳會怎樣。
  const still = mark !== 'added' || !booked ? '' : booked.currency !== 'TWD' ? t('ui.reconcile.item.bookedForeign', { amount: hidden ? say(0) : formatMoney(booked.amount, { currency: booked.currency }) })
    : rest ? t('ui.reconcile.item.bookedOff', { amount: plain(booked.amount), off: plain(Math.abs(rest)) }) : '';
  return (
    <li className="rec-item" data-diff={item.id} data-handled={mark || undefined}>
      <div className="flex min-w-0 flex-wrap items-baseline gap-x-3">
        <p className="type-row min-w-0 flex-1 basis-32 [overflow-wrap:anywhere]">{text}</p>
        {!mismatch && <Money value={Math.abs(signed(item.kind === 'ledger_only' ? item.ledgerAmount : item.statementAmount, item))} kind={kind} format="price" className="type-amount-row" />}
      </div>
      <p className="type-sub text-text2">
        {[shortDate(item.date, today), mismatch && item.ledgerDescription.trim() && t('ui.reconcile.item.inLedger', { text: item.ledgerDescription.trim() }), item.kind !== 'ledger_only' && item.statementLine > 0 && t('ui.reconcile.item.line', { line: originalLine(lines, item.statementLine) })].filter(Boolean).join(' · ')}
      </p>
      {mismatch && (
        <dl className="rec-compare">
          <div><dt>{t('ui.reconcile.item.bank')}</dt><dd><Money value={item.statementAmount} kind={kind} format="price" /></dd></div>
          <div><dt>{t('ui.reconcile.item.ledger')}</dt><dd><Money value={item.ledgerAmount} kind={kind} format="price" /></dd></div>
          <div><dt>{t('ui.reconcile.item.off')}</dt><dd>{t(off < 0 ? 'ui.reconcile.item.offLess' : 'ui.reconcile.item.offMore', { amount: plain(Math.abs(off)) })}</dd></div>
        </dl>
      )}
      {likely && !mark && <p className="type-sub mt-1 font-semibold text-accent-text">{t('ui.reconcile.item.likely')}</p>}
      {still && <p className="type-sub mt-1 text-text2">{still}</p>}
      <div className="mt-1.5 flex flex-wrap items-center gap-2">
        {mark ? (
          <>
            <p className="type-body flex items-center gap-1.5 font-medium text-text2"><Check aria-hidden="true" strokeWidth={2} className="size-4 text-income" />{t(`ui.reconcile.item.${mark}`)}</p>
            {canWrite && <Button type="button" variant="ghost" onClick={() => onMark(item.id, null)} aria-label={t('ui.reconcile.item.unmarkOf', { name: text })}>{t('ui.reconcile.item.unmark')}</Button>}
          </>
        ) : canWrite && (
          <>
            {item.kind === 'statement_only' && <Button type="button" variant="outline" onClick={() => onAdd(item)} aria-label={t('ui.reconcile.item.addOf', { name: text })}>{t('ui.reconcile.item.add')}</Button>}
            {item.ledgerId && <Link href={`/finance/transactions?tx=${encodeURIComponent(item.ledgerId)}`} onClick={() => onVisit(item.id)} className={buttonVariants({ variant: 'outline' })} aria-label={t(mismatch ? 'ui.reconcile.item.fixOf' : 'ui.reconcile.item.openOf', { name: text })}>{t(mismatch ? 'ui.reconcile.item.fix' : 'ui.reconcile.item.open')}</Link>}
            <Button type="button" variant="ghost" onClick={() => onMark(item.id, 'known')} aria-label={t('ui.reconcile.item.markOf', { name: text })}>{t('ui.reconcile.item.mark')}</Button>
          </>
        )}
        {!canWrite && item.ledgerId && <Link href={`/finance/transactions?tx=${encodeURIComponent(item.ledgerId)}`} className={cn(buttonVariants({ variant: 'ghost' }), '-ms-4')}>{t('ui.reconcile.item.open')}</Link>}
      </div>
    </li>
  );
}
