'use client';

import { useMemo, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field, SelectField, TextareaField } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { Switch } from '@/components/ui/Switch';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError, notifyDataChanged } from '@/lib/clientApi';
import { FormSheet } from './FormSheet';
import { AccountField, ContextError, PreviewLine } from './FormParts';
import { isDate, type Dividend, type Holding } from './model';
import { DIVIDEND_KEYS, sameRecord } from './tradeDraft';
import { amountOf, parseNumber, sum } from './tradeMath';
import { useFormContext, useReadyToSave, usualAccount } from './useFormContext';
import { useRecordSave } from './useRecordSave';

interface Draft { date: string; cash: string; shares: string; accountId: string; reinvest: boolean; reinvestShares: string; reinvestPrice: string; note: string }
const text = (value: number | null | undefined) => (Number(value) > 0 ? String(value) : '');
const draftOf = (dividend: Dividend): Draft => ({
  date: dividend.date, cash: text(dividend.cash_dividend), shares: text(dividend.stock_dividend_shares), accountId: dividend.account_id ?? '',
  reinvest: Number(dividend.reinvest) === 1, reinvestShares: text(dividend.reinvest_shares), reinvestPrice: text(dividend.reinvest_price), note: dividend.note ?? '',
});
/** 持有的排前面。 */
export const byHolding = (stocks: readonly Holding[]) => [...stocks].sort((a, b) => Number(b.totalShares > 0) - Number(a.totalShares > 0) || a.name.localeCompare(b.name, 'zh-Hant'));
const amount = (value: string) => (value.trim() ? parseNumber(value) : 0);

function bodyOf(draft: Draft, stockId: string) {
  const cash = amount(draft.cash) ?? 0, reinvest = draft.reinvest && cash > 0;
  return {
    stockId, date: draft.date, cashDividend: cash, stockDividendShares: amount(draft.shares) ?? 0, accountId: cash > 0 ? draft.accountId : null,
    reinvest, reinvestShares: reinvest ? amount(draft.reinvestShares) ?? 0 : 0, reinvestPrice: reinvest ? amount(draft.reinvestPrice) ?? 0 : 0, note: draft.note.trim(),
  };
}
const isSame = (item: Dividend, body: ReturnType<typeof bodyOf>, known: ReadonlySet<string>) =>
  !known.has(item.id) && item.date === body.date && Number(item.cash_dividend ?? 0) === body.cashDividend && Number(item.stock_dividend_shares ?? 0) === body.stockDividendShares
  && (item.account_id || null) === (body.accountId || null) && (Number(item.reinvest) === 1) === body.reinvest && (item.note ?? '').trim() === body.note;

