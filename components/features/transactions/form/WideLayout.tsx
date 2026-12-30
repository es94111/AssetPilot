'use client';

import { ChevronDown, CornerDownLeft } from 'lucide-react';
import { useId, useRef, useState, type RefObject } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { controlClass, Field, SelectField } from '@/components/ui/Field';
import { formatAmount, hasOperator } from '@/lib/amountExpression';
import { formatShort } from '@/lib/money';
import { TRANSACTION_NOTE_MAX_LENGTH } from '@/lib/transactionEditRules';
import { cn } from '@/lib/utils';
import { AmountInput, type AmountHandle } from './AmountInput';
import { CategoryPicker } from './CategoryPicker';
import { Extras } from './Extras';
import { CurrencyChip, ExchangeLine, FieldErrorText, TransferFields, useAccountOptions } from './Fields';
import { Notices } from './Notices';
import { ToLedger, TypeSwitch } from './TypeSwitch';
import type { SaveModel } from './useSave';
import type { TransactionFormModel } from './useTransactionForm';

/** 建議的分類：有店名時用以前記過的，否則用這個時間常用的。 */
export function quickChoices(form: TransactionFormModel): { id: string; percent?: number }[] {
  if (form.suggestions.length) return form.suggestions.map((item) => ({ id: item.categoryId, percent: Math.round(item.confidence * 100) }));
  return (form.arrangement?.likely ?? []).slice(0, 3).map((id) => ({ id }));
}

function CategoryField({ form, onSubmit }: { form: TransactionFormModel; onSubmit: () => void }) {
  const { t } = useT();
  const labelId = useId();
  const [open, setOpen] = useState(false);
  const control = useRef<HTMLButtonElement>(null);
  const { category, data, values, error } = form;
  const parentOf = (id?: string | null) => data.categories.find((item) => item.id === id)?.name;
  const wrong = error?.field === 'category';
  const choices = quickChoices(form);
  const pick = (id: string) => {
    if (id) form.pickCategory(id); else form.skipCategory();
    setOpen(false);
    control.current?.focus();
  };

  return (
    <div key={wrong ? error.id : 0} className={wrong ? 'txf-shake' : undefined}>
      <span id={labelId} className="mb-1.5 block text-sm leading-5 font-semibold">{t('features.recurring.category')}</span>
      <div className="flex flex-wrap items-center gap-2">
        <button
          ref={control} type="button" id="transaction-category" data-value={values.categoryId}
          aria-labelledby={`${labelId} transaction-category-name`} aria-expanded={open} aria-keyshortcuts="1 2 3"
          aria-describedby={wrong ? 'transaction-error-category' : 'transaction-category-keys'}
          className={cn(controlClass, 'flex w-auto min-w-44 flex-1 cursor-pointer items-center gap-2 text-start', wrong && 'border-danger')}
          onClick={() => setOpen(!open)}
          onKeyDown={(event) => {
            // 選好分類後，在這裡按 Enter 就是存好，不用再移到按鈕。
            if (event.key === 'Enter' && !event.ctrlKey && !event.metaKey && (values.categoryId || values.uncategorized)) {
              event.preventDefault();
              onSubmit();
            } else if (event.key === 'ArrowDown' && !open) {
              event.preventDefault();
              setOpen(true);
            }
          }}
        >
          {category && <CategoryIcon size="sm" name={category.name} parent={parentOf(category.parentId)} color={category.color} kind={category.type as 'expense' | 'income'} className="-my-1 size-7" />}
          <span id="transaction-category-name" className={cn('min-w-0 flex-1 truncate', !category && 'text-text2')}>
            {category?.name ?? (values.uncategorized ? t('features.common.uncategorized') : t('ui.add.needCategory'))}
          </span>
          <ChevronDown aria-hidden="true" className="size-[1.125rem] shrink-0 text-text2" />
        </button>
        {!form.edit && choices.length > 0 && (
          <div role="group" aria-label={t('ui.add.suggested')} className="flex flex-wrap gap-1.5">
            {choices.map(({ id, percent }, index) => {
              const item = data.categories.find((entry) => entry.id === id);
              return item && (
                <button
                  key={id} type="button" tabIndex={-1} aria-pressed={values.categoryId === id} className="txf-quick"
                  title={percent === undefined ? undefined : `${parentOf(item.parentId) ?? ''} › ${item.name}（${percent}%）`}
                  onClick={() => pick(id)}
                >
                  <kbd aria-hidden="true">{index + 1}</kbd>{item.name}
                </button>
              );
            })}
          </div>
        )}
      </div>
      <span id="transaction-category-keys" className="sr-only">{t('ui.add.quickKeys')}</span>
      <FieldErrorText form={form} fields={['category']} className="mt-1.5" />
      {open && (
        <div className="mt-2 max-h-80 overflow-y-auto rounded-control border border-line bg-surface p-3" onKeyDown={(event) => {
          if (event.key !== 'Escape' || event.defaultPrevented) return;
          event.stopPropagation();
          setOpen(false);
          control.current?.focus();
        }}>
          <CategoryPicker autoFocus type={values.type} categories={data.categories} shops={form.shops} selected={values.categoryId} onPick={pick} />
        </div>
      )}
    </div>
  );
}

