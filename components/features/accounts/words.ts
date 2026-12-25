'use client';

import { useCallback } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { ApiResponseError, isNetworkError } from '@/lib/clientApi';
import { useHideAmounts } from '@/lib/displayPreferences';
import { formatMoney } from '@/lib/money';
import { kindOf, type Account } from './model';
import { NotSent } from './save';

export function useWords() {
  const { t } = useT();
  const [hidden] = useHideAmounts();
  /** 句子裡的金額，會跟著「隱藏金額」。單獨顯示的金額用 <Money>。 */
  const say = useCallback((value: number, currency = 'TWD') => (hidden ? '•••••' : formatMoney(value, { currency })), [hidden]);
  const kindName = useCallback((category: Account['category']) => t(`features.accounts.typeLabels.${kindOf(category).id}`), [t]);
  /** 沒有存成功的原因。伺服器的說明是中文，直接給人看。 */
  const reason = useCallback((error: unknown) => {
    if (error instanceof NotSent) return t('ui.accounts.save.offline');
    if (isNetworkError(error)) return t('ui.tx.noConnection');
    if (error instanceof ApiResponseError && error.status < 500) return error.message;
    return t('ui.accounts.save.failed');
  }, [t]);
  return { t, hidden, say, kindName, reason };
}