/** 記股利、修改股利：現金、配股、股利再投資。從個股打開時給 stock；從股利頁打開時給 stocks，讓使用者選是哪一檔。 */
export function DividendForm({ stock: given, stocks = [], stockId: first, dividend, onClose, onDelete }: {
  stock?: Holding; stocks?: readonly Holding[]; /** 先選好的那一檔。只有一檔股票時會自己選。 */ stockId?: string;
  dividend?: Dividend; onClose: () => void; onDelete?: () => void;
}) {
  const { t } = useT();
  const show = useToast();
  const [picked, setPicked] = useState(first ?? (stocks.length === 1 ? stocks[0].id : ''));
  const stock = given ?? stocks.find((item) => item.id === picked);
  const context = useFormContext(stock?.id);
  const { api, accounts, records, today } = context;
  const { save, create, change } = useRecordSave();
  const readyToSave = useReadyToSave(context, save);
  const [patch, setPatch] = useState<Partial<Draft>>({});
  const [tried, setTried] = useState(false);
  const currency = stock && stock.currency !== 'TWD' ? stock.currency : undefined;
  const name = stock ? stock.name || stock.symbol : '';
  const url = `/api/stock-dividends?stockId=${encodeURIComponent(stock?.id ?? '')}`;

  const start = useMemo((): Draft => {
    if (dividend) return draftOf(dividend);
    const latest = [...(records?.dividends ?? [])].sort((a, b) => b.date.localeCompare(a.date)).map((item) => item.account_id);
    const traded = [...(records?.trades ?? [])].sort((a, b) => b.date.localeCompare(a.date)).map((item) => item.account_id);
    return { date: today, cash: '', shares: '', accountId: accounts && records ? usualAccount(accounts, [...latest, ...traded]) : '', reinvest: false, reinvestShares: '', reinvestPrice: '', note: '' };
  }, [dividend, records, accounts, today]);
  const draft = { ...start, ...patch };
  const set = (next: Partial<Draft>) => setPatch((old) => ({ ...old, ...next }));
  /** 換一檔股票。幣別不同時金額要重填，不能把台幣的數字當成美元。 */
  function pick(id: string) {
    const other = stock !== undefined && stocks.find((item) => item.id === id)?.currency !== stock.currency;
    setPicked(id);
    setPatch(({ accountId: _, cash, reinvestPrice, ...rest }) => ({ ...rest, ...(!other && cash !== undefined && { cash }), ...(!other && reinvestPrice !== undefined && { reinvestPrice }) }));
  }

  const cash = amount(draft.cash), shares = amount(draft.shares);
  const bought = parseNumber(draft.reinvestShares), price = parseNumber(draft.reinvestPrice);
  const spent = bought !== null && price !== null ? amountOf(bought, price) : null;
  const reinvests = draft.reinvest && Boolean(cash);
  const whole = stock?.market !== 'US';
  const errors = {
    stock: !stock && 'stock',
    date: !isDate(draft.date) && 'date',
    cash: cash === null ? 'number' : !cash && !shares ? 'dividend' : false,
    shares: shares === null ? 'number' : whole && !Number.isInteger(shares) ? 'whole' : false,
    // 帳戶還沒讀到時沒得選，不能怪使用者沒選，由下面的 readyToSave 說明。
    account: Boolean(cash) && !draft.accountId && accounts !== null && 'account',
    reinvestShares: reinvests && (!bought ? 'shares' : whole && !Number.isInteger(bought) ? 'whole' : spent !== null && cash !== null && spent > cash ? 'spent' : false),
    reinvestPrice: reinvests && !price && 'price',
  };
  const say = (key: keyof typeof errors) => (errors[key] && (tried || errors[key] === 'spent') ? t(`ui.invest.form.error.${errors[key]}`) : undefined);

  async function undo(id: string) {
    try {
      await api.remove(`/api/stock-dividends/${id}`);
      show(t('ui.invest.undone', { name }), 'success');
    } catch {
      show(t('ui.invest.undoFailed'), 'error');
    }
    notifyDataChanged('stocks');
  }

  function submit() {
    setTried(true);
    if (!stock || Object.values(errors).some(Boolean)) return;
    if (!readyToSave() || !records) return;
    const body = bodyOf(draft, stock.id);
    if (dividend) {
      void change(async () => {
        const now = (await api.list<Dividend>(url)).find((item) => item.id === dividend.id);
        if (!now || !sameRecord(now, dividend, DIVIDEND_KEYS)) {
          notifyDataChanged('stocks');
          throw new ApiResponseError(409, t(now ? 'ui.invest.form.changedElsewhere' : 'ui.invest.form.gone'));
        }
        return api.put(`/api/stock-dividends/${dividend.id}`, body);
      }, () => { show(t('ui.invest.form.edited', { name }), 'success'); onClose(); });
      return;
    }
    const known = new Set(records.dividends.map((item) => item.id));
    const summary = t('ui.invest.form.savedDividend', { name });
    void create({
      send: (clientRef) => api.post('/api/stock-dividends', { ...body, clientRef }),
      find: async () => (await api.list<Dividend>(url)).find((item) => isSame(item, body, known))?.id ?? null,
      update: (id) => api.put(`/api/stock-dividends/${id}`, body),
    }, (id, earlier) => {
      show(earlier ? t('ui.invest.form.savedEarlier', { item: summary }) : summary, 'success', { action: { label: t('ui.invest.undo'), onClick: () => void undo(id) } });
      onClose();
    });
  }

  return (
    <FormSheet
      title={t(dividend ? 'ui.invest.form.editDividend' : 'ui.invest.dividend')} description={given && (name === given.symbol ? name : `${name} ${given.symbol}`)}
      save={save} dirty={Object.keys(patch).length > 0} saveLabel={dividend ? t('ui.add.saveEdit') : undefined}
      extra={dividend && onDelete && <Button type="button" variant="ghost" className="text-danger hover:text-danger" disabled={save.state !== 'idle'} onClick={onDelete}>{t('common.delete')}</Button>}
      onSubmit={submit} onClose={onClose}
    >
      <ContextError context={context} />
      {!given && (
        <SelectField
          label={t('features.stocks.common.stockLabel')} value={picked} disabled={save.tied} hint={save.tied ? t('ui.invest.form.tied') : undefined} error={say('stock')}
          onChange={(event) => pick(event.target.value)}
        >
          <option value="" disabled>{t('ui.invest.form.pickStock')}</option>
          {byHolding(stocks).map((item) => <option key={item.id} value={item.id}>{item.name && item.name !== item.symbol ? `${item.name} ${item.symbol}` : item.symbol}</option>)}
        </SelectField>
      )}
      <Field label={t('ui.invest.form.paidOn')} type="date" value={draft.date} error={say('date')} hint={draft.date > today ? t('ui.invest.form.future') : undefined} onChange={(event) => set({ date: event.target.value })} />
      <Field
        label={currency ? t('ui.invest.form.cashIn', { currency }) : t('features.stocks.common.cashDividend')} inputMode="decimal" autoComplete="off" value={draft.cash}
        hint={t('ui.invest.form.cashHint')} error={say('cash')} onChange={(event) => set({ cash: event.target.value })}
      />
      <Field label={t('ui.invest.form.stockDividend')} optional inputMode="decimal" autoComplete="off" suffix={t('ui.invest.form.unit')} value={draft.shares} error={say('shares')} onChange={(event) => set({ shares: event.target.value })} />
      <AccountField context={context} value={draft.accountId} onChange={(accountId) => set({ accountId })} label={t('features.stocks.dividends.depositAccount')} none={t('ui.invest.form.pickAccount')} error={say('account')} />
      <Switch label={t('ui.invest.form.reinvest')} hint={t('ui.invest.form.reinvestHint')} checked={draft.reinvest} disabled={!cash} onChange={(reinvest) => set({ reinvest })} />
      {reinvests && (
        <>
          <div className="grid items-start gap-4 grid-cols-[repeat(auto-fit,minmax(min(9rem,100%),1fr))]">
            <Field label={t('ui.invest.form.reinvestShares')} inputMode="decimal" autoComplete="off" suffix={t('ui.invest.form.unit')} value={draft.reinvestShares} error={say('reinvestShares')} onChange={(event) => set({ reinvestShares: event.target.value })} />
            <Field label={currency ? t('ui.invest.form.priceIn', { currency }) : t('ui.invest.form.price')} inputMode="decimal" autoComplete="off" value={draft.reinvestPrice} error={say('reinvestPrice')} onChange={(event) => set({ reinvestPrice: event.target.value })} />
          </div>
          <dl className="grid gap-1.5 rounded-control bg-surface2 px-4 py-3 forced-colors:border">
            <PreviewLine label={t('ui.invest.form.reinvestSpent')}><Money value={spent} currency={currency} /></PreviewLine>
            <PreviewLine label={t('ui.invest.form.reinvestLeft')}><Money value={spent !== null && cash !== null && spent <= cash ? sum(cash, -spent) : null} currency={currency} /></PreviewLine>
          </dl>
        </>
      )}
      <TextareaField label={t('ui.invest.form.note')} optional rows={2} value={draft.note} onChange={(event) => set({ note: event.target.value })} />
    </FormSheet>
  );
}
