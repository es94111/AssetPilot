'use client';

import { useEffect, useMemo, useRef, useState, type FormEvent } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { Button } from '@/components/ui/button';
import { Field, SelectField } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { Sheet } from '@/components/ui/Sheet';
import { useToast } from '@/components/ui/Toast';
import { announceTransactionsChanged } from '@/hooks/useTransactionsChanged';
import { bookedId } from '@/lib/bookedContent';
import { apiGet, isUncertain } from '@/lib/clientApi';
import { formatMoney } from '@/lib/money';
import { NotSent } from '../accounts/save';
import { useWords } from '../accounts/words';
import { Note } from '../data-transfer/Note';
import { CategoryOptions } from '../invoices/CategoryOptions';
import { forgetSender, keptSender } from '../transactions/form/keptSender';
import { ReferenceNeeded } from '../transactions/form/ReferenceNeeded';
import { undoRecord } from '../transactions/form/savedRecord';
import { isDisabledCard } from '../transactions/form/types';
import type { Category } from '../transactions/list/model';
import { currencyChoices, exact, wholeTwd } from './currency';
import type { Booked, DiffItem } from './gap';
import type { AccountOption } from './types';
import { useRate } from './useRate';

/** 帳上那一筆現在是多少錢。讀不到時就用伺服器說的台幣。 */
async function readBooked(id: string, twd: unknown): Promise<Booked> {
  const row = await apiGet(`/api/transactions/${encodeURIComponent(id)}`).catch(() => null);
  const currency = String(row?.currency || 'TWD').toUpperCase();
  return { currency, amount: Number(currency === 'TWD' ? row?.amount ?? twd : row.originalAmount) || 0 };
}

