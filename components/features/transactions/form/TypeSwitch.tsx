'use client';

import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Segmented } from '@/components/ui/Segmented';
import { cn } from '@/lib/utils';
import type { FormType } from './types';
import type { TransactionFormModel } from './useTransactionForm';

/** 支出、收入、轉帳。已經記好的收支不能改成轉帳，所以編輯時沒有轉帳。 */
export function TypeSwitch({ form, className }: { form: TransactionFormModel; className?: string }) {
  const { t } = useT();
  const options: { value: FormType; label: string }[] = [
    { value: 'expense', label: t('features.transactions.typeLabels.expense') },
    { value: 'income', label: t('features.transactions.typeLabels.income') },
    ...(form.edit ? [] : [{ value: 'transfer' as const, label: t('features.transactions.transfer') }]),
  ];
  return <Segmented label={t('features.common.type')} value={form.values.type} onChange={form.setType} options={options} className={className} />;
}

/** 記到共用帳本時寫出是哪一本，才不會把自己的花費記到大家的帳上。個人帳本不寫。 */
export function ToLedger({ form, className }: { form: TransactionFormModel; className?: string }) {
  const { t } = useT();
  const { ledgers, activeId } = useActiveLedger();
  const ledger = ledgers.find(({ id }) => id === activeId);
  if (form.edit || !ledger?.isShared) return null;
  return <p className={cn('type-sub text-text2 [overflow-wrap:anywhere]', className)} data-testid="to-ledger">{t('ui.add.toLedger', { ledger: ledger.name })}</p>;
}
