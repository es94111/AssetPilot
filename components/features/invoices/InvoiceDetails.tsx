'use client';

import { useEffect, useState, type FormEvent } from 'react';
import { Link2, Unlink2, X } from 'lucide-react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/Input';
import Select from '@/components/ui/Select';
import { apiGet, apiPatch } from '@/lib/clientApi';
import type { InvoiceAllocationMethod } from '@/lib/invoiceCore';
import type { InvoiceCandidate, InvoiceDetail } from '@/lib/invoiceStore';

export const invoiceMoney = new Intl.NumberFormat('zh-TW', {
  style: 'currency', currency: 'TWD', maximumFractionDigits: 2,
});

export function InvoiceTotals({ invoice }: {
  invoice: Pick<InvoiceDetail, 'invoiceTotal' | 'paidAmount' | 'voucherAmount'>;
}) {
  const { t } = useT();
  const totals = [
    ['features.invoices.invoiceTotal', invoice.invoiceTotal],
    ['features.invoices.paidAmount', invoice.paidAmount],
    ['features.invoices.voucherAmount', invoice.voucherAmount],
  ] as const;
  return (
    <dl className="grid gap-2 rounded-2xl bg-[var(--surface-subtle)] p-4 sm:grid-cols-3">
      {totals.map(([key, amount]) => (
        <div key={key} className="flex flex-wrap justify-between gap-2 sm:block">
          <dt className="text-sm text-[var(--text-secondary)]">{t(key)}</dt>
          <dd className="font-semibold tabular-nums">{amount === null ? '—' : invoiceMoney.format(amount)}</dd>
        </div>
      ))}
    </dl>
  );
}

export function InvoiceItemSubtotal({ subtotal }: { subtotal: string | null }) {
  const { t } = useT();
  return subtotal
    ? t('features.invoices.itemSubtotal', { amount: invoiceMoney.format(Number(subtotal)) })
    : t('features.invoices.unknownSubtotal');
}

type Category = { id: string; name: string; type: string; parentId?: string | null };
type Props = {
  invoice: InvoiceDetail;
  onChange: (next: InvoiceDetail) => void;
  onSavingChange: (saving: boolean) => void;
  onClose: () => void;
};

function draftFor(invoice: InvoiceDetail) {
  return invoice.items.map((item) => ({
    id: item.id,
    categoryId: item.categoryId ?? '',
    amount: (item.manualAmount ?? item.netAmount)?.toString() ?? '',
  }));
}