/** 銀行有、帳上沒有的一筆，照明細補記。金額和方向是銀行的，不能在這裡改。 */
export function AddMissing({ item, currency: firstCurrency, onCurrency, ledgerId, accountId: firstAccount, accounts, accountsFailed, onRetryAccounts, categories, onClose, onAdded, onUndone }: {
  item: DiffItem;
  /** 明細的金額是哪一種錢，看不出來時是空字串。 */
  currency: string; onCurrency: (currency: string) => void; ledgerId: string; accountId: string; accounts: AccountOption[] | null; accountsFailed: boolean; onRetryAccounts: () => void; categories: Category[];
  onClose: () => void; onAdded: (item: DiffItem, booked: Booked) => void; onUndone: (item: DiffItem) => void;
}) {
  const { t, say, hidden } = useWords();
  const show = useToast();
  const { activeId } = useActiveLedger();
  const type = item.direction === 'credit' ? 'income' as const : 'expense' as const;
  const shop = item.statementDescription.trim();
  const [currency, setCurrency] = useState(firstCurrency);
  // 打開面板時帳戶可能還沒讀到，讀到以後才知道幣別。
  useEffect(() => { setCurrency((now) => now || firstCurrency); }, [firstCurrency]);
  const foreign = !!currency && currency !== 'TWD';
  const [rate, setRate] = useRate(currency);
  /** 帳上會記成多少。台幣只記整數，外幣照明細。 */
  const amount = currency === 'TWD' ? wholeTwd(item.statementAmount) : item.statementAmount;
  const tooSmall = currency === 'TWD' && amount === 0;
  const usable = useMemo(() => (accounts ?? []).filter((account) => (account.currency ?? 'TWD') === (currency || 'TWD') && !isDisabledCard(account as never)), [accounts, currency]);
  const [values, setValues] = useState({ date: item.date, note: shop.slice(0, 200), categoryId: '', accountId: firstAccount });
  // 停用或幣別不同的帳戶不能默默選著。
  const accountId = usable.some(({ id }) => id === values.accountId) ? values.accountId : '';
  /** 帳戶還沒讀到就按了存。 */
  const [asked, setAsked] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [wrong, setWrong] = useState<'currency' | 'rate' | ''>('');
  const touched = useRef(false);
  const source = `reconcile:${ledgerId}:${item.id}`;
  const sender = () => keptSender(source, { reload: () => announceTransactionsChanged(), unsureMessage: () => t('ui.reconcile.add.unsure'), ref: /^[a-f0-9]{32}$/.test(item.id) ? item.id : undefined, keepExisting: true });
  const set = (next: Partial<typeof values>) => { touched.current = true; setValues((before) => ({ ...before, ...next })); };

  // 同樣的說明以前記過，分類就先照那樣填。
  useEffect(() => {
    if (shop.length < 2) return;
    let active = true;
    apiGet(`/api/transactions?page=1&limit=20&type=${type}&keyword=${encodeURIComponent(shop)}`).then((list) => {
      const last = (list.items as { note?: string; categoryId?: string }[] | undefined)?.find((one) => one.note?.includes(shop) && one.categoryId);
      if (active && !touched.current && last?.categoryId) setValues((before) => ({ ...before, categoryId: last.categoryId! }));
    }, () => {});
    return () => { active = false; };
  }, [shop, type]);

  async function save(event: FormEvent) {
    event.preventDefault();
    if (saving) return;
    if (!values.date) { setError(t('ui.reconcile.add.needDate')); return; }
    if (activeId !== ledgerId) { setError(t('ui.reconcile.add.otherLedger')); return; }
    if (!accounts) { setAsked(true); if (accountsFailed) onRetryAccounts(); return; }
    if (!currency) { setWrong('currency'); return; }
    if (foreign && !(Number(rate) > 0)) { setWrong('rate'); return; }
    if (tooSmall) return;
    setError('');
    setSaving(true);
    try {
      if (navigator.onLine === false && !sender().unsure) throw new NotSent();
      const money = { currency, amount };
      const reply = await sender().create({ url: '/api/transactions', body: { date: values.date, type, amount, categoryId: values.categoryId || null, accountId: accountId || null, note: values.note.trim(), excludeFromStats: false, tagIds: [], currency, ...(foreign && { fxRate: Number(rate), fxFee: 0 }) } });
      const id = bookedId(reply);
      forgetSender(source);
      onAdded(item, reply.existed ? await readBooked(id, reply.twdAmount) : money);
      announceTransactionsChanged();
      if (reply.existed) { show(t('ui.reconcile.add.exists')); onClose(); return; }
      const record = { id, ledgerId, type, title: values.note, amount: String(amount), currency, date: values.date, counted: false };
      show(t('ui.reconcile.add.done', { name: values.note.trim() || t('ui.reconcile.item.noText'), amount: say(amount, currency) }), 'success', { action: { label: t('ui.app.undo'), onClick: () => void undoRecord(record).then((outcome) => {
        if (outcome !== 'failed') onUndone(item);
        announceTransactionsChanged();
        show(t(outcome === 'failed' ? 'ui.add.undoFailed' : outcome === 'gone' ? 'ui.add.undoGone' : 'ui.reconcile.add.undone'), outcome === 'failed' ? 'error' : 'success');
      }) } });
      onClose();
    } catch (failure) {
      setError(failure instanceof NotSent ? t('ui.reconcile.import.offline') : isUncertain(failure) ? t('ui.reconcile.add.unsure') : (failure as Error).message);
      setSaving(false);
    }
  }

  /** 還沒讀到時不能寫「先不選」，看起來會像已經決定了。 */
  const unread = accounts ? '' : t(accountsFailed ? 'ui.invest.form.unread' : 'common.loading');
  return (
    <Sheet
      open onOpenChange={(open) => { if (!open && !saving) onClose(); }} title={t(`ui.reconcile.add.${type}`)} description={t('ui.reconcile.add.hint')}
      footer={<><Button type="button" variant="outline" disabled={saving} onClick={onClose}>{t('common.cancel')}</Button><Button type="submit" form="reconcile-add" loading={saving} disabled={tooSmall}>{t('ui.reconcile.add.save')}</Button></>}
    >
      <form id="reconcile-add" onSubmit={save} noValidate>
        <fieldset disabled={saving} className="grid min-w-0 grid-cols-1 gap-5">
          <p className="type-amount-large"><Money value={item.statementAmount} kind={type} {...(foreign ? { currency } : { format: 'price' })} /></p>
          {tooSmall ? <Note tone="bad" role="alert">{t('ui.reconcile.add.tooSmall')}</Note>
            : currency === 'TWD' && amount !== item.statementAmount && <Note tone="warn">{t('ui.reconcile.add.rounded', { amount: say(amount), off: hidden ? say(0) : exact(Math.abs(amount - item.statementAmount)) })}</Note>}
          <SelectField
            label={t('ui.reconcile.add.currency')} value={currency} hint={!accounts || firstCurrency ? undefined : t('ui.reconcile.add.currencyUnknown')} error={wrong === 'currency' ? t('ui.reconcile.add.needCurrency') : undefined}
            onChange={(event) => { setCurrency(event.target.value); onCurrency(event.target.value); setWrong(''); }}
          >
            <option value="" disabled>{t('ui.reconcile.add.pickCurrency')}</option>
            {currencyChoices(currency, accounts).map((code) => <option key={code} value={code}>{code}</option>)}
          </SelectField>
          {foreign && (
            <Field
              label={t('features.transactions.fxRateLabel', { currency })} inputMode="decimal" autoComplete="off" value={rate} error={wrong === 'rate' ? t('ui.reconcile.add.needRate') : undefined}
              hint={Number(rate) > 0 ? t('ui.add.aboutTwd', { amount: hidden ? say(0) : formatMoney(amount * Number(rate)) }) : undefined}
              onChange={(event) => { setRate(event.target.value.replace(/[^\d.]/g, '')); setWrong(''); }}
            />
          )}
          {foreign && <Note>{t('ui.reconcile.add.foreign')}</Note>}
          <Field label={t('ui.reconcile.add.date')} type="date" value={values.date} onChange={(event) => set({ date: event.target.value })} />
          <Field label={t('ui.reconcile.add.note')} optional autoComplete="off" maxLength={200} value={values.note} onChange={(event) => set({ note: event.target.value })} />
          <SelectField label={t('ui.reconcile.add.category')} value={values.categoryId} disabled={!accounts} onChange={(event) => set({ categoryId: event.target.value })}>
            <CategoryOptions categories={categories} type={type} empty={unread || t('ui.reconcile.add.noCategory')} value={values.categoryId} />
          </SelectField>
          <SelectField label={t('ui.reconcile.add.account')} value={accountId} disabled={!accounts} hint={accountId || !accounts ? undefined : t('ui.reconcile.add.accountHint')} onChange={(event) => set({ accountId: event.target.value })} options={[{ value: '', label: unread || t('ui.reconcile.add.noAccount') }, ...usable.map(({ id, name }) => ({ value: id, label: name }))]} />
          {!accounts && <ReferenceNeeded failed={accountsFailed} asked={asked} onRetry={onRetryAccounts} />}
          {error && <Note tone="bad" role="alert">{error}</Note>}
        </fieldset>
      </form>
    </Sheet>
  );
}
