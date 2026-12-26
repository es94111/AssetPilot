'use client';

import { useMemo, useState, type FormEvent } from 'react';
import { Button } from '@/components/ui/button';
import Disclosure from '@/components/ui/Disclosure';
import { Field, SelectField } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { useToast } from '@/components/ui/Toast';
import { notifyDataChanged } from '@/lib/clientApi';
import type { InvoiceAllocationMethod, InvoiceDetail } from '@/types/api';
import { Note } from '../data-transfer/Note';
import { CategoryOptions } from './CategoryOptions';
import { useWords } from './useWords';

type Line = { id: string; categoryId: string; amount: string };
const linesOf = (detail: InvoiceDetail): Line[] => detail.items.map((item) => ({ id: item.id, categoryId: item.categoryId ?? '', amount: (item.manualAmount ?? item.netAmount)?.toString() ?? '' }));
/** 整數新台幣，空白是還沒填。 */
const whole = (text: string) => (/^\d+$/.test(text.trim()) ? Number(text) : null);

/** 付款與品項分類：禮券折抵多少、每個品項算哪一類、實付怎麼分到品項上。平常用不到，先收起來。 */
export function Allocation({ detail, categories, locked, onSave }: {
  detail: InvoiceDetail; categories: any[] | null; locked: boolean;
  onSave: (body: unknown, name: string, done: (next: InvoiceDetail) => boolean) => Promise<InvoiceDetail | null>;
}) {
  const { t } = useWords();
  const show = useToast();
  const [method, setMethod] = useState<InvoiceAllocationMethod>(detail.allocationMethod);
  const [voucher, setVoucher] = useState(detail.voucherAmount?.toString() ?? '');
  const [covered, setCovered] = useState(detail.fullyVoucherCovered);
  const [lines, setLines] = useState(() => linesOf(detail));
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');

  const paid = detail.transactionId !== null ? detail.paidAmount : null;
  const byHand = method === 'manual' && paid !== null && detail.items.length > 0;
  const sum = lines.reduce((total, line) => total + (whole(line.amount) ?? 0), 0);
  const change = (id: string, next: Partial<Line>) => setLines((before) => before.map((line) => (line.id === id ? { ...line, ...next } : line)));
  const dirty = useMemo(() => JSON.stringify([method, voucher, covered, lines]) !== JSON.stringify([detail.allocationMethod, detail.voucherAmount?.toString() ?? '', detail.fullyVoucherCovered, linesOf(detail)]), [covered, detail, lines, method, voucher]);

  async function save(event: FormEvent) {
    event.preventDefault();
    if (saving || locked) return;
    if (voucher.trim() && whole(voucher) === null) { setError(t('ui.invoices.pay.wholeVoucher')); return; }
    if (byHand && (lines.some((line) => whole(line.amount) === null) || sum !== paid)) { setError(t('ui.invoices.pay.mustAddUp')); return; }
    setError('');
    setSaving(true);
    const amount = covered ? detail.invoiceTotal : whole(voucher);
    const next = await onSave({
      allocationMethod: method, voucherAmount: amount, fullyVoucherCovered: covered,
      items: lines.map((line, index) => ({ id: line.id, categoryId: line.categoryId || null, manualAmount: byHand ? whole(line.amount) : detail.items[index].manualAmount })),
    }, 'allocation', (now) => now.allocationMethod === method && now.voucherAmount === amount && now.fullyVoucherCovered === covered && now.items.every((item, index) => (item.categoryId ?? '') === lines[index]?.categoryId));
    setSaving(false);
    if (!next) return;
    setLines(linesOf(next));
    show(t('ui.invoices.pay.saved'), 'success');
    notifyDataChanged('transactions');
  }

  /** 支出的金額改過之後要重新確認，內容沒有改也能存。 */
  const pending = detail.allocationStatus === 'pending';
  const summary = pending ? t('ui.invoices.pay.pending') : undefined;
  return (
    <Disclosure title={t('ui.invoices.pay.title')} hint={summary} className="inv-pay">
      <form onSubmit={save} noValidate>
        <fieldset disabled={saving || locked} className="grid min-w-0 grid-cols-1 gap-5">
          {pending && <Note tone="warn">{t('features.invoices.pendingAllocation')}{detail.unallocatedAmount > 0 && <> {t('ui.invoices.pay.unallocated')} <Money value={detail.unallocatedAmount} /></>}</Note>}
          <Field label={t('features.invoices.voucherAmount')} optional inputMode="numeric" autoComplete="off" value={covered ? String(detail.invoiceTotal) : voucher} disabled={covered} hint={t('ui.invoices.pay.voucherHint')} onChange={(event) => setVoucher(event.target.value)} />
          {!detail.transactionId && detail.invoiceTotal > 0 && (
            <label className="inv-check">
              <input type="checkbox" data-ui="" checked={covered} onChange={(event) => setCovered(event.target.checked)} />
              <span><b>{t('ui.invoices.pay.covered')}</b><span className="type-sub block text-text2">{t('ui.invoices.pay.coveredHint')}</span></span>
            </label>
          )}
          {detail.items.length > 0 && (
            <>
              <SelectField label={t('features.invoices.allocationMethod')} value={method} hint={t(`ui.invoices.settings.${method}Hint`)} onChange={(event) => setMethod(event.target.value as InvoiceAllocationMethod)} options={[{ value: 'proportional', label: t('ui.invoices.pay.proportional') }, { value: 'manual', label: t('ui.invoices.pay.manual') }]} />
              {method === 'manual' && !byHand && <p className="type-sub text-text2">{t('ui.invoices.pay.bindFirst')}</p>}
              <ul className="grid grid-cols-1 gap-4">
                {detail.items.map((item, index) => (
                  <li key={item.id} className="inv-item">
                    <p className="type-body font-semibold [overflow-wrap:anywhere]">{item.name}<span className="type-sub ms-2 font-normal text-text2">{item.subtotal !== null && <Money value={item.subtotal} />}</span></p>
                    <SelectField label={<span className="sr-only">{t('ui.tx.invoice.itemCategory', { name: item.name })}</span>} value={lines[index]?.categoryId ?? ''} disabled={!categories} onChange={(event) => change(item.id, { categoryId: event.target.value })}>
                      <CategoryOptions parents categories={categories ?? []} empty={t('ui.tx.invoice.sameCategory')} value={lines[index]?.categoryId ?? ''} />
                    </SelectField>
                    {byHand && <Field label={<span className="sr-only">{t('features.invoices.itemAmountInput', { name: item.name })}</span>} inputMode="numeric" autoComplete="off" value={lines[index]?.amount ?? ''} onChange={(event) => change(item.id, { amount: event.target.value })} />}
                  </li>
                ))}
              </ul>
              {byHand && <p role="status" className={`type-body tabular-nums ${sum === paid ? 'text-text2' : 'font-medium text-warn'}`}>{t('ui.invoices.pay.sum')} <Money value={sum} /> ／ <Money value={paid} /></p>}
            </>
          )}
          {error && <p role="alert" className="type-body font-medium text-danger">{error}</p>}
          <Button type="submit" variant="outline" className="justify-self-start" loading={saving} disabled={!dirty && !pending}>{t('ui.invoices.pay.save')}</Button>
        </fieldset>
      </form>
    </Disclosure>
  );
}
