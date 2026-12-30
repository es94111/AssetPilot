'use client';

import { ChevronDown, ChevronRight, Pencil, Plus, Repeat2, Trash2, Wallet, X } from 'lucide-react';
import { useCallback, useEffect, useState, useSyncExternalStore, type RefObject } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, IconButton } from '@/components/ui/button';
import { Sheet } from '@/components/ui/Sheet';
import { currencyDecimals, formatAmount, hasOperator } from '@/lib/amountExpression';
import { formatShort } from '@/lib/money';
import { TRANSACTION_NOTE_MAX_LENGTH } from '@/lib/transactionEditRules';
import { cn } from '@/lib/utils';
import { AmountInput, type AmountHandle } from './AmountInput';
import { CategoryPicker } from './CategoryPicker';
import { CategoryTiles } from './CategoryTiles';
import { Extras } from './Extras';
import { CurrencyChip, ExchangeLine, FieldErrorText, TransferFields, useAccountOptions, useDateName } from './Fields';
import { Keypad } from './Keypad';
import { Notices } from './Notices';
import { ToLedger, TypeSwitch } from './TypeSwitch';
import type { FormType } from './types';
import type { SaveModel } from './useSave';
import type { TransactionFormModel } from './useTransactionForm';

const LOW = '(max-height: 43.74rem)';
/** 橫的手機。條件和 form.css 的兩欄版面相同。 */
const SIDEWAYS = '(orientation: landscape) and (max-height: 30em)';

function useMatches(media: string) {
  const subscribe = useCallback((listener: () => void) => {
    const query = window.matchMedia(media);
    query.addEventListener('change', listener);
    return () => query.removeEventListener('change', listener);
  }, [media]);
  return useSyncExternalStore(subscribe, () => window.matchMedia(media).matches, () => false);
}

/** 編輯時的標題。點標題可以改成收入或支出，平常不佔位置。 */
function EditTitle({ form }: { form: TransactionFormModel }) {
  const { t } = useT();
  return (
    <span className="txf-title">
      <Pencil aria-hidden="true" />
      <span aria-hidden="true">{t(form.values.type === 'income' ? 'ui.add.editIncome' : 'ui.add.editExpense')}</span>
      <ChevronDown aria-hidden="true" />
      <select data-ui="" className="txf-cover" aria-label={t('features.common.type')} value={form.values.type} onChange={(event) => form.setType(event.target.value as FormType)}>
        <option value="expense">{t('features.transactions.typeLabels.expense')}</option>
        <option value="income">{t('features.transactions.typeLabels.income')}</option>
      </select>
    </span>
  );
}

