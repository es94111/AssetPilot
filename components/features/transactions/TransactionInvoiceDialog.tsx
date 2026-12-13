'use client';

import { useEffect, useRef, useState } from 'react';
import { ReceiptText } from 'lucide-react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import Select from '@/components/ui/Select';
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { ApiResponseError, apiFetch, apiPatch, getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import type { LinkedInvoiceSummary } from '@/lib/invoiceCore';
import type { InvoiceDetail } from '@/lib/invoiceStore';
import { InvoiceItemSubtotal, InvoiceTotals, invoiceMoney } from '@/components/features/invoices/InvoiceDetails';

export type TransactionInvoiceSelection = {
  invoice: LinkedInvoiceSummary;
  transactionId: string;
  ledgerId: string;
  trigger: HTMLButtonElement;
  row: HTMLElement | null;
};

export function TransactionInvoiceButton({ invoice, onOpen }: {
  invoice: LinkedInvoiceSummary;
  onOpen: (trigger: HTMLButtonElement) => void;
}) {
  const { t } = useT();
  const seller = invoice.sellerName.trim() || t('features.invoices.unknownSeller');
  return (
    <button
      type="button"
      aria-haspopup="dialog"
      aria-label={t('features.invoices.openDetail', { number: invoice.invoiceNumber, seller })}
      className="inline-flex min-h-11 max-w-full items-center gap-2 rounded-lg px-2 text-start text-xs font-medium text-[var(--primary-solid)] hover:bg-[var(--surface-hover)] focus-visible:outline-2 focus-visible:outline-[var(--focus-ring)]"
      onClick={(event) => onOpen(event.currentTarget)}
    >
      <ReceiptText size={16} className="shrink-0" aria-hidden="true" />
      <span className="min-w-0 wrap-anywhere">{invoice.invoiceNumber} · {seller}</span>
    </button>
  );
}

type DetailState =
  | { status: 'loading' | 'unavailable' | 'changed' }
  | { status: 'ready'; detail: InvoiceDetail };

export type TransactionInvoiceCategory = {
  id: string;
  name: string;
  type?: string;
  parentId?: string | null;
};

export default function TransactionInvoiceDialog({ selection, categories, canWrite, onClose, onBindingChanged, onItemCategoriesChanged }: {
  selection: TransactionInvoiceSelection;
  categories: ReadonlyArray<TransactionInvoiceCategory>;
  canWrite: boolean;
  onClose: () => void;
  onBindingChanged: (transactionId: string, invoiceId: string) => Promise<boolean>;
  onItemCategoriesChanged: () => void;
}) {
  const { t } = useT();
  const label = (key: string, values?: Record<string, string | number>) => t(`features.invoices.${key}`, values);
  const [state, setState] = useState<DetailState>({ status: 'loading' });
  const [attempt, setAttempt] = useState(0);
  const [refreshAttempt, setRefreshAttempt] = useState(0);
  const [refreshStatus, setRefreshStatus] = useState<'loading' | 'complete' | 'failed'>('loading');
  const [savingItemId, setSavingItemId] = useState<string | null>(null);
  const [pendingCategory, setPendingCategory] = useState<{ itemId: string; categoryId: string } | null>(null);
  const [saveError, setSaveError] = useState('');
  const [saved, setSaved] = useState(false);
  const categoriesChanged = useRef(false);
  const { invoice, transactionId, ledgerId, trigger, row } = selection;
  const bindingChanged = state.status === 'changed';

  useEffect(() => {
    const request = new AbortController();
    const isCurrent = () => !request.signal.aborted && getActiveLedgerId() === ledgerId;
    if (isCurrent()) {
      apiFetch('/api/invoices/' + encodeURIComponent(invoice.id), { cache: 'no-store', signal: request.signal })
        .then((detail: InvoiceDetail) => {
          if (!isCurrent()) return;
          if (detail.id !== invoice.id || detail.transactionId !== transactionId) {
            setState({ status: 'changed' });
          } else {
            setState({ status: 'ready', detail });
          }
        })
        .catch((error: unknown) => {
          if (!isCurrent()) return;
          if (error instanceof ApiResponseError && error.status === 404) setState({ status: 'changed' });
          else setState({ status: 'unavailable' });
        });
    }
    return () => request.abort();
  }, [attempt, invoice.id, ledgerId, transactionId]);

  useEffect(() => {
    if (!bindingChanged || getActiveLedgerId() !== ledgerId) return;
    let cancelled = false;
    onBindingChanged(transactionId, invoice.id).then((updated) => {
      if (!cancelled && getActiveLedgerId() === ledgerId) {
        setRefreshStatus(updated ? 'complete' : 'failed');
      }
    });
    return () => { cancelled = true; };
  }, [bindingChanged, invoice.id, ledgerId, onBindingChanged, refreshAttempt, transactionId]);

  const detail = state.status === 'ready' ? state.detail : null;
  const seller = (detail?.sellerName ?? invoice.sellerName).trim() || label('unknownSeller');
  const categoryNames = new Map(categories.map(({ id, name }) => [id, name]));
  const expenseCategories = categories.filter((category) => category.type === 'expense');
  const editable = canWrite && expenseCategories.length > 0;
  const categoryOptions = [
    { value: '', label: label('useTransactionCategory') },
    ...expenseCategories.map((category) => ({
      value: category.id,
      label: [categoryNames.get(category.parentId ?? ''), category.name].filter(Boolean).join(' › '),
    })),
  ];

  async function changeItemCategory(itemId: string, currentCategoryId: string | null, value: string) {
    const categoryId = value || null;
    if (savingItemId || categoryId === currentCategoryId || getActiveLedgerId() !== ledgerId) return;
    setSavingItemId(itemId);
    setPendingCategory({ itemId, categoryId: value });
    setSaveError('');
    setSaved(false);
    try {
      const next = await apiPatch('/api/invoices/' + encodeURIComponent(invoice.id), {
        itemCategories: [{ id: itemId, categoryId }],
      }) as InvoiceDetail;
      if (getActiveLedgerId() !== ledgerId) return;
      if (next.id !== invoice.id || next.transactionId !== transactionId) {
        setState({ status: 'changed' });
        return;
      }
      categoriesChanged.current = true;
      setState({ status: 'ready', detail: next });
      setSaved(true);
      notifyDataChanged('transactions');
    } catch (error) {
      if (getActiveLedgerId() !== ledgerId) return;
      if (error instanceof ApiResponseError && error.status === 404) {
        setState({ status: 'changed' });
      } else {
        setSaveError(error instanceof Error ? error.message : label('detailUnavailable'));
      }
    } finally {
      setSavingItemId(null);
      setPendingCategory(null);
    }
  }

  function closeDialog() {
    if (savingItemId) return;
    if (categoriesChanged.current) onItemCategoriesChanged();
    if (bindingChanged) {
      requestAnimationFrame(() => {
        if (row?.isConnected && row.getClientRects().length) row.focus({ preventScroll: true });
      });
    }
    onClose();
  }

  return (
    <Dialog open onOpenChange={(open) => { if (!open) closeDialog(); }}>
      <DialogContent
        className="min-w-0 sm:max-w-xl"
        closeLabel={label('closeDetail')}
        finalFocus={bindingChanged ? false : () => {
          if (trigger.isConnected && trigger.getClientRects().length) return trigger;
          return row?.isConnected && row.getClientRects().length ? row : false;
        }}
      >
        <DialogHeader className="min-w-0 pe-8">
          <DialogTitle>{label('detailTitle')}</DialogTitle>
          <DialogDescription className="wrap-anywhere">{invoice.invoiceNumber} · {seller}</DialogDescription>
        </DialogHeader>
        {state.status === 'loading' && <p role="status">{label('loading')}</p>}
        {bindingChanged && (
          <div className="space-y-3">
            <div role="status">
              <p>{label('bindingChanged')}</p>
              {refreshStatus === 'loading' && <p>{label('refreshingTransactions')}</p>}
            </div>
            {refreshStatus === 'failed' && (
              <>
                <p role="alert">{label('transactionsRefreshFailed')}</p>
                <Button type="button" variant="outline" onClick={() => {
                  setRefreshStatus('loading');
                  setRefreshAttempt((previous) => previous + 1);
                }}>{t('mobileLegacy.retry')}</Button>
              </>
            )}
          </div>
        )}
        {state.status === 'unavailable' && (
          <div className="space-y-3">
            <p role="alert">{label('detailUnavailable')}</p>
            <Button type="button" variant="outline" onClick={() => {
              setState({ status: 'loading' });
              setAttempt((previous) => previous + 1);
            }}>{t('mobileLegacy.retry')}</Button>
          </div>
        )}
        {detail && (
          <>
            <p>{label('issueDate', { date: detail.issueDate })}</p>
            <InvoiceTotals invoice={detail} />
            <h3 className="font-semibold">{label('itemsTitle')}</h3>
            {detail.allocationStatus === 'pending' && (
              <p className="text-sm text-[var(--text-secondary)]">{label('pendingAllocation')}</p>
            )}
            {detail.items.length === 0 ? <p>{label('noItems')}</p> : (
              <ul className="divide-y divide-[var(--border)]">
                {detail.items.map((item) => {
                  const value = pendingCategory?.itemId === item.id
                    ? pendingCategory.categoryId
                    : item.categoryId ?? '';
                  const options = !value || categoryOptions.some((option) => option.value === value)
                    ? categoryOptions
                    : [...categoryOptions, { value, label: categoryNames.get(value) ?? value }];
                  return (
                    <li key={item.id} className="grid items-start gap-x-3 gap-y-2 py-3 sm:grid-cols-[minmax(0,1fr)_minmax(0,13rem)]">
                      <div className="min-w-0 space-y-1">
                        <p className="font-medium wrap-anywhere">{item.name}</p>
                        <div className="flex flex-wrap gap-x-3 gap-y-1 text-xs text-[var(--text-secondary)]">
                          {item.quantity !== null && <span>{label('itemQuantity', { quantity: item.quantity })}</span>}
                          {item.unitPrice !== null && <span>{label('itemUnitPrice', { amount: invoiceMoney.format(Number(item.unitPrice)) })}</span>}
                          <span><InvoiceItemSubtotal subtotal={item.subtotal} /></span>
                          {!editable && (
                            <span className="wrap-anywhere">{(item.categoryId && categoryNames.get(item.categoryId)) || label('useTransactionCategory')}</span>
                          )}
                          {item.netAmount !== null && <span className="font-medium">{label('itemAmount', { amount: invoiceMoney.format(item.netAmount) })}</span>}
                        </div>
                      </div>
                      {editable && (
                        <div className="[&>div]:mb-0">
                          <Select
                            aria-label={label('itemCategoryInput', { name: item.name })}
                            value={value}
                            disabled={savingItemId !== null}
                            onChange={(event) => void changeItemCategory(item.id, item.categoryId, event.target.value)}
                            options={options}
                          />
                        </div>
                      )}
                    </li>
                  );
                })}
              </ul>
            )}
            {savingItemId && <p role="status" className="text-sm text-[var(--text-secondary)]">{t('common.saving')}</p>}
            {!savingItemId && saved && <p role="status" className="text-sm text-[var(--income)]">{label('saved')}</p>}
            {saveError && <p role="alert" className="text-sm text-[var(--danger)]">{saveError}</p>}
          </>
        )}
      </DialogContent>
    </Dialog>
  );
}
