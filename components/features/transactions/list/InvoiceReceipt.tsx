'use client';

import { ChevronDown, ReceiptText } from 'lucide-react';
import Link from 'next/link';
import { useEffect, useMemo, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Money } from '@/components/ui/Money';
import { Presence } from '@/components/ui/Presence';
import { Row } from '@/components/ui/Row';
import { Loading, Skeleton, SkeletonRows } from '@/components/ui/Skeleton';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError, apiFetch, apiGet, apiPatch, getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import type { InvoiceDetail, InvoiceList, InvoiceSummary } from '@/types/api';
import { shortDate } from './filters';
import { groupCategories, type Category, type Tx } from './model';

type State = { status: 'loading' | 'failed' | 'changed' } | { status: 'ready'; detail: InvoiceDetail };
const urlOf = (id: string) => `/api/invoices/${encodeURIComponent(id)}`;
const isGone = (error: unknown) => error instanceof ApiResponseError && error.status === 404;

/** 這筆支出的發票，畫成一張收據。沒有發票時可以找一張來綁。 */
export default function InvoiceReceipt({ tx, categories, canWrite }: { tx: Tx; categories: Category[]; canWrite: boolean }) {
  const { t } = useT();
  const [picking, setPicking] = useState(false);
  if (tx.linkedInvoice) return <Receipt tx={tx} categories={categories} canWrite={canWrite} />;
  if (!canWrite || (tx.currency && tx.currency !== 'TWD')) return null; // 電子發票只有新台幣
  return (
    <>
      <Button type="button" variant="outline" className="mt-5 w-full" onClick={() => setPicking(true)}><ReceiptText strokeWidth={1.75} aria-hidden="true" />{t('ui.tx.invoice.bind')}</Button>
      <Presence>{picking && <InvoicePicker tx={tx} onClose={() => setPicking(false)} />}</Presence>
    </>
  );
}

