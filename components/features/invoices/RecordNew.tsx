'use client';

import { useEffect, useMemo, useRef, useState, type FormEvent } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { Button } from '@/components/ui/button';
import { Field, SelectField } from '@/components/ui/Field';
import { useToast } from '@/components/ui/Toast';
import { announceTransactionsChanged } from '@/hooks/useTransactionsChanged';
import { apiGet, isUncertain } from '@/lib/clientApi';
import { bookedId } from '@/lib/bookedContent';
import type { InvoiceDetail } from '@/types/api';
import { write } from '../accounts/save';
import { Note } from '../data-transfer/Note';
import { forgetSender, keptSender } from '../transactions/form/keptSender';
import { ReferenceNeeded } from '../transactions/form/ReferenceNeeded';
import { isDisabledCard } from '../transactions/form/types';
import { undoRecord } from '../transactions/form/savedRecord';
import { CategoryOptions } from './CategoryOptions';
import type { Expense } from './model';
import { useWords } from './useWords';

/** 只看最近幾筆同一家店的紀錄。 */
const LOOK_BACK = 20;

/** 帳上沒有這筆支出：照發票記成新的一筆，記好就綁上。內容都先填好，通常只要看過分類和帳戶。 */
export function RecordNew({ detail, reference, referenceFailed, onRetryReference, ledgerId, onCancel, onBound, onUndone }: {
  detail: InvoiceDetail; reference: { accounts: any[]; categories: any[] } | null; referenceFailed: boolean; onRetryReference: () => void;
  ledgerId: string; onCancel: () => void; onBound: (next: InvoiceDetail) => void;
  /** 剛記的那一筆刪掉了，這張發票又沒有綁定。 */
  onUndone: () => void;
}) {
  const { t, say, reason } = useWords();
  const show = useToast();
  const { activeId } = useActiveLedger();
  const shop = detail.sellerName.trim();
  const [values, setValues] = useState({ amount: String(detail.invoiceTotal), date: detail.issueDate, note: shop, categoryId: '', accountId: '' });
  const [filled, setFilled] = useState(false);
  const [saving, setSaving] = useState(false);
  /** 帳戶和分類還沒讀到就按了存。 */
  const [asked, setAsked] = useState(false);
  const [error, setError] = useState<{ field: 'amount' | 'date' | 'form'; text: string } | null>(null);
  /** 已經記好、只差綁上的那一筆。再試一次只綁，不會再記一筆。 */
  const [booked, setBooked] = useState<string | null>(null);
  const touched = useRef(false);
  const heading = useRef<HTMLHeadingElement>(null);
  const source = `invoice:${ledgerId}:${detail.id}`;
  const sender = () => keptSender(source, { reload: () => announceTransactionsChanged(), unsureMessage: () => t('ui.invoices.record.unsure') });
  const set = (next: Partial<typeof values>) => { touched.current = true; setValues((before) => ({ ...before, ...next })); };
  const accounts = useMemo(() => (reference?.accounts ?? []).filter((account) => (account.currency ?? 'TWD') === 'TWD' && !isDisabledCard(account)), [reference]);

  useEffect(() => { heading.current?.focus({ preventScroll: true }); heading.current?.scrollIntoView({ block: 'nearest' }); }, []);
  // 上次在這家店怎麼記，就先照那樣填。已經動手改了就不要蓋掉。
  useEffect(() => {
    if (shop.length < 2) return;
    let active = true;
    apiGet(`/api/transactions?page=1&limit=${LOOK_BACK}&type=expense&keyword=${encodeURIComponent(shop)}`).then((list) => {
      const last = (list.items as Expense[] | undefined)?.find((expense) => expense.note?.includes(shop));
      if (!active || touched.current || !last) return;
      setValues((before) => ({ ...before, categoryId: last.categoryId ?? '', accountId: last.accountId ?? '' }));
      setFilled(true);
    }, () => {});
    return () => { active = false; };
  }, [shop]);
  // 帶進來的帳戶已經停用或是外幣時，不能默默選著。
  const accountId = accounts.some((account) => account.id === values.accountId) ? values.accountId : '';

  async function bindTo(id: string): Promise<InvoiceDetail> {
    const url = `/api/invoices/${encodeURIComponent(detail.id)}`;
    // 同一天、同金額只有這一張時，伺服器在記好的當下就會自己綁上。
    const now: InvoiceDetail = await apiGet(url);
    return now.transactionId === id ? now : write<InvoiceDetail>('PATCH', url, { transactionId: id }, ledgerId, (reply) => reply?.id === detail.id);
  }

  async function save(event?: FormEvent) {
    event?.preventDefault();
    if (saving) return;
    const amount = Number(values.amount.replace(/,/g, ''));
    if (!booked) {
      if (!Number.isInteger(amount) || amount <= 0) { setError({ field: 'amount', text: t('ui.invoices.record.amountWrong') }); return; }
      if (!values.date) { setError({ field: 'date', text: t('ui.invoices.record.dateWrong') }); return; }
      // 記在打開時的那一本帳本，中途換了帳本就不送。
      if (activeId !== ledgerId) { setError({ field: 'form', text: t('ui.invoices.record.otherLedger') }); return; }
      // 沒有讀到帳戶時，畫面上的「不選帳戶」不是使用者選的。
      if (!reference) { setAsked(true); if (referenceFailed) onRetryReference(); return; }
    }
    setError(null);
    setSaving(true);
    let id = booked;
    try {
      if (!id) {
        id = bookedId(await sender().create({
          url: '/api/transactions',
          body: { date: values.date, type: 'expense', amount, categoryId: values.categoryId || null, accountId: accountId || null, note: values.note.trim(), excludeFromStats: false, tagIds: [], currency: 'TWD' },
        })) || null;
        if (!id) throw new TypeError();
        setBooked(id);
      }
    } catch (failure) {
      setError({ field: 'form', text: isUncertain(failure) ? t('ui.invoices.record.unsure') : reason(failure) });
      setSaving(false);
      return;
    }
    try {
      const next = await bindTo(id);
      announceTransactionsChanged();
      const record = { id, ledgerId, type: 'expense' as const, title: values.note, amount: String(amount), currency: 'TWD', date: values.date, counted: false };
      show(t('ui.invoices.record.done', { name: values.note.trim() || t('ui.invoices.noNote'), amount: say(amount) }), 'success', { action: { label: t('ui.app.undo'), onClick: () => void undoRecord(record).then((outcome) => {
        if (outcome !== 'failed') { forgetSender(source); onUndone(); }
        announceTransactionsChanged();
        show(t(outcome === 'failed' ? 'ui.add.undoFailed' : outcome === 'gone' ? 'ui.add.undoGone' : 'ui.invoices.record.undone'), outcome === 'failed' ? 'error' : 'success');
      }) } });
      onBound(next);
    } catch (failure) {
      announceTransactionsChanged();
      setError({ field: 'form', text: t('ui.invoices.record.notBound', { reason: isUncertain(failure) ? t('ui.tx.noConnection') : reason(failure) }) });
      setSaving(false);
    }
  }

  const locked = saving || !!booked;
  /** 還沒讀到時不能寫「先不選」，看起來會像已經決定了。 */
  const unread = reference ? '' : t(referenceFailed ? 'ui.invest.form.unread' : 'common.loading');
  return (
    <form onSubmit={save} noValidate className="grid grid-cols-1 gap-5">
      <div>
        <h4 ref={heading} tabIndex={-1} className="type-section outline-none">{t('ui.invoices.record.title')}</h4>
        <p className="type-body mt-1 text-text2">{t(filled ? 'ui.invoices.record.filled' : 'ui.invoices.record.hint')}</p>
      </div>
      <fieldset disabled={locked} className="grid min-w-0 grid-cols-1 gap-5">
        <Field label={t('ui.invoices.record.amount')} inputMode="numeric" autoComplete="off" value={values.amount} error={error?.field === 'amount' ? error.text : undefined} hint={t('ui.invoices.record.amountHint')} onChange={(event) => set({ amount: event.target.value })} />
        <Field label={t('ui.invoices.record.date')} type="date" value={values.date} error={error?.field === 'date' ? error.text : undefined} onChange={(event) => set({ date: event.target.value })} />
        <Field label={t('ui.invoices.record.note')} optional autoComplete="off" maxLength={200} value={values.note} onChange={(event) => set({ note: event.target.value })} />
        <SelectField label={t('ui.invoices.record.category')} value={values.categoryId} disabled={!reference} onChange={(event) => set({ categoryId: event.target.value })}>
          <CategoryOptions categories={reference?.categories ?? []} empty={unread || t('ui.invoices.record.noCategory')} value={values.categoryId} />
        </SelectField>
        <SelectField label={t('ui.invoices.record.account')} value={accountId} disabled={!reference} onChange={(event) => set({ accountId: event.target.value })} options={[{ value: '', label: unread || t('ui.invoices.record.noAccount') }, ...accounts.map((account) => ({ value: account.id, label: account.name }))]} />
      </fieldset>
      {!reference && !booked && <ReferenceNeeded failed={referenceFailed} asked={asked} onRetry={onRetryReference} />}
      {error?.field === 'form' && <Note tone={booked ? 'warn' : 'bad'} role="alert">{error.text}</Note>}
      <div className="flex flex-wrap gap-2 *:grow">
        <Button type="button" variant="outline" disabled={saving} onClick={onCancel}>{t(booked ? 'common.close' : 'common.cancel')}</Button>
        <Button type="submit" loading={saving}>{t(booked ? 'ui.invoices.record.bindAgain' : 'ui.invoices.record.save')}</Button>
      </div>
    </form>
  );
}