/** 平板與電腦：560 寬的對話框，從上到下用 Tab 走一遍就填完。 */
export function WideLayout({ form, save, amountBox, title }: {
  form: TransactionFormModel; save: SaveModel; amountBox: RefObject<AmountHandle | null>; title: string;
}) {
  const { t } = useT();
  const accounts = useAccountOptions(form);
  const { values, result, error } = form;
  const formula = hasOperator(values.amount);
  // 系統原生的選單與日期按 Enter 不會送出表單。
  const enterToSave = (event: React.KeyboardEvent) => {
    if (event.key !== 'Enter' || event.ctrlKey || event.metaKey || event.nativeEvent.isComposing) return;
    event.preventDefault();
    save.save();
  };

  return (
    <div className="txf-wide">
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 pe-10">
        <div className="min-w-0"><h2 aria-hidden="true" className="type-section">{title}</h2><ToLedger form={form} /></div>
        <TypeSwitch form={form} />
      </div>
      <Notices form={form} save={save} />

      <div>
        <label htmlFor="transaction-amount" className="mb-1.5 block text-sm leading-5 font-semibold">{t('ui.add.amount')}</label>
        <div className="flex items-stretch gap-2">
          <CurrencyChip form={form} className="order-first" />
          <div className={cn('txf-wide-amount', error?.field === 'amount' && 'border-danger')}>
            <AmountInput
              ref={amountBox} id="transaction-amount" inputMode="decimal" enterKeyHint="done" value={values.amount} onChange={form.setAmount}
              className={values.amount.length > 14 ? 'txf-long' : undefined}
              aria-invalid={error?.field === 'amount' || undefined}
              aria-describedby={error?.field === 'amount' ? 'transaction-error-amount' : 'transaction-amount-hint'}
            />
            {formula
              ? <output htmlFor="transaction-amount" className="type-amount-mid shrink-0 text-text">{result.rounded ? '≈' : '='} {result.status === 'ok' ? formatAmount(result.text) : '0'}</output>
              : (
                // 放在框裡，開始打字時對話框的高度才不會變。
                <span id="transaction-amount-hint" className="type-sub shrink-0 text-text2">
                  {values.amount ? form.amount >= 100_000 && formatShort(form.amount) : t('ui.add.amountHint')}
                </span>
              )}
          </div>
        </div>
        <FieldErrorText form={form} fields={['amount']} className="mt-1.5" />
      </div>
      <ExchangeLine form={form} />

      {/* 轉帳先選兩個帳戶，金額打完按 Tab 就到。 */}
      {form.transfer && <TransferFields form={form} onKeyDown={enterToSave} />}
      <Field
        id="transaction-note" label={t('ui.add.note')} maxLength={TRANSACTION_NOTE_MAX_LENGTH} autoComplete="off"
        value={values.note} onChange={(event) => form.setNote(event.target.value)}
      />
      {form.transfer ? (
        <Field
          id="transaction-date" type="date" label={t('features.common.date')} value={values.date} onKeyDown={enterToSave}
          onChange={(event) => form.setDate(event.target.value)} error={error?.field === 'date' ? error.message : undefined}
        />
      ) : (
        <>
          <CategoryField form={form} onSubmit={() => save.save()} />
          <div className="grid gap-4 tablet:grid-cols-2">
            <SelectField
              id="transaction-account" label={t('features.common.account')} value={values.accountId} onKeyDown={enterToSave}
              onChange={(event) => form.pickAccount(event.target.value)} options={[{ value: '', label: t('ui.add.noAccount') }, ...accounts]}
            />
            <Field
              id="transaction-date" type="date" label={t('features.common.date')} value={values.date} onKeyDown={enterToSave}
              onChange={(event) => form.setDate(event.target.value)} error={error?.field === 'date' ? error.message : undefined}
            />
          </div>
          <Extras form={form} wide />
        </>
      )}

      <div className="txf-wide-foot">
        <FieldErrorText form={form} fields={form.customCurrency ? ['form'] : ['form', 'currency']} className="basis-full" />
        {!form.edit && (
          <Button type="button" variant="ghost" aria-keyshortcuts="Control+Enter Meta+Enter" className="-ms-3 me-auto px-3" disabled={save.saving} onClick={() => save.save(true)}>
            {t('ui.add.saveNext')}<kbd aria-hidden="true" className="txf-kbd">Ctrl ↵</kbd>
          </Button>
        )}
        <Button type="button" variant="outline" className="ms-auto" disabled={save.saving} onClick={save.close}>{t('common.cancel')}</Button>
        <Button type="submit" loading={save.saving} done={save.done} className="min-w-28">
          <span>{t(form.edit ? 'ui.add.saveEdit' : 'ui.add.save')}</span><CornerDownLeft aria-hidden="true" className="size-4 opacity-70" />
        </Button>
      </div>
    </div>
  );
}