function Receipt({ tx, categories, canWrite }: { tx: Tx; categories: Category[]; canWrite: boolean }) {
  const { t } = useT();
  const show = useToast();
  const { id, invoiceNumber } = tx.linkedInvoice!;
  const [state, setState] = useState<State>({ status: 'loading' });
  const [attempt, setAttempt] = useState(0);
  const [saving, setSaving] = useState<{ itemId: string; value: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const [sorting, setSorting] = useState(false);
  const [error, setError] = useState('');
  const [ledgerId] = useState(getActiveLedgerId);
  const groups = useMemo(() => groupCategories(categories, 'expense'), [categories]);
  const names = useMemo(() => new Map(categories.map((category) => [category.id, category.name])), [categories]);
  const editable = canWrite && groups.length > 0 && sorting;

  useEffect(() => {
    const request = new AbortController();
    const live = () => !request.signal.aborted && getActiveLedgerId() === ledgerId;
    apiFetch(urlOf(id), { cache: 'no-store', signal: request.signal }).then(
      (detail: InvoiceDetail) => { if (live()) setState(detail.id === id && detail.transactionId === tx.id ? { status: 'ready', detail } : { status: 'changed' }); },
      (reason) => { if (live()) setState({ status: isGone(reason) ? 'changed' : 'failed' }); },
    );
    return () => request.abort();
  }, [attempt, id, ledgerId, tx.id]);

  /** 送出修改。發票已經改綁到別處時不能套用，改成說明。 */
  async function patch(body: unknown) {
    setError('');
    try {
      const next = await apiPatch(urlOf(id), body) as InvoiceDetail;
      if (getActiveLedgerId() !== ledgerId) return false;
      return next;
    } catch (reason) {
      if (getActiveLedgerId() !== ledgerId) return false;
      if (isGone(reason)) setState({ status: 'changed' });
      else setError(reason instanceof TypeError ? t('ui.tx.noConnection') : (reason as Error).message);
      return false;
    }
  }

  async function changeCategory(itemId: string, value: string) {
    if (saving) return;
    setSaving({ itemId, value });
    const next = await patch({ itemCategories: [{ id: itemId, categoryId: value || null }] });
    setSaving(null);
    if (!next) return;
    if (next.transactionId !== tx.id) { setState({ status: 'changed' }); return; }
    setState({ status: 'ready', detail: next });
    show(t('ui.tx.invoice.itemSaved'), 'success');
    notifyDataChanged('transactions');
  }

  async function unbind() {
    setBusy(true);
    const next = await patch({ transactionId: null });
    setBusy(false);
    if (!next) return;
    show(t('ui.tx.invoice.unbound', { number: invoiceNumber }), 'success', {
      action: { label: t('ui.tx.invoice.rebind'), onClick: () => { apiPatch(urlOf(id), { transactionId: tx.id }).then(() => notifyDataChanged('transactions'), (reason: Error) => show(reason.message, 'error')); } },
    });
    notifyDataChanged('transactions');
  }

  const detail = state.status === 'ready' ? state.detail : null;
  const discounted = detail && (Number(detail.voucherAmount) > 0 || (detail.paidAmount !== null && detail.paidAmount !== detail.invoiceTotal));
  return (
    <section className="tx-slip" aria-label={t('ui.tx.invoice.title')} aria-busy={state.status === 'loading' || undefined}>
      <header><h4>{t('ui.tx.invoice.title')}</h4><span>{invoiceNumber.replace(/^([A-Z]{2})(\d{8})$/, '$1-$2')}</span></header>
      {state.status === 'loading' && <Loading className="space-y-3 pt-2"><Skeleton /><Skeleton /><Skeleton className="w-24" /></Loading>}
      {state.status === 'failed' && (
        <div className="tx-slip-state" role="alert">
          <p>{t('ui.tx.invoice.failed')}</p>
          <Button type="button" variant="outline" onClick={() => { setState({ status: 'loading' }); setAttempt((value) => value + 1); }}>{t('ui.core.tryAgain')}</Button>
        </div>
      )}
      {state.status === 'changed' && (
        <div className="tx-slip-state" role="alert">
          <p>{t('ui.tx.invoice.changed')}</p>
          <Button type="button" variant="outline" onClick={() => notifyDataChanged('transactions')}>{t('ui.tx.invoice.reload')}</Button>
        </div>
      )}
      {detail && (
        <>
          <p className="tx-slip-seller">{detail.sellerName.trim() || t('features.invoices.unknownSeller')} · {t('ui.tx.invoice.issued', { date: detail.issueDate.replaceAll('-', '/') })}</p>
          <ul>
            {detail.items.map((item) => {
              const value = saving?.itemId === item.id ? saving.value : item.categoryId ?? '';
              const quantity = Number(item.quantity);
              return (
                <li key={item.id}>
                  <div className="tx-slip-line">
                    <span>{item.name}{quantity > 1 && <small> × {quantity}{item.unitPrice !== null && <> @<Money value={item.unitPrice} /></>}</small>}</span>
                    <b>{item.subtotal === null ? '—' : <Money value={item.subtotal} />}</b>
                  </div>
                  {(editable || discounted || item.categoryId) && <div className="tx-slip-line is-sub">
                    {editable ? (
                      <span className="tx-slip-pick">
                      <select data-ui="" aria-label={t('ui.tx.invoice.itemCategory', { name: item.name })} value={value} disabled={saving !== null} onChange={(event) => void changeCategory(item.id, event.target.value)}>
                        <option value="">{t('ui.tx.invoice.sameCategory')}</option>
                        {groups.map(({ parent, children }) => (children.length ? (
                          <optgroup key={parent.id} label={parent.name}>
                            {value === parent.id && <option value={parent.id}>{parent.name}</option>}
                            {children.map((child) => <option key={child.id} value={child.id}>{child.name}</option>)}
                          </optgroup>
                        ) : <option key={parent.id} value={parent.id}>{parent.name}</option>))}
                        {value && !names.has(value) && <option value={value}>{t('ui.tx.chosenCategory')}</option>}
                      </select>
                      <ChevronDown aria-hidden="true" />
                      </span>
                    ) : <span>{item.categoryId && (names.get(item.categoryId) ?? t('ui.tx.chosenCategory'))}</span>}
                    {discounted && item.netAmount !== null && <span>{t('ui.tx.invoice.netPaid')} <Money value={item.netAmount} /></span>}
                  </div>}
                </li>
              );
            })}
          </ul>
          {detail.items.length === 0 && <p>{t('features.invoices.noItems')}</p>}
          {detail.allocationStatus === 'pending' && <p className="type-sub text-text2">{t('features.invoices.pendingAllocation')}</p>}
          <dl>
            <div><dt>{t('ui.tx.invoice.total', { count: detail.items.length })}</dt><dd><Money value={detail.invoiceTotal} /></dd></div>
            {discounted && <div><dt>{t('ui.tx.invoice.paid')}</dt><dd><Money value={detail.paidAmount} /></dd></div>}
            {Number(detail.voucherAmount) > 0 && <div><dt>{t('ui.tx.invoice.voucher')}</dt><dd><Money value={detail.voucherAmount} /></dd></div>}
          </dl>
          {canWrite && (
            <div className="tx-slip-actions">
              {detail.items.length > 0 && groups.length > 0 && <Button type="button" variant="link" className="-mx-1 px-1" aria-expanded={sorting} onClick={() => setSorting(!sorting)}>{t(sorting ? 'ui.tx.invoice.sortDone' : 'ui.tx.invoice.sortItems')}</Button>}
              <Button type="button" variant="link" className="-mx-1 px-1" loading={busy} onClick={unbind}>{t('ui.tx.invoice.unbind')}</Button>
            </div>
          )}
        </>
      )}
      {error && <p role="alert" className="type-body pb-2 font-medium text-danger">{error}</p>}
    </section>
  );
}

const SHOWN = 30;
const daysApart = (a: string, b: string) => Math.abs(Date.parse(a) - Date.parse(b)) / 86_400_000;

/** 還沒綁定的發票，日期和金額最接近的排在前面。 */
function InvoicePicker({ tx, onClose }: { tx: Tx; onClose: () => void }) {
  const { t } = useT();
  const show = useToast();
  const [invoices, setInvoices] = useState<InvoiceSummary[] | null>(null);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState('');
  useEffect(() => {
    let active = true;
    const far = (invoice: InvoiceSummary) => daysApart(invoice.issueDate, tx.date) + (invoice.invoiceTotal === Number(tx.amount) ? 0 : 3 + Math.abs(invoice.invoiceTotal - Number(tx.amount)) / 100);
    apiGet('/api/invoices?bindingStatus=unlinked&limit=100').then(
      (list: InvoiceList) => { if (active) setInvoices(list.invoices.filter((invoice) => !invoice.fullyVoucherCovered).sort((a, b) => far(a) - far(b)).slice(0, SHOWN)); },
      (reason: Error) => { if (active) setError(reason instanceof TypeError ? t('ui.tx.noConnection') : reason.message); },
    );
    return () => { active = false; };
  }, [t, tx.amount, tx.date]);

  async function bind(invoice: InvoiceSummary) {
    if (busy) return;
    setBusy(invoice.id);
    setError('');
    try {
      await apiPatch(urlOf(invoice.id), { transactionId: tx.id });
      show(t('ui.tx.invoice.boundTo', { number: invoice.invoiceNumber }), 'success');
      onClose();
      notifyDataChanged('transactions');
    } catch (reason) {
      setError(reason instanceof TypeError ? t('ui.tx.noConnection') : (reason as Error).message);
      setBusy('');
    }
  }

  return (
    <Dialog open onOpenChange={(open) => { if (!open) onClose(); }}>
      <DialogContent className="tx-dialog sm:max-w-md">
        <DialogHeader>
          <DialogTitle>{t('ui.tx.invoice.pick')}</DialogTitle>
          <DialogDescription>{t('ui.tx.invoice.pickHint')}</DialogDescription>
        </DialogHeader>
        {!invoices && !error && <SkeletonRows count={3} />}
        {invoices && invoices.length > 0 && (
          <ul className="tx-dialog-list -mx-5">
            {invoices.map((invoice) => (
              <li key={invoice.id}>
                <Row
                  title={invoice.sellerName.trim() || t('features.invoices.unknownSeller')} detail={`${shortDate(invoice.issueDate, tx.date)} · ${invoice.invoiceNumber}`}
                  amount={<Money value={invoice.invoiceTotal} />} className={busy === invoice.id ? 'px-5 opacity-60' : 'px-5'} onClick={() => bind(invoice)}
                />
              </li>
            ))}
          </ul>
        )}
        {invoices?.length === 0 && <p className="type-body text-text2">{t('ui.tx.invoice.none')}</p>}
        {error && <p role="alert" className="type-body font-medium text-danger">{error}</p>}
        <DialogFooter>
          <Link href="/finance/invoices" className={buttonVariants({ variant: 'ghost' })}>{t('ui.tx.invoice.all')}</Link>
          <Button type="button" variant="outline" onClick={onClose}>{t('common.cancel')}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
