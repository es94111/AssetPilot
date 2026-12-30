'use client';

import { useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field, SelectField } from '@/components/ui/Field';
import { Presence } from '@/components/ui/Presence';
import { Segmented } from '@/components/ui/Segmented';
import { Sheet } from '@/components/ui/Sheet';
import { Switch } from '@/components/ui/Switch';
import { useToast } from '@/components/ui/Toast';
import { currencyDecimals, evaluateAmount } from '@/lib/amountExpression';
import { isCalendarIsoDate } from '@/lib/calendarDates';
import { ApiResponseError, getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { resolveFxRateAfterAccountCurrencyChange } from '@/lib/recurringFxRequest';
import { createOnce, ledgerApi, Refused } from '@/lib/saveOnce';
import { useSay } from '../home/format';
import { AmountField, Failure } from '../plan/parts';
import { useEdit } from '../plan/useEdit';
import { useSubmit } from '../plan/useSubmit';
import { ConflictDialog } from '../transactions/form/ConflictDialog';
import { convert, currencyOf, editValues, newValues, ruleContents, suggestedValues, type Account, type Category, type Item, type Rule, type Suggestion, type Values } from './model';
import { Preview } from './Preview';
import { useTrouble } from './Trouble';
import { useRate } from './useRate';

const FREQUENCIES = ['daily', 'weekly', 'monthly', 'yearly'] as const;
type Errors = Partial<Record<'amount' | 'rate' | 'date' | 'category' | 'account', string>>;
interface Body {
  type: string; amount: number; currency: string; fxRate: number; categoryId: string | null; accountId: string | null; frequency: string; startDate: string; note: string; excludeFromStats: boolean;
  fxFee?: number; smartSuggestionSignature?: string;
}

export interface RuleFormProps {
  open: boolean; item: Item | null; suggestion: Suggestion | null; today: string; accounts: readonly Account[]; categories: readonly Category[]; currencies: readonly string[]; defaultCurrency: string;
  onClose: () => void; onDelete: (item: Item) => void; onExpired: () => void;
}

/** 新增或修改固定收支。每次打開都用新的 key，內容才不會留著上一次的。 */
export function RuleForm({ open, item, suggestion, today, accounts, categories, currencies, defaultCurrency, onClose, onDelete, onExpired }: RuleFormProps) {
  const { t } = useT();
  const say = useSay();
  const show = useToast();
  const { canWrite } = useActiveLedger();
  const { busy, failure, run, clear } = useSubmit();
  const tell = useTrouble(today);
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const [create] = useState(() => createOnce<Rule, Body>({
    api, url: '/api/recurring', canUpdate: (sent, next) => sent.type === next.type,
    matches: (row, body) => row.type === body.type && row.note === body.note && row.frequency === body.frequency && row.startDate === body.startDate && row.currency === body.currency
      && (row.categoryId ?? null) === body.categoryId && (row.accountId ?? null) === body.accountId && Math.abs(Number(row.amount) - body.amount * body.fxRate) < 1.01,
  }));
  const edit = useEdit<Rule>({ api, url: '/api/recurring', opened: item?.rule ?? null, scope: 'recurring' });
  const [start, setStart] = useState<Values>(() => (item ? editValues(item.rule, item.account) : suggestion ? suggestedValues(suggestion, today) : newValues(today, accounts, defaultCurrency)));
  const [values, setValues] = useState(start);
  const [dated, setDated] = useState(Boolean(item || suggestion));
  const [errors, setErrors] = useState<Errors>({});
  const kept = item || suggestion ? start : null;
  const update = (change: Partial<Values>) => setValues((now) => ({ ...now, ...change }));
  const rate = useRate({ api, currency: values.currency, kept: kept?.currency ?? null, onRate: (currency, next) => setValues((now) => (now.currency === currency ? { ...now, rate: next } : now)) });

  // 還沒選過日期時跟著今天走，放著過了午夜也不會存成昨天。
  const startDate = dated ? values.startDate : today;
  const account = accounts.find((option) => option.id === values.accountId) ?? null;
  const entered = evaluateAmount(values.amount, currencyDecimals(values.currency)), amount = entered.status === 'ok' ? Number(entered.text) : 0;
  const { foreign, feeRate, twd, fee } = convert(values, amount, account);
  const typedFee = evaluateAmount(values.fee, 0), ownFee = typedFee.status === 'ok' ? Number(typedFee.text) : 0;

  const pickCurrency = (currency: string, change: Partial<Values> = {}) => update({
    ...change, currency, fee: '', feeEdited: false,
    rate: resolveFxRateAfterAccountCurrencyChange({ currentRate: values.rate, currentCurrency: values.currency, nextCurrency: currency, preservedHistoricalCurrency: kept?.currency ?? null, historicalRate: kept?.rate ?? null }),
  });
  const pickAccount = (accountId: string) => {
    const next = accounts.find((option) => option.id === accountId);
    // 已經填了金額就不能自己換幣別，100 元會變成 100 美元。
    if (next && !values.amount && currencyOf(next) !== values.currency) pickCurrency(currencyOf(next), { accountId });
    else update({ accountId });
  };
  const differs = account && values.amount && currencyOf(account) !== values.currency && account.category !== 'credit_card' ? currencyOf(account) : '';

  const choices = categories.filter((category) => category.type === values.type);
  const ordered = choices.filter((category) => !category.parentId).flatMap((top) => [top, ...choices.filter((category) => category.parentId === top.id)]);
  const places = accounts.filter((option) => option.isActive !== false || option.id === values.accountId);
  const goneCategory = values.categoryId && !choices.some((category) => category.id === values.categoryId), goneAccount = values.accountId && !account;

  async function save(against?: Rule) {
    const found: Errors = {};
    if (!(amount > 0) || (!foreign && twd < 1)) found.amount = t('ui.recurring.form.needAmount');
    if (foreign && !(Number(values.rate) > 0)) found.rate = t('ui.recurring.form.needRate');
    else if (foreign && amount > 0 && twd < 1) found.amount = t('ui.recurring.form.tooSmall');
    if (!isCalendarIsoDate(startDate)) found.date = t('ui.goals.form.needDate');
    if (goneCategory) found.category = t('ui.goals.form.needCategory');
    if (goneAccount) found.account = t('ui.goals.form.needAccount');
    setErrors(found);
    if (Object.keys(found).length) return;
    const body: Body = {
      type: values.type, amount, currency: values.currency, fxRate: foreign ? Number(values.rate) : 1, categoryId: values.categoryId || null, accountId: values.accountId || null,
      frequency: values.frequency, startDate, note: values.note.trim(), excludeFromStats: values.excludeFromStats,
      ...(feeRate > 0 && values.feeEdited ? { fxFee: ownFee } : {}),
      ...(suggestion ? { smartSuggestionSignature: suggestion.signature } : {}),
    };
    const done = await run(async () => {
      try {
        await (item ? edit.save(body, ruleContents({ ...body, originalAmount: amount }, 'fxFee' in body), (rule) => ruleContents(rule, 'fxFee' in body), against) : create(body));
      } catch (error) {
        if (!(error instanceof ApiResponseError && error.code === 'RecurringSuggestionExpired')) throw error;
        onExpired();
        throw new Refused(t('ui.recurring.form.expired'));
      }
    });
    if (!done) return;
    // 已經設好的建議不用再出現。沒收起來也不影響剛才存好的。
    if (suggestion) await api.send('POST', '/api/recurring/suggestions/dismiss', { signature: suggestion.signature }).catch(() => {});
    const name = body.note || categories.find((category) => category.id === body.categoryId)?.name || t(body.type === 'income' ? 'features.common.income' : 'features.common.expense');
    show(t(item ? 'ui.goals.form.updated' : 'ui.goals.form.created', { name }), 'success');
    onClose();
    notifyDataChanged('recurring');
  }

  const income = values.type === 'income';
  const latest = edit.conflict;
  const now = latest && editValues(latest, accounts.find((option) => option.id === latest.accountId) ?? null);
  const row = (label: string, write: (from: Values) => string, always?: boolean) => [label, write(now!), write({ ...values, startDate }), always] as const;
  const takeLatest = () => {
    setStart(now!);
    setValues(now!);
    edit.accept();
    setErrors({});
    clear();
  };
  return (
    <>
      <Sheet
        open={open && canWrite} onOpenChange={(next) => { if (!next && !busy) onClose(); }} title={t(item ? 'ui.recurring.form.edit' : 'ui.recurring.add')}
        footer={(
          <>
            {item && <Button type="button" variant="ghost" className="text-danger hover:bg-danger-soft hover:text-danger tablet:me-auto" disabled={busy} onClick={() => onDelete(item)}>{t('ui.plan.delete')}</Button>}
            <Button type="submit" form="rule-form" loading={busy}>{t(failure ? 'ui.core.tryAgain' : item ? 'ui.plan.saveChanges' : 'ui.plan.save')}</Button>
          </>
        )}
      >
        <form id="rule-form" noValidate onSubmit={(event) => { event.preventDefault(); void save(); }}>
          <fieldset disabled={busy} className="space-y-5">
            {item?.group === 'stopped' && <p className="type-body text-pretty font-medium text-warn">{tell(item, true)}</p>}
            {!item && <Segmented label={t('ui.recurring.form.type')} value={values.type} onChange={(type) => update({ type, categoryId: '' })} className="w-full" options={[{ value: 'expense', label: t('features.common.expense') }, { value: 'income', label: t('features.common.income') }]} />}
            <div className="grid grid-cols-[repeat(auto-fit,minmax(min(9rem,100%),1fr))] gap-x-3 gap-y-5">
              <AmountField label={t('ui.recurring.form.amount')} unit={foreign ? values.currency : 'NT$'} value={values.amount} onChange={(next) => update({ amount: next })} error={errors.amount} />
              <SelectField label={t('ui.recurring.form.currency')} value={values.currency} onChange={(event) => pickCurrency(event.target.value)} options={[...new Set([values.currency, ...currencies])].sort((a, b) => currencies.indexOf(a) - currencies.indexOf(b))} />
            </div>
            {foreign && (
              <div>
                <Field
                  label={t('ui.recurring.form.rate', { currency: values.currency })} inputMode="decimal" autoComplete="off" value={values.rate} error={errors.rate}
                  onChange={(event) => { rate.typed(); update({ rate: event.target.value.replace(/[^\d.]/g, '') }); }}
                  hint={rate.status === 'loading' ? t('ui.recurring.form.rateLoading') : rate.status === 'failed' ? t('ui.recurring.form.rateFailed') : twd > 0 ? t('ui.recurring.form.rateHint', { amount: say(twd) }) : undefined}
                />
                <Button type="button" variant="ghost" size="sm" className="-ms-3 mt-1 text-accent-text" disabled={rate.status === 'loading'} onClick={rate.refresh}>{t('ui.recurring.form.rateRefresh')}</Button>
              </div>
            )}
            <SelectField label={t('ui.recurring.category')} value={values.categoryId} error={errors.category} onChange={(event) => update({ categoryId: event.target.value })}>
              <option value="">{t('ui.home.uncategorized')}</option>
              {goneCategory && <option value={values.categoryId}>{t('ui.budget.goneCategory')}</option>}
              {ordered.map((category) => <option key={category.id} value={category.id}>{category.parentId ? `　${category.name}` : category.name}</option>)}
            </SelectField>
            <div>
              <SelectField label={t(income ? 'ui.recurring.form.into' : 'ui.recurring.form.outOf')} value={values.accountId} error={errors.account} onChange={(event) => pickAccount(event.target.value)}>
                <option value="">{t('ui.recurring.noAccount')}</option>
                {goneAccount && <option value={values.accountId}>{t('ui.goals.goneAccount')}</option>}
                {places.map((option) => <option key={option.id} value={option.id}>{currencyOf(option) === 'TWD' ? option.name : `${option.name}（${currencyOf(option)}）`}</option>)}
              </SelectField>
              {differs && (
                <p className="type-sub mt-1.5 flex flex-wrap items-center gap-x-2 text-text2">
                  {t('ui.recurring.form.differs', { account: differs, currency: values.currency })}
                  <Button type="button" variant="ghost" size="sm" className="-ms-3 text-accent-text" onClick={() => pickCurrency(differs)}>{t('ui.recurring.form.use', { currency: differs })}</Button>
                </p>
              )}
            </div>
            {feeRate > 0 && (
              <div>
                <AmountField
                  label={t('ui.recurring.form.fee')} value={values.feeEdited ? values.fee : fee ? String(fee) : ''} onChange={(next) => update({ fee: next, feeEdited: true })}
                  hint={values.feeEdited ? t('ui.recurring.form.feeOwn', { rate: feeRate }) : t('ui.recurring.form.feeAuto', { rate: feeRate })}
                />
                {values.feeEdited && <Button type="button" variant="ghost" size="sm" className="-ms-3 mt-1 text-accent-text" onClick={() => update({ fee: '', feeEdited: false })}>{t('ui.recurring.form.feeReset')}</Button>}
              </div>
            )}
            <div className="grid grid-cols-[repeat(auto-fit,minmax(min(9rem,100%),1fr))] gap-x-3 gap-y-5">
              <SelectField label={t('ui.recurring.form.frequency')} value={values.frequency} onChange={(event) => update({ frequency: event.target.value })} options={FREQUENCIES.map((value) => ({ value, label: t(`features.recurring.frequencyLabels.${value}`) }))} />
              <Field type="date" label={t('ui.recurring.start')} value={startDate} error={errors.date} onChange={(event) => { setDated(true); update({ startDate: event.target.value }); }} />
            </div>
            {item?.group === 'paused' ? <p className="type-body text-text2">{t('ui.recurring.pausedNote')}</p>
              : isCalendarIsoDate(startDate) && <Preview schedule={{ frequency: values.frequency, startDate, lastGenerated: item?.rule.lastGenerated }} today={today} />}
            <Field label={t('ui.recurring.form.note')} optional value={values.note} maxLength={200} autoComplete="off" onChange={(event) => update({ note: event.target.value })} hint={t('ui.recurring.form.noteHint')} />
            <Switch label={t('features.common.excludeFromStats')} hint={t('ui.add.excludeHint')} checked={values.excludeFromStats} onChange={(excludeFromStats) => update({ excludeFromStats })} />
          </fieldset>
          <Failure text={failure} className="mt-5" />
        </form>
      </Sheet>
      <Presence>{now && (
        <ConflictDialog
          rows={[
            row(t('ui.recurring.form.amount'), (from) => say(Number(evaluateAmount(from.amount, currencyDecimals(from.currency)).text) || 0, from.currency), true),
            ...(foreign || now.currency !== 'TWD' ? [row(t('ui.recurring.form.rate', { currency: values.currency }), (from) => (from.currency === 'TWD' ? '' : String(Number(from.rate) || '')))] : []),
            row(t('ui.recurring.category'), (from) => (from.categoryId ? categories.find((category) => category.id === from.categoryId)?.name ?? t('ui.budget.goneCategory') : t('ui.home.uncategorized'))),
            row(t(income ? 'ui.recurring.form.into' : 'ui.recurring.form.outOf'), (from) => (from.accountId ? accounts.find((option) => option.id === from.accountId)?.name ?? t('ui.goals.goneAccount') : t('ui.recurring.noAccount'))),
            ...(values.feeEdited || now.feeEdited ? [row(t('ui.recurring.form.fee'), (from) => (from.feeEdited ? say(Number(evaluateAmount(from.fee, 0).text) || 0) : t('ui.recurring.form.feeReset')))] : []),
            row(t('ui.recurring.form.frequency'), (from) => t(`features.recurring.frequencyLabels.${from.frequency}`)),
            row(t('ui.recurring.start'), (from) => from.startDate),
            row(t('ui.recurring.form.note'), (from) => from.note.trim()),
            row(t('features.common.excludeFromStats'), (from) => t(from.excludeFromStats ? 'ui.recurring.statsOut' : 'ui.recurring.statsIn')),
          ]}
          onLatest={takeLatest} onMine={() => void save(edit.accept())} onClose={edit.dismiss}
        />
      )}</Presence>
    </>
  );
}
