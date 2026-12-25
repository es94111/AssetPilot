'use client';

import { useCallback, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { ApiResponseError, isNetworkError } from '@/lib/clientApi';
import { isUnsure } from '@/lib/saveOnce';

/** 送出中擋住重複按，失敗時說清楚是「沒存」還是「不確定」。 */
export function useSubmit() {
  const { t } = useT();
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState('');
  const running = useRef(false);
  const unsure = useRef(false);

  const run = useCallback(async (work: () => Promise<unknown>): Promise<boolean> => {
    if (running.current) return false;
    running.current = true;
    // 送出以前就沒有連線，而且之前也沒有送出過，才確定沒有存。
    const never = navigator.onLine === false && !unsure.current;
    setBusy(true);
    setFailure('');
    try {
      await work();
      unsure.current = false;
      return true;
    } catch (error) {
      if (never && isNetworkError(error)) setFailure(t('ui.plan.offline'));
      else if (isUnsure(error)) {
        unsure.current = true;
        setFailure(t('ui.plan.unsure'));
      } else setFailure(error instanceof ApiResponseError || error instanceof Error ? error.message : String(error));
      return false;
    } finally {
      running.current = false;
      setBusy(false);
    }
  }, [t]);

  return { busy, failure, run, clear: useCallback(() => setFailure(''), []) };
}