/** 手機：直的由上到下，橫的分成左右兩欄。 */
export function PhoneLayout({ form, save, amountBox, onDelete }: {
  form: TransactionFormModel; save: SaveModel; amountBox: RefObject<AmountHandle | null>; onDelete: () => void;
}) {
  const { t } = useT();
  const low = useMatches(LOW);
  const sideways = useMatches(SIDEWAYS);
  const [picker, setPicker] = useState(false);
  const accounts = useAccountOptions(form);
  const dateName = useDateName();
  const { values, result, error, arrangement, suggestions, currency } = form;
  const formula = hasOperator(values.amount);
  const big = result.status === 'ok' ? formatAmount(result.text) : '0';
  const failed = error?.field;

  // 分類沒選就存：那一區搖一下，並捲到看得到的地方。
  useEffect(() => {
    if (failed === 'category') document.getElementById('transaction-categories')?.scrollIntoView({ block: 'nearest' });
  }, [failed, error?.id]);

  const suggested = suggestions.map((suggestion) => suggestion.categoryId);
  const first = arrangement ? (low ? arrangement.likely : arrangement.now) : [];
  const second = arrangement && !low ? arrangement.fixed : [];
  let ids = [...new Set([...suggested, ...first, ...second])].slice(0, Math.max(10, suggested.length));
  // 從「全部分類」選了不在這十格裡的，放到最前面，才看得到選了什麼。
  if (values.categoryId && !ids.includes(values.categoryId)) ids = [values.categoryId, ...ids.slice(0, 9)];
  const heading = failed === 'category' ? null : suggested.length ? t('ui.add.suggested') : t(arrangement?.personal ? 'ui.add.nowCommon' : 'ui.add.common');

  // 橫的時候放在數字鍵上面，眼睛和手指在同一邊，和 App 相同。
  const figure = (
    <>
      <div className="txf-amount">
        <CurrencyChip form={form} />
        <div className="txf-figure">
          <AmountInput
            ref={amountBox} id="transaction-amount" aria-label={t('ui.add.amount')} aria-invalid={failed === 'amount' || undefined}
            aria-describedby={failed === 'amount' ? 'transaction-error-amount' : undefined}
            // 用下面的數字鍵盤，不跳系統鍵盤。接了實體鍵盤仍然可以直接打。
            inputMode="none" enterKeyHint="done" value={values.amount} onChange={form.setAmount}
            className={formula ? 'txf-formula' : 'txf-big'}
          />
          {formula
            ? <output htmlFor="transaction-amount" className="txf-big" style={{ '--chars': big.length + (result.rounded ? 1 : 0) } as React.CSSProperties}>{result.rounded && '≈'}{big}</output>
            : form.amount >= 100_000 && <span className="type-sub text-text2">{formatShort(form.amount)}</span>}
        </div>
      </div>
      <FieldErrorText form={form} fields={['amount']} className="justify-end" />
    </>
  );

  return (
    <div className="txf-phone">
      <div className="txf-main">
        <div className="txf-bar">
          <IconButton label={t('common.close')} icon={<X />} size="icon-lg" disabled={save.saving} onClick={save.close} />
          {form.edit ? <EditTitle form={form} /> : <TypeSwitch form={form} />}
          {form.edit ? (
            <IconButton label={t('ui.tx.detail.delete')} icon={<Trash2 />} size="icon-lg" className="text-danger hover:bg-danger-soft hover:text-danger" disabled={save.saving} onClick={onDelete} />
          ) : (
            <IconButton
              label={t(save.continuous ? 'ui.add.continuousOn' : 'ui.add.continuous')} icon={<Repeat2 />} size="icon-lg" aria-pressed={save.continuous}
              className={save.continuous ? 'bg-accent-soft text-accent-text hover:text-accent-text' : undefined}
              onClick={() => save.setContinuous(!save.continuous)}
            />
          )}
        </div>
        <ToLedger form={form} className="txf-ledger text-center" />
        <Notices form={form} save={save} />

        {!sideways && figure}

        <div className="txf-scroll">
          <ExchangeLine form={form} />
          {form.transfer && <div className="pt-1 pb-2"><TransferFields form={form} /></div>}
          <div className="txf-chips">
            {!form.transfer && (
              <span className="txf-chip txf-chip-account">
                <Wallet aria-hidden="true" />
                <span aria-hidden="true" className="truncate">{form.account?.name ?? t('ui.add.pickAccount')}</span><ChevronDown aria-hidden="true" />
                <select id="transaction-account" data-ui="" className="txf-cover" aria-label={t('features.common.account')} value={values.accountId} onChange={(event) => form.pickAccount(event.target.value)}>
                  <option value="">{t('ui.add.noAccount')}</option>
                  {accounts.map((option) => <option key={option.value} value={option.value} disabled={option.disabled}>{option.label}</option>)}
                </select>
              </span>
            )}
            <span className={cn('txf-chip', failed === 'date' && 'border-danger', values.date !== form.today && 'txf-chip-on')}>
              <span aria-hidden="true">{dateName(values.date, form.today)}</span><ChevronDown aria-hidden="true" />
              <input
                id="transaction-date" type="date" data-ui="" className="txf-cover" aria-label={t('features.common.date')} value={values.date}
                onClick={(event) => { try { event.currentTarget.showPicker(); } catch { /* 有些瀏覽器點一下本來就會打開 */ } }}
                onChange={(event) => form.setDate(event.target.value)}
              />
            </span>
            <span className="txf-chip txf-chip-note">
              {!values.note && <Plus aria-hidden="true" />}
              <input
                id="transaction-note" data-ui="" type="text" maxLength={TRANSACTION_NOTE_MAX_LENGTH} aria-label={t('ui.add.note')} placeholder={t('ui.add.note')}
                autoComplete="off" enterKeyHint="done" value={values.note} onChange={(event) => form.setNote(event.target.value)}
                // 打完店名按「完成」先收起鍵盤看一眼，不直接送出。
                onKeyDown={(event) => {
                  if (event.key !== 'Enter' || event.ctrlKey || event.metaKey || event.nativeEvent.isComposing || event.keyCode === 229) return;
                  if (!window.matchMedia('(pointer: coarse)').matches) return;
                  event.preventDefault();
                  event.currentTarget.blur();
                }}
              />
            </span>
          </div>
          <FieldErrorText form={form} fields={['date']} />

          <div className="txf-middle">
            {!form.transfer && (
              <section id="transaction-categories" key={failed === 'category' ? error!.id : 0} className={failed === 'category' ? 'txf-shake' : undefined}>
                <div className="flex min-h-12 items-center justify-between gap-2">
                  {heading === null ? <FieldErrorText form={form} fields={['category']} /> : <h3 className="txf-label">{heading}</h3>}
                  <button type="button" className="txf-link" aria-haspopup="dialog" onClick={() => setPicker(true)}>
                    {values.uncategorized && !form.edit ? t('features.common.uncategorized') : t('ui.add.allCategories')}<ChevronRight aria-hidden="true" className="size-4" />
                  </button>
                </div>
                {form.status === 'loading'
                  ? <div className="ui-skeleton h-36 rounded-card" aria-hidden="true" />
                  : <CategoryTiles ids={ids} categories={form.data.categories} selected={values.categoryId} onPick={form.pickCategory} label={heading ?? t('ui.add.needCategory')} scroll={low} />}
              </section>
            )}
            {!form.transfer && <Extras form={form} wide={false} />}
          </div>
        </div>
      </div>
      <div className="txf-foot">
        {sideways && figure}
        <FieldErrorText form={form} fields={form.customCurrency ? ['form'] : ['form', 'currency']} className="pb-2" />
        <Keypad decimals={currencyDecimals(currency)} onPress={(key) => amountBox.current?.press(key)} />
        <Button type="submit" loading={save.saving} done={save.done} className="txf-save">{t(form.edit ? 'ui.add.saveEdit' : 'ui.add.save')}</Button>
      </div>

      <Sheet open={picker} onOpenChange={setPicker} title={t('ui.add.allCategories')}>
        <CategoryPicker
          type={values.type} categories={form.data.categories} shops={form.shops} selected={values.categoryId}
          onPick={(id) => { if (id) form.pickCategory(id); else form.skipCategory(); setPicker(false); }}
        />
      </Sheet>
    </div>
  );
}
