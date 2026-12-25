'use client';

import { useEffect, useMemo, useState } from 'react';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Field } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { apiGet } from '@/lib/clientApi';
import type { InvoiceCandidate, InvoiceDetail } from '@/types/api';
import { shortDate } from '../transactions/list/filters';
import { DAYS_AFTER, DAYS_BEFORE, findMatches, shiftDate, standsOut, type Expense, type Match } from './model';
import { useWords } from './useWords';

const SHOWN = 3;

/** 這張發票是哪一筆支出：最像的前三筆與理由，都不是的話自己挑日期找。 */
export function Candidates({ detail, today, accounts, busy, onBind }: {
  detail: InvoiceDetail; today: string; accounts: { id: string; name: string }[] | null; busy: string;
  onBind: (expense: Pick<Expense, 'id' | 'date' | 'amount' | 'note'>) => void;
}) {
  const { t } = useWords();
  const [expenses, setExpenses] = useState<Expense[] | null>(null);
  const [error, setError] = useState<unknown>(null);
  const [attempt, setAttempt] = useState(0);
  const [finding, setFinding] = useState(false);
  const { id, issueDate, transactionId } = detail;
  useEffect(() => {
    let active = true;
    setError(null);
    const range = `dateFrom=${shiftDate(issueDate, -DAYS_BEFORE)}&dateTo=${shiftDate(issueDate, DAYS_AFTER)}`;
    apiGet(`/api/transactions?page=1&limit=500&type=expense&includeLinkedInvoice=1&${range}`)
      .then((list) => { if (active) setExpenses(list.items ?? []); }, (reason) => { if (active) setError(reason); });
    return () => { active = false; };
  }, [id, issueDate, transactionId, attempt]);

  const matches = useMemo(() => findMatches(detail, expenses ?? []), [detail, expenses]);
  const best = standsOut(matches);
  const accountName = (expense: Expense) => accounts?.find((account) => account.id === expense.accountId)?.name ?? '';

  return (
    <section aria-labelledby="invoice-match" className="grid grid-cols-1 gap-3">
      <h4 id="invoice-match" className="type-section">{t('ui.invoices.match.title')}</h4>
      {!expenses && !error && <Loading className="space-y-3"><Skeleton className="h-20 w-full rounded-control" /></Loading>}
      {error ? <ErrorState className="px-0 py-4" error={error} onRetry={() => setAttempt((value) => value + 1)} /> : null}
      {expenses && matches.length === 0 && <p className="type-body text-text2">{t('ui.invoices.match.none')}</p>}
      {matches.length > 0 && (
        <ul className="grid grid-cols-1 gap-3">
          {matches.slice(0, SHOWN).map((match, index) => (
            <li key={match.expense.id} className="inv-match" data-best={(best && index === 0) || undefined}>
              {best && index === 0 && <p className="type-sub font-semibold text-accent-text">{t('ui.invoices.match.best')}</p>}
              <div className="flex flex-wrap items-baseline justify-between gap-x-3">
                <b className="type-row min-w-0 [overflow-wrap:anywhere]">{match.expense.note?.trim() || t('ui.invoices.noNote')}</b>
                <Money value={match.expense.amount} kind="expense" className="type-amount-row ms-auto" />
              </div>
              <p className="type-sub text-text2">{[shortDate(match.expense.date, today || issueDate), accountName(match.expense)].filter(Boolean).join(' · ')}</p>
              <p className="type-sub text-text2"><Why match={match} /></p>
              <Button type="button" variant={best && index === 0 ? 'default' : 'outline'} className="mt-2 w-full" loading={busy === match.expense.id} disabled={!!busy && busy !== match.expense.id} onClick={() => onBind(match.expense)}>{t('ui.invoices.match.bind')}</Button>
            </li>
          ))}
        </ul>
      )}
      {!finding ? <Button type="button" variant="link" className="-ms-1 justify-self-start px-1" onClick={() => setFinding(true)}>{t(matches.length ? 'ui.invoices.match.other' : 'ui.invoices.match.find')}</Button>
        : <FindByDate detail={detail} busy={busy} today={today} onBind={onBind} />}
    </section>
  );
}

/** 為什麼覺得是這一筆。金額差多少也要跟著「隱藏金額」。 */
function Why({ match: { days, off, sameShop } }: { match: Match }) {
  const { t, say } = useWords();
  return [
    days === 0 ? t('ui.invoices.why.sameDay') : t(days > 0 ? 'ui.invoices.why.later' : 'ui.invoices.why.earlier', { count: Math.abs(days) }),
    off === 0 ? t('ui.invoices.why.sameAmount') : t(off < 0 ? 'ui.invoices.why.less' : 'ui.invoices.why.more', { amount: say(Math.abs(off)) }),
    sameShop && t('ui.invoices.why.sameShop'),
  ].filter(Boolean).join('、');
}

/** 選一個日期，列出那天可以綁的支出。伺服器已經排除綁了別張發票、外幣和手續費的。 */
function FindByDate({ detail, busy, today, onBind }: { detail: InvoiceDetail; busy: string; today: string; onBind: (expense: Pick<Expense, 'id' | 'date' | 'amount' | 'note'>) => void }) {
  const { t, reason } = useWords();
  const [date, setDate] = useState(detail.issueDate);
  const [state, setState] = useState<{ date: string; found?: InvoiceCandidate[]; error?: string } | null>(null);
  const ready = state?.date === date ? state : null;
  useEffect(() => {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) return;
    let active = true;
    apiGet(`/api/invoices/${encodeURIComponent(detail.id)}/candidates?date=${encodeURIComponent(date)}`).then(
      (reply: { candidates: InvoiceCandidate[] }) => { if (active) setState({ date, found: reply.candidates.filter(({ id }) => id !== detail.transactionId) }); },
      (failure) => { if (active) setState({ date, error: reason(failure) }); },
    );
    return () => { active = false; };
  }, [date, detail.id, detail.transactionId, reason]);
  return (
    <div className="grid grid-cols-1 gap-2 border-t border-line pt-3">
      <Field label={t('features.invoices.transactionDate')} type="date" value={date} max={today || undefined} autoFocus disabled={!!busy} onChange={(event) => setDate(event.target.value)} />
      <div aria-live="polite" className="type-body">
        {!date ? null : !ready ? <p className="py-2 text-text2">{t('ui.invoices.match.looking')}</p> : ready.error ? <p role="alert" className="py-2 font-medium text-danger">{ready.error}</p> : ready.found?.length === 0 ? <p className="py-2 text-text2">{t('features.invoices.noExpenses')}</p> : (
          <ul className="inv-found">
            {ready.found?.map((candidate) => (
              <li key={candidate.id}>
                <span className="min-w-0 flex-1 basis-[6rem]">
                  <b className="type-row block [overflow-wrap:anywhere]">{candidate.note.trim() || t('ui.invoices.noNote')}</b>
                  <span className="type-sub block text-text2">{candidate.accountName}</span>
                </span>
                <Money value={candidate.amount} kind="expense" className="type-amount-row" />
                <Button type="button" variant="outline" size="sm" loading={busy === candidate.id} disabled={!!busy && busy !== candidate.id} aria-label={t('ui.invoices.match.bindTo', { name: candidate.note.trim() || t('ui.invoices.noNote') })} onClick={() => onBind(candidate)}>{t('ui.invoices.match.bindShort')}</Button>
              </li>
            ))}
          </ul>
        )}
      </div>
    </div>
  );
}
