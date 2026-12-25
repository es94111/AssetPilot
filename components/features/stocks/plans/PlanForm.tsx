'use client';

import Decimal from 'decimal.js';
import { useMemo, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field, SelectField, TextareaField } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError, notifyDataChanged } from '@/lib/clientApi';
import { byHolding } from '../shared/DividendForm';
import { formatShares } from '../shared/Figures';
import { AccountField, ContextError, PreviewLine } from '../shared/FormParts';
import { FormSheet } from '../shared/FormSheet';
import { isDate, isPriced, type Holding } from '../shared/model';
import { foreign } from '../shared/records';
import { sameRecord } from '../shared/tradeDraft';
import { parseNumber } from '../shared/tradeMath';
import { useFormContext, useReadyToSave, usualAccount } from '../shared/useFormContext';
import { useRecordSave } from '../shared/useRecordSave';
import { FREQUENCIES, isSamePlan, missedPeriods, nextPlanDate, PLAN_KEYS, planBody, readPlan, type Frequency, type Plan, type PlanDraft } from './plan';
import { useDayText, useSchedule } from './planText';

const URL = '/api/stock-recurring';

/** 新增或修改定期定額。寫出下次是哪天、大約買幾股；開始日在以前時先說會補買幾次。 */
export function PlanForm({ stocks, plan, onClose, onDelete }: { stocks: readonly Holding[]; plan?: Plan; onClose: () => void; onDelete?: () => void }) {
  const { t } = useT();
  const show = useToast();
  const [patch, setPatch] = useState<Partial<PlanDraft>>({});
  const stockId = patch.stockId ?? plan?.stockId ?? (stocks.length === 1 ? stocks[0].id : '');
  const context = useFormContext(stockId || undefined);
  const { api, accounts, records, today } = context;
  const { save, create, change } = useRecordSave();
  const readyToSave = useReadyToSave(context, save);
  const [tried, setTried] = useState(false);
  const dayText = useDayText(today), schedule = useSchedule();

  const start = useMemo((): PlanDraft => {
    if (plan) return { stockId: plan.stockId, amount: plan.amount > 0 ? String(plan.amount) : '', frequency: plan.frequency, startDate: plan.startDate, accountId: plan.accountId, note: plan.note };
    const used = [...(records?.trades ?? [])].sort((a, b) => b.date.localeCompare(a.date)).map((trade) => trade.account_id);
    return { stockId, amount: '', frequency: 'monthly', startDate: today, accountId: accounts && records ? usualAccount(accounts, used) : '', note: '' };
  }, [plan, stockId, records, accounts, today]);
  const draft: PlanDraft = { ...start, ...patch, stockId };
  const set = (next: Partial<PlanDraft>) => setPatch((old) => ({ ...old, ...next }));
  const stock = stocks.find(({ id }) => id === stockId), currency = foreign(stock?.currency ?? plan?.currency);
  /** 換一檔股票。幣別不同時金額要重填，不能把台幣的數字當成美元。 */
  function pick(id: string) {
    const other = stockId !== '' && foreign(stocks.find((item) => item.id === id)?.currency) !== currency;
    setPatch(({ accountId, ...rest }) => ({ ...rest, ...(plan && accountId !== undefined && { accountId }), ...(other && { amount: '' }), stockId: id }));
  }
  const amount = parseNumber(draft.amount), whole = !currency;
  const errors = {
    stock: !stockId && 'ui.invest.form.error.stock',
    amount: (!amount || (whole && !Number.isInteger(amount))) && (whole ? 'ui.invest.plan.needWholeAmount' : 'ui.invest.plan.needAmount'),
    date: !isDate(draft.startDate) && 'ui.invest.form.error.date',
  };
  const say = (key: keyof typeof errors) => (tried && errors[key] ? t(errors[key]) : undefined);

  const progress = { lastGenerated: plan?.lastGenerated ?? '', startDate: draft.startDate, frequency: draft.frequency };
  const next = errors.date ? null : nextPlanDate(progress), missed = errors.date ? 0 : missedPeriods(progress, today);
  const price = stock && isPriced(stock) ? stock.currentPrice : null;
  const bought = price && amount ? new Decimal(amount).div(price).toDecimalPlaces(stock?.market === 'US' ? 4 : 0, Decimal.ROUND_DOWN).toNumber() : null;
  const name = stock ? stock.name || stock.symbol : plan?.name ?? '';
  const list = async () => (await api.list<Record<string, unknown>>(URL)).map((row) => readPlan(row, []));

  async function undo(id: string) {
    try {
      await api.remove(`${URL}/${id}`);
      show(t('ui.invest.undone', { name }), 'success');
    } catch {
      show(t('ui.invest.undoFailed'), 'error');
    }
    notifyDataChanged('stocks');
  }

  function submit() {
    setTried(true);
    if (Object.values(errors).some(Boolean)) return;
    if (!readyToSave()) return;
    const body = planBody(draft);
    if (plan) {
      void change(async () => {
        const now = (await list()).find(({ id }) => id === plan.id);
        if (!now || !sameRecord(now, plan, PLAN_KEYS)) {
          notifyDataChanged('stocks');
          throw new ApiResponseError(409, t(now ? 'ui.invest.form.changedElsewhere' : 'ui.invest.form.gone'));
        }
        return api.put(`${URL}/${plan.id}`, body);
      }, () => { show(t('ui.invest.plan.saved', { name }), 'success'); onClose(); });
      return;
    }
    // 先記下原本有哪些，沒收到回應時才認得出新的那一個。讀不到就先不送。
    let known: Set<string> | null = null;
    void create({
      async send(clientRef) {
        known ??= new Set((await list()).map(({ id }) => id));
        return api.post(URL, { ...body, clientRef });
      },
      find: async () => (known ? (await list()).find((item) => isSamePlan(item, body, known!))?.id ?? null : null),
      update: (id) => api.put(`${URL}/${id}`, body),
    }, (id, earlier) => {
      const saved = t('ui.invest.plan.saved', { name });
      show(earlier ? t('ui.invest.form.savedEarlier', { item: saved }) : saved, 'success', { action: { label: t('ui.invest.undo'), onClick: () => void undo(id) } });
      onClose();
    });
  }

  return (
    <FormSheet
      title={t(plan ? 'ui.invest.plan.edit' : 'ui.invest.plan.add')} save={save} dirty={Object.keys(patch).length > 0} saveLabel={plan ? t('ui.add.saveEdit') : undefined}
      extra={plan && onDelete && <Button type="button" variant="ghost" className="text-danger hover:text-danger" disabled={save.state !== 'idle'} onClick={onDelete}>{t('common.delete')}</Button>}
      onSubmit={submit} onClose={onClose}
    >
      <ContextError context={context} />
      <SelectField
        label={t('features.stocks.common.stockLabel')} value={stockId} disabled={save.tied} hint={save.tied ? t('ui.invest.form.tied') : undefined} error={say('stock')}
        onChange={(event) => pick(event.target.value)}
      >
        <option value="" disabled>{t('ui.invest.form.pickStock')}</option>
        {plan && !stock && <option value={plan.stockId}>{plan.name}</option>}
        {byHolding(stocks).map((item) => <option key={item.id} value={item.id}>{item.name && item.name !== item.symbol ? `${item.name} ${item.symbol}` : item.symbol}</option>)}
      </SelectField>
      <Field
        label={currency ? t('ui.invest.plan.amountIn', { currency }) : t('ui.invest.plan.amount')} inputMode="decimal" autoComplete="off" suffix={currency ? undefined : t('ui.invest.set.yuan')}
        value={draft.amount} error={say('amount')} onChange={(event) => set({ amount: event.target.value })}
      />
      <SelectField label={t('features.stocks.settings.frequency')} value={draft.frequency} onChange={(event) => set({ frequency: event.target.value as Frequency })} options={FREQUENCIES.map((value) => ({ value, label: t(`features.stocks.settings.frequencyLabels.${value}`) }))} />
      <Field label={t('ui.invest.plan.startsOn')} type="date" value={draft.startDate} error={say('date')} onChange={(event) => set({ startDate: event.target.value })} />
      <AccountField context={context} value={draft.accountId} onChange={(accountId) => set({ accountId })} label={t('ui.invest.plan.paidFrom')} none={t('ui.add.noAccount')} />
      <TextareaField label={t('ui.invest.form.note')} optional rows={2} value={draft.note} onChange={(event) => set({ note: event.target.value })} />
      <section aria-label={t('ui.invest.form.preview')} className="grid gap-2 rounded-control bg-surface2 px-4 py-3 forced-colors:border" data-testid="plan-preview">
        <dl className="grid gap-1.5">
          {!errors.date && <PreviewLine label={t('ui.invest.plan.when')}>{schedule(draft)}</PreviewLine>}
          {next && missed === 0 && <PreviewLine label={t('ui.invest.plan.next')}>{dayText(next)}</PreviewLine>}
          <PreviewLine strong label={t('ui.invest.plan.amount')}><Money value={amount} currency={currency} /></PreviewLine>
          {bought !== null && bought > 0 && <PreviewLine label={t('ui.invest.plan.about')}>{t('features.stocks.portfolio.shareUnit', { count: formatShares(bought) })}</PreviewLine>}
        </dl>
        {missed > 0 && <p className="type-body font-medium text-warn">{t('ui.invest.plan.catchUp', { count: missed })}</p>}
        {bought === 0 && <p className="type-body font-medium text-warn">{t('ui.invest.plan.tooSmall')} <Money value={price} format="price" currency={currency} /></p>}
      </section>
    </FormSheet>
  );
}
