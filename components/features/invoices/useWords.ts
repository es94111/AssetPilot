'use client';

import { useCallback } from 'react';
import { ApiResponseError, isNetworkError } from '@/lib/clientApi';
import { useWords as useAccountWords } from '../accounts/words';
import { NotSent } from '../accounts/save';
import { periodParts } from './model';

export function useWords() {
  const { t, say, hidden } = useAccountWords();
  /** 「115 年 11–12 月」。 */
  const periodName = useCallback((period: string) => t('ui.invoices.period', periodParts(period)), [t]);
  /** 沒有成功的原因。伺服器的說明是中文，直接給人看。 */
  const reason = useCallback((error: unknown) => {
    if (error instanceof NotSent) return t('ui.invoices.offline');
    if (isNetworkError(error)) return t('ui.tx.noConnection');
    if (error instanceof ApiResponseError && error.status < 500) return error.message;
    return t('ui.invoices.serverFailed');
  }, [t]);
  return { t, say, hidden, periodName, reason };
}
