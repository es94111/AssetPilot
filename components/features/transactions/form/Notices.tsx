'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { useHideAmounts } from '@/lib/displayPreferences';
import { evaluateAmount, currencyDecimals } from '@/lib/amountExpression';
import { formatMoney } from '@/lib/money';
import { partsInTz } from '@/lib/userTime';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { addCalendarDays } from '@/lib/calendarDates';
import { useState } from 'react';
import { Notice } from './Fields';
import type { SaveModel } from './useSave';
import type { TransactionFormModel } from './useTransactionForm';

/** 「咖啡 120」，用來提醒上次沒存的是哪一筆。 */
function useDraftName(form: TransactionFormModel) {
  const { t } = useT();
  const [hidden] = useHideAmounts();
  const values = form.draft?.values;
  if (!values) return '';
  const name = form.data.categories.find((category) => category.id === values.categoryId)?.name || values.note.trim()
    || t(values.type === 'transfer' ? 'features.transactions.transfer' : `features.transactions.typeLabels.${values.type}`);
  const result = evaluateAmount(values.amount, currencyDecimals(values.currency));
  const amount = result.status !== 'ok' ? '' : hidden ? '•••••' : formatMoney(result.text, { currency: values.type === 'transfer' ? 'TWD' : values.currency });
  return `${name} ${amount}`.trim();
}

export function Notices({ form, save }: { form: TransactionFormModel; save: SaveModel }) {
  const { t } = useT();
  const { timezone } = useActiveLedger();
  const [smallHours] = useState(() => partsInTz(timezone).hour < 4);
  const draftName = useDraftName(form);
  const { tally } = save;
  const yesterday = addCalendarDays(form.today, -1);
  const link = (label: string, onClick: () => void) => <button type="button" className="txf-link" onClick={onClick}>{label}</button>;

  return (
    <>
      {tally && (
        <Notice action={tally.undo && link(t('ui.app.undo'), tally.undo)}>
          {[tally.message, (tally.count > 1 || !tally.message) && t('ui.add.tally', { count: tally.count })].filter(Boolean).join('・')}
        </Notice>
      )}
      {form.draft && !tally && !form.values.amount && (
        <Notice action={<>{link(t('ui.add.resume'), save.resume)}{link(t('ui.add.restart'), form.forgetDraft)}</>}>
          {t('ui.add.last', { item: draftName })}
        </Notice>
      )}
      {form.status === 'failed' && <Notice tone="warn" action={link(t('ui.app.retry'), form.retry)}>{t('ui.add.loadFailed')}</Notice>}
      {/* 半夜記的多半是前一天的花費。 */}
      {!form.edit && smallHours && yesterday && form.values.date === form.today && (
        <Notice action={link(t('ui.add.yesterday'), () => form.setDate(yesterday))}>{t('ui.add.midnight')}</Notice>
      )}
    </>
  );
}
