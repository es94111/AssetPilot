'use client';

import { ArrowDownUp, ChevronDown, CircleAlert } from 'lucide-react';
import { useState, type KeyboardEvent, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, IconButton } from '@/components/ui/button';
import { Field, SelectField } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { subtractAmount } from '@/lib/amountExpression';
import { addCalendarDays } from '@/lib/calendarDates';
import { formatMoney } from '@/lib/money';
import { cn } from '@/lib/utils';
import { accountCurrency, isDisabledCard, type ErrorField } from './types';
import type { TransactionFormModel } from './useTransactionForm';

type Props = { form: TransactionFormModel };

/** 這一格哪裡不對。同一個錯誤再發生一次也會重新報讀。 */
export function FieldErrorText({ form, fields, className }: Props & { fields: ErrorField[]; className?: string }) {
  const { error } = form;
  if (!error || !fields.includes(error.field)) return null;
  return (
    <p key={error.id} id={`transaction-error-${error.field}`} role="alert" className={cn('type-sub flex gap-1.5 font-medium text-danger', className)}>
      <CircleAlert aria-hidden="true" className="mt-px size-4 shrink-0" /><span>{error.message}</span>
    </p>
  );
}

const OTHER = 'other';

/** 金額左邊的幣別。外觀自己畫，選單用系統原生的。 */
export function CurrencyChip({ form, className }: Props & { className?: string }) {
  const { t } = useT();
  if (form.transfer) return <span className={cn('txf-chip txf-chip-still', className)}>{form.currency}</span>;
  const { currency } = form.values;
  const codes = [...new Set([...form.data.currencies, ...(/^[A-Z]{3}$/.test(currency) ? [currency] : [])])];
  return (
    <span className={cn('txf-chip', className)}>
      <span aria-hidden="true">{currency || '—'}</span><ChevronDown aria-hidden="true" />
      <select
        id="transaction-currency" data-ui="" className="txf-cover" aria-label={t('features.common.currency')}
        value={form.customCurrency ? OTHER : currency}
        onChange={(event) => {
          form.setCustomCurrency(event.target.value === OTHER);
          if (event.target.value !== OTHER) form.pickCurrency(event.target.value);
        }}
      >
        {codes.map((code) => <option key={code} value={code}>{code}</option>)}
        <option value={OTHER}>{t('ui.add.otherCurrency')}</option>
      </select>
    </span>
  );
}

/** 外幣的一行小字：約多少台幣、匯率、手續費。點開可以改。 */
export function ExchangeLine({ form }: Props) {
  const { t } = useT();
  const [open, setOpen] = useState(false);
  const { values, exchange, update } = form;
  const code = form.customCurrency && !form.transfer && (
    <Field
      id="transaction-currency-code" label={t('ui.add.currencyCode')} maxLength={3} autoFocus autoCapitalize="characters" autoComplete="off"
      value={values.currency} onChange={(event) => form.pickCurrency(event.target.value.toUpperCase().replace(/[^A-Z]/g, ''))}
      error={form.error?.field === 'currency' ? form.error.message : undefined}
    />
  );
  const followed = form.replacedCurrency && !form.transfer && (
    <p role="status" className="type-sub flex flex-wrap items-center gap-x-3 text-text2">
      {t('ui.add.currencyFollowed', { currency: values.currency })}
      <button type="button" className="txf-link" onClick={form.undoCurrency}>{t('ui.add.currencyBack', { currency: form.replacedCurrency })}</button>
    </p>
  );
  if (!exchange.foreign) return <>{code}{followed}</>;

  const pieces = [
    exchange.twd !== null && t('ui.add.aboutTwd', { amount: formatMoney(exchange.twd) }),
    exchange.loading && !values.fxRate ? t('ui.add.fxLoading')
      : Number(values.fxRate) > 0 ? t(values.fxRateEdited ? 'ui.add.rateManual' : 'ui.add.rate', { rate: values.fxRate }) : t('ui.add.systemRate'),
    exchange.feeApplies && (Number(values.fxFee) > 0 ? t('ui.add.feeManual', { amount: formatMoney(values.fxFee) }) : t('ui.add.feeRate', { rate: exchange.feeRate })),
  ].filter(Boolean);
  return (
    <div className="grid gap-2">
      {code}{followed}
      <button type="button" className="txf-rate" aria-expanded={open} onClick={() => setOpen(!open)}>
        <span>{pieces.join('・')}</span><ChevronDown aria-hidden="true" className={cn('size-4 shrink-0', open && 'rotate-180')} />
      </button>
      {open && (
        <div className="grid gap-3 rounded-control border border-line bg-surface p-3 tablet:grid-cols-2">
          <Field
            id="transaction-fx-rate" label={t('features.transactions.fxRateLabel', { currency: values.currency })} inputMode="decimal" autoComplete="off"
            value={values.fxRate} placeholder={t('features.transactions.fxRatePlaceholder')}
            onChange={(event) => update({ fxRate: event.target.value.replace(/[^\d.]/g, ''), fxRateEdited: event.target.value !== '' })}
          />
          {exchange.feeApplies && (
            <div>
              <Field
                id="transaction-fx-fee" label={t('features.recurring.fxFeeLabel')} inputMode="numeric" autoComplete="off"
                value={values.fxFee} placeholder={t('features.transactions.fxFeePlaceholder')}
                hint={t('features.transactions.fxFeeHint', {
                  rate: exchange.feeRate,
                  suggestion: exchange.autoFee > 0 ? t('features.transactions.fxFeeSuggestion', { amount: formatMoney(exchange.autoFee) }) : '',
                })}
                onChange={(event) => update({ fxFee: event.target.value.replace(/\D/g, ''), fxFeeEdited: true })}
              />
              {values.fxFeeEdited && (
                <Button type="button" variant="outline" size="sm" className="mt-2" onClick={() => update({ fxFeeEdited: false, fxFee: exchange.autoFee > 0 ? String(exchange.autoFee) : '' })}>
                  {t('features.common.autoCalculate')}
                </Button>
              )}
            </div>
          )}
        </div>
      )}
    </div>
  );
}

