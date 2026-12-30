'use client';

import { ArrowLeft, Check } from 'lucide-react';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import Disclosure from '@/components/ui/Disclosure';
import { Presence } from '@/components/ui/Presence';
import { Loading, Skeleton, SkeletonRows } from '@/components/ui/Skeleton';
import { useToast } from '@/components/ui/Toast';
import { useApiData } from '@/hooks/useApiData';
import { apiGet } from '@/lib/clientApi';
import { isGone } from '../accounts/save';
import { useWords } from '../accounts/words';
import { rangeText } from '../transactions/list/filters';
import type { Category } from '../transactions/list/model';
import { AddMissing } from './AddMissing';
import { exact, statementCurrency } from './currency';
import { DiffGroup } from './DiffGroup';
import { culprit, inOrder, isFixed, splitByPeriod, summarize, type DiffItem } from './gap';
import type { AccountOption, Session } from './types';
import { useMarks } from './useMarks';

/** 一次對帳的結果：先說差多少，再列出差在哪幾筆，處理完就完成。 */
export function Result({ id, ledgerId, canWrite, today, accounts, accountsFailed, onRetryAccounts, categories, onBack }: {
  id: string; ledgerId: string; canWrite: boolean; today: string; accounts: AccountOption[] | null; accountsFailed: boolean; onRetryAccounts: () => void; categories: Category[]; onBack: () => void;
}) {
  const { t, hidden } = useWords();
  const show = useToast();
  const load = useCallback((): Promise<{ session: Session; items: DiffItem[] }> => apiGet(`/api/reconciliation/sessions/${encodeURIComponent(id)}`), [id]);
  const { data, error, reload } = useApiData(load);
  const { marks, booked, done, lines, visited, setMark, setDone, visit } = useMarks(ledgerId, id);
  const [adding, setAdding] = useState<DiffItem | null>(null);
  /** 看不出幣別時選的那一種，下一筆沿用。 */
  const [currency, setCurrency] = useState('');
  const headline = useRef<HTMLHeadingElement>(null);
  const session = data?.session;

  const { inside, outside } = useMemo(() => splitByPeriod(inOrder(data?.items ?? []), session?.periodStart ?? '', session?.periodEnd ?? ''), [data, session]);
  const { gap, known, handled, total } = useMemo(() => summarize(inside, marks, booked), [inside, marks, booked]);
  const likely = useMemo(() => culprit(inside, marks, booked), [inside, marks, booked]);
  const of = (kind: DiffItem['kind']) => inside.filter((item) => item.kind === kind);
  const account = accounts?.find((one) => one.id === session?.accountId);
  const left = total - handled;
  const foreign = (session?.currency || 'TWD') !== 'TWD' || (account?.currency || 'TWD') !== 'TWD';

  // 補記的面板關上後，那顆按鈕已經換掉，焦點放回同一列。
  const last = useRef<string | null>(null);
  useEffect(() => {
    if (adding) { last.current = adding.id; return; }
    if (!last.current) return;
    const row = last.current;
    last.current = null;
    const timer = window.setTimeout(() => { if (document.activeElement === document.body) (document.querySelector<HTMLElement>(`[data-diff="${CSS.escape(row)}"] button, [data-diff="${CSS.escape(row)}"] a`) ?? headline.current)?.focus({ preventScroll: true }); }, 500);
    return () => window.clearTimeout(timer);
  }, [adding]);

  // 去改過的交易，回來時看一次現在的內容。已經改對或刪掉的，不必再自己標示。
  const checked = useRef(new Set<string>());
  useEffect(() => {
    if (!session) return;
    for (const item of inside) {
      if (!item.ledgerId || marks[item.id] || !visited.includes(item.id) || checked.current.has(item.id)) continue;
      checked.current.add(item.id);
      apiGet(`/api/transactions/${encodeURIComponent(item.ledgerId)}`).then((tx) => isFixed(item, tx, session), (failure) => isGone(failure) && isFixed(item, null, session)).then((fixed) => { if (fixed) setMark(item.id, 'fixed'); });
    }
  }, [session, inside, marks, visited, setMark]);

  const backButton = <Button type="button" variant="ghost" className="-ms-3" onClick={onBack}><ArrowLeft aria-hidden="true" strokeWidth={1.75} />{t('ui.reconcile.result.back')}</Button>;
  if (error) return <>{backButton}<Card className="mt-2"><ErrorState error={error} title={isGone(error) ? t('ui.reconcile.result.gone') : undefined} onRetry={isGone(error) ? undefined : reload} /></Card></>;
  if (!session) return <>{backButton}<Loading className="mt-3 grid grid-cols-1 gap-5"><Skeleton className="h-8 w-64" /><Card padded={false}><SkeletonRows count={5} /></Card></Loading></>;

  const now = today || session.periodEnd;
  const title = total === 0 ? t('ui.reconcile.result.same')
    : gap === 0 ? t(left ? 'ui.reconcile.result.evenBut' : 'ui.reconcile.result.settled', { count: left })
      : t(gap < 0 ? 'ui.reconcile.result.less' : 'ui.reconcile.result.more', { amount: hidden ? '•••••' : exact(Math.abs(gap)) });
  const skipped = Object.entries(session.skippedTypes ?? {});
  const groups = { ledgerId, today: now, lines, marks, booked, canWrite, likely, onMark: setMark, onAdd: setAdding, onVisit: visit };

  return (
    <>
      {backButton}
      <section className="rec-result">
        <div className="min-w-0">
          <h2 ref={headline} tabIndex={-1} className="rec-headline outline-none">{title}</h2>
          <p className="type-body mt-1 text-text2">
            {[account?.name ?? (session.accountId ? '' : t('ui.reconcile.import.allAccounts')), session.periodStart && rangeText(session.periodStart, session.periodEnd, now), session.filename].filter(Boolean).join(' · ')}
          </p>
          {foreign && <p className="type-body mt-1 text-text2">{t('ui.reconcile.import.foreignHint')}</p>}
          {known > 0 && <p className="type-body mt-1 text-text2">{t('ui.reconcile.result.known', { count: known })}</p>}
        </div>
        {canWrite && total > 0 && (done ? (
          <p className="type-row flex min-h-11 items-center gap-2 text-text"><Check aria-hidden="true" strokeWidth={2} className="size-5 text-income" />{t('ui.reconcile.result.finished')}</p>
        ) : left === 0 ? (
          <Button type="button" onClick={() => { setDone(true); show(t('ui.reconcile.result.finishedToast'), 'success'); headline.current?.focus({ preventScroll: true }); }}>{t('ui.reconcile.result.finish')}</Button>
        ) : <p role="status" className="type-body font-semibold text-text tabular-nums">{t('ui.reconcile.result.progress', { handled, total })}</p>)}
      </section>
      {canWrite && total > 0 && <p className="type-sub pb-4 text-text2">{t('ui.reconcile.result.device')}</p>}

      <div className="grid grid-cols-1 gap-6">
        <Disclosure title={t('ui.reconcile.result.matched', { count: session.matchedCount })}>
          <p className="type-body text-text2">{t('ui.reconcile.result.matchedHint', { statement: session.statementTotal, ledger: session.ledgerTotal })}</p>
          {skipped.length > 0 && <p className="type-body mt-1 text-text2">{t('ui.reconcile.result.skippedTypes', { detail: skipped.map(([type, count]) => `${type} × ${count}`).join('、') })}</p>}
        </Disclosure>
        {of('amount_mismatch').length > 0 && <DiffGroup {...groups} kind="amount_mismatch" items={of('amount_mismatch')} />}
        {total > 0 && (
          <div className="rec-sides">
            <DiffGroup {...groups} kind="statement_only" items={of('statement_only')} />
            <DiffGroup {...groups} kind="ledger_only" items={of('ledger_only')} />
          </div>
        )}
        {outside.length > 0 && (
          <Disclosure title={t('ui.reconcile.result.outside', { count: outside.length })}>
            <p className="type-body text-text2">{t('ui.reconcile.result.outsideHint')}</p>
            <DiffGroup {...groups} plain kind="ledger_only" items={outside} canWrite={false} />
          </Disclosure>
        )}
      </div>
      <Presence>{adding && (
        <AddMissing item={adding} currency={currency || statementCurrency(session, accounts)} onCurrency={setCurrency} ledgerId={ledgerId} accountId={session.accountId ?? ''} accounts={accounts} accountsFailed={accountsFailed} onRetryAccounts={onRetryAccounts} categories={categories} onClose={() => setAdding(null)} onAdded={(item, money) => setMark(item.id, 'added', money)} onUndone={(item) => setMark(item.id, null)} />
      )}</Presence>
    </>
  );
}
