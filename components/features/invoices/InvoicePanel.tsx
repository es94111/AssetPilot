'use client';

import { ChevronRight, Undo2, X } from 'lucide-react';
import Link from 'next/link';
import { useCallback, useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button, IconButton } from '@/components/ui/button';
import { Money } from '@/components/ui/Money';
import { useLeaving } from '@/components/ui/Presence';
import { Sheet } from '@/components/ui/Sheet';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useToast } from '@/components/ui/Toast';
import { useReferenceLoad } from '@/hooks/useReferenceData';
import { apiGet, getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { referenceKey } from '@/lib/referenceData';
import type { InvoiceDetail } from '@/types/api';
import { isConflict, isGone, isUncertain, settle, write } from '../accounts/save';
import { Note } from '../data-transfer/Note';
import { shortDate } from '../transactions/list/filters';
import { Allocation } from './Allocation';
import { Candidates } from './Candidates';
import type { Expense } from './model';
import { RecordNew } from './RecordNew';
import { InvoiceSlip } from './Slip';
import { useWords } from './useWords';

const urlOf = (id: string) => `/api/invoices/${encodeURIComponent(id)}`;

export function InvoicePanel({ id, desktop, today, position, onChanged, onDecided, onClose }: {
  id: string; desktop: boolean; today: string;
  /** 在「待確認」的第幾張。 */
  position: { at: number; of: number } | null;
  /** 伺服器改好了，換上新的內容。 */
  onChanged: (next: InvoiceDetail) => void;
  /** 這一張決定好了，接著看下一張。 */
  onDecided: (id: string) => void;
  onClose: () => void;
}) {
  const { t, say, reason } = useWords();
  const show = useToast();
  const [ledgerId] = useState(getActiveLedgerId);
  const [detail, setDetail] = useState<InvoiceDetail | null>(null);
  const [failed, setFailed] = useState<unknown>(null);
  const [attempt, setAttempt] = useState(0);
  const [mode, setMode] = useState<'decide' | 'record' | 'move'>('decide');
  /** 正在存哪一個動作。存的期間其他動作都鎖住，才不會同時送出兩個決定。 */
  const [busy, setBusy] = useState('');
  const [error, setError] = useState('');
  const panel = useRef<HTMLElement>(null);
  const heading = useRef<HTMLHeadingElement>(null);
  /** 現在顯示哪一張，關掉後是空字串。晚到的回應不是這一張的就不放上來。 */
  const shown = useRef(id);
  // 接著看下一張時面板不關，只把上一張的內容清掉。
  const [current, setCurrent] = useState(id);
  if (current !== id) { setCurrent(id); setDetail(null); setFailed(null); setMode('decide'); setBusy(''); setError(''); }
  const key = referenceKey(useCurrentUser().user?.id, ledgerId);
  const { reference, failed: referenceFailed, retry: retryReference } = useReferenceLoad(key);

  useLayoutEffect(() => { shown.current = id; return () => { shown.current = ''; }; }, [id]);
  useEffect(() => {
    let active = true;
    setFailed(null);
    apiGet(urlOf(id)).then((next: InvoiceDetail) => { if (active) setDetail(next); }, (reply) => { if (active) setFailed(reply); });
    return () => { active = false; };
  }, [id, attempt]);
  useEffect(() => { panel.current?.focus({ preventScroll: true }); }, []);
  // 一張接一張處理時，新的一張從頭看起，報讀軟體也會念出店名。
  const loadedId = detail?.id;
  const read = useRef('');
  useEffect(() => {
    if (!loadedId) return;
    if (read.current && read.current !== loadedId) { heading.current?.closest('.inv-detail')?.scrollIntoView({ block: 'start' }); heading.current?.focus({ preventScroll: true }); }
    read.current = loadedId;
  }, [loadedId]);

  const take = useCallback((next: InvoiceDetail) => { if (shown.current === next.id) setDetail(next); onChanged(next); }, [onChanged]);

  /** 改發票。沒收到回應時先去問有沒有改好，問不到才說不確定。 */
  const patch = useCallback(async (body: unknown, name: string, done: (next: InvoiceDetail) => boolean): Promise<InvoiceDetail | null> => {
    setBusy(name);
    setError('');
    try {
      const next = await write<InvoiceDetail>('PATCH', urlOf(id), body, ledgerId, (reply) => reply?.id === id);
      take(next);
      return next;
    } catch (failure) {
      if (isUncertain(failure)) {
        await settle();
        const now: InvoiceDetail | null = await apiGet(urlOf(id)).catch(() => null);
        if (now) take(now);
        if (now && done(now)) return now;
        if (shown.current === id) setError(t(now ? 'ui.invoices.notSaved' : 'ui.invoices.unsure'));
      } else if (shown.current === id) {
        setError(reason(failure));
        if (isConflict(failure) || isGone(failure)) setAttempt((value) => value + 1);
      }
      return null;
    } finally {
      if (shown.current === id) setBusy('');
    }
  }, [id, ledgerId, reason, t, take]);

  const shop = detail ? detail.sellerName.trim() || t('features.invoices.unknownSeller') : '';
  async function bind(expense: Pick<Expense, 'id' | 'date' | 'amount' | 'note'>) {
    if (busy || !detail) return;
    const before = detail.transactionId;
    const next = await patch({ transactionId: expense.id }, expense.id, (now) => now.transactionId === expense.id);
    if (!next) return;
    show(t('ui.invoices.bound', { shop, date: shortDate(expense.date, today), amount: say(expense.amount) }), 'success', { action: { label: t('ui.app.undo'), onClick: () => undo({ transactionId: before }, before ? 'ui.invoices.reboundUndone' : 'ui.invoices.undone') } });
    notifyDataChanged('transactions');
    if (shown.current !== id) return; // 等待的時候已經改看別張
    setMode('decide');
    if (!before) onDecided(id);
  }

  async function undo(change: { transactionId: string | null } | { ignored: boolean }, done: string) {
    try {
      take(await write<InvoiceDetail>('PATCH', urlOf(id), change, ledgerId, (reply) => reply?.id === id));
      show(t(done, { shop }), 'success');
    } catch (failure) {
      show(isUncertain(failure) ? t('ui.invoices.undoUnsure') : reason(failure), 'error');
    }
    notifyDataChanged('transactions');
  }

  async function unbind() {
    if (busy || !detail?.transactionId) return;
    const before = detail.transactionId;
    if (!await patch({ transactionId: null }, 'unbind', (now) => now.transactionId === null)) return;
    show(t('ui.invoices.unbound', { shop }), 'success', { action: { label: t('ui.app.undo'), onClick: () => void undo({ transactionId: before }, 'ui.invoices.reboundUndone').then(() => { if (shown.current === id) setAttempt((value) => value + 1); }) } });
    notifyDataChanged('transactions');
  }

  async function ignore(ignored: boolean) {
    if (busy || !detail) return;
    if (!await patch({ ignored }, 'ignore', (now) => now.ignored === ignored)) return;
    if (ignored) show(t('ui.invoices.skip.done', { shop }), 'success', { action: { label: t('ui.app.undo'), onClick: () => void undo({ ignored: false }, 'ui.invoices.skip.undone') } });
    notifyDataChanged('transactions');
    if (ignored && shown.current === id) onDecided(id);
  }

  const linked = !!detail?.transactionId;
  const covered = !!detail?.fullyVoucherCovered;
  const zero = detail?.invoiceTotal === 0;
  const skipped = !!detail?.ignored;
  const deciding = detail && !linked && !covered && !skipped && !zero;
  const categories = reference?.categories ?? null;

  const body = (
    <>
      {!detail && !failed && <Loading className="space-y-4 pt-2"><Skeleton className="h-6 w-40" /><Skeleton className="h-10 w-32" /><Skeleton className="h-40 w-full" /></Loading>}
      {!detail && failed ? <ErrorState className="px-0" title={t(isGone(failed) ? 'ui.invoices.gone' : 'ui.invoices.loadFailed')} hint={t(isGone(failed) ? 'ui.invoices.goneHint' : 'ui.core.errorHint')} onRetry={isGone(failed) ? undefined : () => setAttempt((value) => value + 1)} /> : null}
      {detail && (
        <div className="inv-detail">
          <header>
            {position && <p className="type-sub text-text2 tabular-nums">{t('ui.invoices.position', position)}</p>}
            <h3 ref={heading} tabIndex={-1} className="inv-shop">{shop}</h3>
            <p className="inv-total"><Money value={detail.invoiceTotal} /></p>
            <p className="type-body text-text2">{t('ui.tx.invoice.issued', { date: shortDate(detail.issueDate, today || detail.issueDate) })}</p>
          </header>

          {mode === 'record' && deciding ? (
            <RecordNew detail={detail} reference={reference} referenceFailed={referenceFailed} onRetryReference={retryReference} ledgerId={ledgerId} onCancel={() => setMode('decide')} onBound={(next) => { take(next); setMode('decide'); onDecided(id); }} onUndone={() => { if (shown.current === id) setAttempt((value) => value + 1); }} />
          ) : (
            <>
              {(deciding || mode === 'move') && <Candidates detail={detail} today={today} accounts={reference?.accounts ?? null} busy={busy} onBind={(expense) => void bind(expense)} />}
              {linked && mode !== 'move' && <LinkedTo transactionId={detail.transactionId!} today={today} />}
              {!linked && covered && <Note title={t('ui.invoices.covered.title')}>{t('ui.invoices.covered.hint')}</Note>}
              {!linked && !covered && zero && !skipped && <Note title={t('ui.invoices.zero.title')}>{t('ui.invoices.zero.hint')}</Note>}
              {!linked && !covered && skipped && <Note title={t('ui.invoices.skip.title')}>{t('ui.invoices.skip.hint')}</Note>}
              {error && <Note tone="bad" role="alert">{error}</Note>}
              <InvoiceSlip detail={detail} categories={categories} />
              <Allocation key={`${detail.transactionId}:${detail.allocationMethod}:${detail.voucherAmount}:${detail.fullyVoucherCovered}`} detail={detail} categories={categories} locked={!!busy} onSave={patch} />
            </>
          )}
        </div>
      )}
    </>
  );

  const skipButton = <Button type="button" variant="ghost" loading={busy === 'ignore'} disabled={!!busy && busy !== 'ignore'} onClick={() => void ignore(true)}>{t('ui.invoices.skip.button')}</Button>;
  const footer: ReactNode = mode === 'record' || !detail ? undefined : deciding ? (
    <>
      <Button type="button" variant="outline" disabled={!!busy} onClick={() => { setError(''); setMode('record'); }}>{t('ui.invoices.record.open')}</Button>
      {skipButton}
    </>
  ) : linked ? (
    <>
      <Button type="button" variant="outline" disabled={!!busy} onClick={() => setMode(mode === 'move' ? 'decide' : 'move')}>{t(mode === 'move' ? 'ui.invoices.move.cancel' : 'ui.invoices.move.open')}</Button>
      <Button type="button" variant="ghost" loading={busy === 'unbind'} disabled={!!busy && busy !== 'unbind'} onClick={() => void unbind()}>{t('ui.tx.invoice.unbind')}</Button>
    </>
  ) : covered ? undefined : !skipped ? skipButton : <Button type="button" variant="outline" loading={busy === 'ignore'} disabled={!!busy && busy !== 'ignore'} onClick={() => void ignore(false)}><Undo2 strokeWidth={1.75} aria-hidden="true" />{t('ui.invoices.skip.back')}</Button>;

  const leaving = useLeaving();
  const title = t(deciding ? 'ui.invoices.panel.decide' : 'ui.invoices.panel.title');
  if (!desktop) return <Sheet open onOpenChange={(open) => { if (!open) onClose(); }} title={title} footer={footer} className="tx-sheet">{body}</Sheet>;
  return (
    <aside ref={panel} {...leaving} id="invoice-detail" className="tx-panel" aria-label={title} tabIndex={-1}>
      <header><h2>{title}</h2><IconButton label={t('features.invoices.closeDetail')} icon={<X strokeWidth={1.75} />} onClick={onClose} /></header>
      <div className="tx-panel-body">{body}</div>
      {footer && <footer>{footer}</footer>}
    </aside>
  );
}

/** 已經綁到哪一筆支出，按了就到那一筆。 */
function LinkedTo({ transactionId, today }: { transactionId: string; today: string }) {
  const { t } = useWords();
  const [expense, setExpense] = useState<Expense | null>(null);
  useEffect(() => {
    let active = true;
    setExpense(null);
    apiGet(`/api/transactions/${encodeURIComponent(transactionId)}`).then((next) => { if (active) setExpense(next); }, () => {});
    return () => { active = false; };
  }, [transactionId]);
  return (
    <Link href={`/finance/transactions?tx=${encodeURIComponent(transactionId)}`} className="inv-linked">
      <span className="min-w-0 flex-1">
        <span className="type-sub block text-text2">{t('ui.invoices.linkedTo')}</span>
        <span className="type-row block">{expense ? expense.note?.trim() || t('ui.invoices.noNote') : t('ui.invoices.openExpense')}</span>
        {expense && <span className="type-sub block text-text2">{shortDate(expense.date, today || expense.date)}</span>}
      </span>
      {expense && <Money value={expense.amount} kind="expense" className="type-amount-row" />}
      <ChevronRight aria-hidden="true" strokeWidth={1.75} className="size-5 shrink-0 text-text2" />
    </Link>
  );
}