export default function InvoiceDetails({ invoice, onChange, onSavingChange, onClose }: Props) {
  const { t } = useT();
  const label = (key: string, values?: Record<string, string | number>) => t(`features.invoices.${key}`, values);
  const [method, setMethod] = useState(invoice.allocationMethod);
  const [voucher, setVoucher] = useState(invoice.voucherAmount?.toString() ?? '');
  const [fullyVoucherCovered, setFullyVoucherCovered] = useState(invoice.fullyVoucherCovered);
  const [draft, setDraft] = useState(() => draftFor(invoice));
  const [date, setDate] = useState(invoice.issueDate);
  const [categories, setCategories] = useState<Category[]>([]);
  const [candidates, setCandidates] = useState<InvoiceCandidate[]>([]);
  const [transactionId, setTransactionId] = useState(invoice.transactionId ?? '');
  const [candidateBusy, setCandidateBusy] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [candidateError, setCandidateError] = useState('');
  const [categoryError, setCategoryError] = useState('');
  const [saved, setSaved] = useState(false);
  const endpoint = '/api/invoices/' + encodeURIComponent(invoice.id);

  useEffect(() => {
    let active = true;
    apiGet('/api/categories')
      .then((data: Category[]) => { if (active) setCategories(data.filter((category) => category.type === 'expense')); })
      .catch((reason: Error) => { if (active) setCategoryError(reason.message); });
    return () => { active = false; };
  }, []);

  useEffect(() => {
    let active = true;
    setCandidates([]);
    setTransactionId(invoice.transactionId ?? '');
    if (!date || invoice.fullyVoucherCovered) {
      setCandidateBusy(false);
      return;
    }
    setCandidateBusy(true);
    setCandidateError('');
    apiGet(endpoint + '/candidates?date=' + encodeURIComponent(date))
      .then((data: { candidates: InvoiceCandidate[] }) => { if (active) setCandidates(data.candidates); })
      .catch((reason: Error) => { if (active) setCandidateError(reason.message); })
      .finally(() => { if (active) setCandidateBusy(false); });
    return () => { active = false; };
  }, [date, endpoint, invoice.transactionId, invoice.fullyVoucherCovered]);

  async function save(body: unknown) {
    setBusy(true);
    onSavingChange(true);
    setError('');
    setSaved(false);
    try {
      const next = await apiPatch(endpoint, body) as InvoiceDetail;
      setDraft(draftFor(next));
      setMethod(next.allocationMethod);
      setVoucher(next.voucherAmount?.toString() ?? '');
      setFullyVoucherCovered(next.fullyVoucherCovered);
      onChange(next);
      setSaved(true);
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : t('uxTransactionLoadFailed'));
    } finally {
      setBusy(false);
      onSavingChange(false);
    }
  }

  function saveAllocation(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    void save({
      allocationMethod: method,
      voucherAmount: voucher === '' ? null : Number(voucher),
      fullyVoucherCovered,
      items: draft.map((line, index) => ({
        id: line.id,
        categoryId: line.categoryId || null,
        manualAmount: method === 'manual' && invoice.transactionId !== null && invoice.paidAmount !== null
          ? (line.amount === '' ? null : Number(line.amount))
          : invoice.items[index].manualAmount,
      })),
    });
  }

  function updateLine(id: string, change: { categoryId?: string; amount?: string }) {
    setDraft((lines) => lines.map((line) => line.id === id ? { ...line, ...change } : line));
  }

  const hasPayment = invoice.transactionId !== null && invoice.paidAmount !== null;
  const editableAmounts = method === 'manual' && hasPayment;
  const hasCandidate = candidates.some((candidate) => candidate.id === transactionId);
  const categorizedOptions = [
    { value: '', label: label('useTransactionCategory') },
    ...categories.map((category) => ({
      value: category.id,
      label: [categories.find((parent) => parent.id === category.parentId)?.name, category.name].filter(Boolean).join(' › '),
    })),
  ];
  const draftTotal = draft.reduce((total, line) => total + (Number(line.amount) || 0), 0);

  return (
    <section aria-labelledby="invoice-detail-title" aria-busy={busy} className="kawaii-sticker min-w-0 space-y-5 p-4 sm:p-6">
      <div className="flex items-start justify-between gap-3">
        <div className="min-w-0">
          <h2 id="invoice-detail-title" className="break-words text-xl font-bold">{invoice.sellerName || label('unknownSeller')}</h2>
          <p className="mt-1 text-sm text-[var(--text-secondary)]">{invoice.invoiceNumber} · {invoice.issueDate}</p>
        </div>
        <Button variant="ghost" size="icon" aria-label={label('closeDetail')} onClick={onClose} disabled={busy}><X /></Button>
      </div>
      <InvoiceTotals invoice={invoice} />
      <div className="border-b border-[var(--border)] pb-4">
        <h3 className="mb-3 text-base font-semibold">{label('matchTitle')}</h3>
        {invoice.matchReason && <p className="mb-3 text-sm text-[var(--text-secondary)]">{label(invoice.matchReason)}</p>}
        {!invoice.fullyVoucherCovered && (
          <>
            <div className="grid items-start gap-x-3 sm:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]">
              <Input label={label('transactionDate')} type="date" value={date} onChange={(event) => setDate(event.target.value)} disabled={busy} />
              <Select
                label={label('transaction')}
                value={hasCandidate ? transactionId : ''}
                disabled={busy || candidateBusy || candidates.length === 0}
                onChange={(event) => setTransactionId(event.target.value)}
                options={[
                  { value: '', label: label(candidateBusy ? 'loading' : candidates.length ? 'chooseExpense' : 'noExpenses') },
                  ...candidates.map((candidate) => ({
                    value: candidate.id,
                    label: [invoiceMoney.format(candidate.amount), candidate.note, candidate.accountName].filter(Boolean).join(' · '),
                  })),
                ]}
              />
            </div>
            {candidateError && <p role="alert" className="mb-3 text-sm text-[var(--danger)]">{candidateError}</p>}
            <div className="flex flex-wrap gap-2">
              <Button type="button" size="sm" onClick={() => void save({ transactionId })} disabled={busy || !hasCandidate}>
                <Link2 />{label('bindExpense')}
              </Button>
              {invoice.transactionId && (
                <Button type="button" size="sm" variant="outline" onClick={() => void save({ transactionId: null })} disabled={busy}>
                  <Unlink2 />{label('unbindExpense')}
                </Button>
              )}
            </div>
          </>
        )}
      </div>
      <form onSubmit={saveAllocation}>
        <fieldset disabled={busy}>
          <legend className="mb-3 text-base font-semibold">{label('allocation')}</legend>
          <div className="grid gap-x-3 sm:grid-cols-2">
            <Select label={label('allocationMethod')} value={method}
              onChange={(event) => setMethod(event.target.value as InvoiceAllocationMethod)}
              options={[{ value: 'proportional', label: label('proportional') }, { value: 'manual', label: label('manual') }]} />
            <Input label={label('voucherAmount')} type="number" min={0} step={1} value={voucher}
              disabled={fullyVoucherCovered} onChange={(event) => setVoucher(event.target.value)} />
          </div>
          {!invoice.transactionId && invoice.invoiceTotal > 0 && (
            <label className="mb-3 flex min-h-11 items-center gap-2 text-sm">
              <input type="checkbox" className="size-4 accent-primary" checked={fullyVoucherCovered}
                onChange={(event) => {
                  setFullyVoucherCovered(event.target.checked);
                  if (event.target.checked) setVoucher(String(invoice.invoiceTotal));
                }} />
              {label('markFullyVoucherCovered')}
            </label>
          )}
          {categoryError && <p role="alert" className="mb-3 text-sm text-[var(--danger)]">{categoryError}</p>}
          {invoice.items.length === 0 && <p className="mb-3 text-sm text-[var(--text-secondary)]">{label('noItems')}</p>}
          {invoice.allocationStatus === 'pending' && <p className="mb-3 text-sm text-[var(--text-secondary)]">{label('pendingAllocation')}</p>}
          <ul className="divide-y divide-[var(--border)]">
            {invoice.items.map((item, index) => (
              <li key={item.id} className="grid items-start gap-x-3 pt-3 sm:grid-cols-[minmax(0,1.3fr)_minmax(0,1fr)]">
                <div className="min-w-0">
                  <p className="break-words text-sm font-semibold">{item.name}</p>
                  <p className="my-1 text-xs text-[var(--text-secondary)]">
                    {item.quantity && item.unitPrice ? item.quantity + ' × ' + invoiceMoney.format(Number(item.unitPrice)) + ' · ' : ''}
                    <InvoiceItemSubtotal subtotal={item.subtotal} />
                  </p>
                  {!editableAmounts && item.netAmount !== null && <p className="text-sm font-medium tabular-nums">{label('itemAmount', { amount: invoiceMoney.format(item.netAmount) })}</p>}
                  {editableAmounts && <Input type="number" min={0} step={1} aria-label={label('itemAmountInput', { name: item.name })}
                    value={draft[index]?.amount ?? ''} onChange={(event) => updateLine(item.id, { amount: event.target.value })} />}
                </div>
                <Select aria-label={label('itemCategoryInput', { name: item.name })} value={draft[index]?.categoryId ?? ''}
                  disabled={Boolean(categoryError)} onChange={(event) => updateLine(item.id, { categoryId: event.target.value })}
                  options={categorizedOptions} />
              </li>
            ))}
          </ul>
          {editableAmounts && <p className="mb-3 text-sm text-[var(--text-secondary)]">
            {label('amountProgress', { amount: invoiceMoney.format(draftTotal), total: invoiceMoney.format(invoice.paidAmount ?? 0) })}
          </p>}
          {invoice.unallocatedAmount > 0 && <p className="mb-3 text-sm text-[var(--text-secondary)]">
            {label('unallocatedAmount', { amount: invoiceMoney.format(invoice.unallocatedAmount) })}
          </p>}
          <Button type="submit" disabled={busy || Boolean(categoryError)}>{label('saveAllocation')}</Button>
        </fieldset>
      </form>
      {saved && <p role="status" className="text-sm text-[var(--income)]">{label('saved')}</p>}
      {error && <p role="alert" className="text-sm text-[var(--danger)]">{error}</p>}
    </section>
  );
}
