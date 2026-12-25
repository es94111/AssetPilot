'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { useHideAmounts } from '@/lib/displayPreferences';
import { formatMoney } from '@/lib/money';
import { ConflictDialog, type ConflictRow } from './ConflictDialog';
import type { TransactionFormModel } from './useTransactionForm';

/** 編輯的這一筆，別的地方剛改過：並排寫出帳上現在的內容和你改的，由使用者選一個。關掉就回到表單，什麼都不存。 */
export function EditConflict({ form, latest, onLatest, onMine, onClose }: {
  form: TransactionFormModel; latest: Record<string, any>; onLatest: () => void; onMine: () => void; onClose: () => void;
}) {
  const { t } = useT();
  const [hidden] = useHideAmounts();
  const { values, data } = form;
  const money = (amount: number, currency: string) => (hidden ? '•••••' : formatMoney(amount, { currency, symbol: true }));
  const nameOf = (list: { id: string; name: string }[], id?: string | null) => (id ? list.find((item) => item.id === id)?.name ?? '？' : '');
  const typeName = (type: string) => t(`features.transactions.typeLabels.${type}`);
  const tagNames = (tagIds: string[]) => data.tags.filter((tag) => tagIds.includes(tag.id)).map((tag) => tag.name).join('、');
  const yes = (on: boolean) => (on ? t('features.common.excludeFromStats') : '');
  const foreign = values.currency !== 'TWD' || latest.currency !== 'TWD';

  const amounts = [Number(latest.originalAmount ?? latest.amount), form.amount];
  const rows: ConflictRow[] = [
    [t('ui.add.amount'), money(amounts[0], latest.currency), money(amounts[1], values.currency), true],
    [t('features.common.type'), typeName(latest.type), typeName(values.type)],
    [t('features.recurring.category'), nameOf(data.categories, latest.categoryId), nameOf(data.categories, values.categoryId)],
    [t('features.common.account'), nameOf(data.accounts, latest.accountId), nameOf(data.accounts, values.accountId)],
    [t('features.common.date'), latest.date, values.date],
    [t('ui.add.note'), latest.note ?? '', values.note],
    [t('ui.add.tags'), tagNames((latest.tags ?? []).map((tag: { id: string }) => tag.id)), tagNames(values.tagIds)],
    [t('ui.add.more'), yes(!!latest.excludeFromStats), yes(values.excludeFromStats)],
    ...(foreign ? [
      [t('features.transactions.fxRateLabel', { currency: values.currency }), String(Number(latest.fxRate) || ''), String(Number(values.fxRate) || '')],
      [t('features.recurring.fxFeeLabel'), money(Number(latest.fxFee) || 0, 'TWD'), money(Number(values.fxFee) || 0, 'TWD')],
    ] satisfies ConflictRow[] : []),
  ];

  return <ConflictDialog rows={rows} onLatest={onLatest} onMine={onMine} onClose={onClose} />;
}