/** 帳戶選項。停用的信用卡不能再記支出，已經選著的（編輯舊交易）可以留著。 */
export function useAccountOptions(form: TransactionFormModel) {
  const { t } = useT();
  return form.data.accounts.map((account) => {
    const off = isDisabledCard(account);
    const name = accountCurrency(account) === 'TWD' ? account.name : `${account.name} (${accountCurrency(account)})`;
    return {
      value: account.id, label: off ? t('ui.add.disabledCard', { name }) : name,
      disabled: off && form.values.type === 'expense' && account.id !== form.values.accountId,
    };
  });
}

/** 轉出、轉入、對調，以及轉出之後剩多少。 */
export function TransferFields({ form, onKeyDown }: Props & { onKeyDown?: (event: KeyboardEvent) => void }) {
  const { t } = useT();
  const { from, to, amount, error, data } = form;
  const options = data.accounts.map((account) => ({ value: account.id, label: `${account.name} (${accountCurrency(account)})` }));
  const select = (side: 'from' | 'to') => (
    <SelectField
      id={`transaction-${side}`} required label={t(side === 'from' ? 'features.transactions.transferOut' : 'features.transactions.transferIn')}
      value={side === 'from' ? form.values.fromAccountId : form.values.toAccountId}
      onChange={(event) => form.setTransferAccount(side, event.target.value)} onKeyDown={onKeyDown}
      options={[{ value: '', label: t('ui.add.pickAccount') }, ...options]}
      error={error?.field === side ? error.message : undefined}
    />
  );
  const crossed = from && to && accountCurrency(from) !== accountCurrency(to);
  const left = from && Number.isFinite(Number(from.balance)) && amount > 0 ? subtractAmount(Number(from.balance), String(amount)) : null;
  return (
    <div className="grid gap-3">
      <div className="grid grid-cols-[minmax(0,1fr)_auto] items-center gap-x-2">
        <div className="grid gap-3">{select('from')}{select('to')}</div>
        <IconButton label={t('ui.add.swap')} icon={<ArrowDownUp />} variant="outline" size="icon-lg" onClick={form.swap} />
      </div>
      {crossed && <p role="status" className="type-sub text-warn">{t('ui.add.crossCurrency')}</p>}
      {left !== null && (
        <p className="type-body flex flex-wrap items-baseline justify-between gap-x-3 text-text2">
          <span>{t('ui.add.after', { name: from!.name })}</span>
          <Money value={left} currency={accountCurrency(from)} symbol className={cn('type-amount-row', left < 0 ? 'text-danger' : 'text-text')} />
        </p>
      )}
    </div>
  );
}

const weekday = new Intl.DateTimeFormat('zh-TW', { weekday: 'short', timeZone: 'UTC' });

/** 今天、昨天，或 12/20 週日。 */
export function useDateName() {
  const { t } = useT();
  return (date: string, today: string) => {
    if (date === today) return t('ui.core.today');
    if (date === addCalendarDays(today, -1)) return t('ui.core.yesterday');
    const [year, month, day] = date.split('-').map(Number);
    if (!year || !month || !day) return t('ui.add.pickDate');
    const short = `${month}/${day} ${weekday.format(new Date(`${date}T00:00:00Z`))}`;
    return date.slice(0, 4) === today.slice(0, 4) ? short : `${year}/${short}`;
  };
}

/** 表單上方的一條訊息：上次沒存的內容、連續記帳的進度、讀不到資料。 */
export function Notice({ children, action, tone }: { children: ReactNode; action?: ReactNode; tone?: 'warn' }) {
  return (
    <div role="status" className={cn('txf-notice', tone === 'warn' && 'bg-warn-soft text-warn')}>
      <span className="min-w-0 flex-1">{children}</span>{action}
    </div>
  );
}
