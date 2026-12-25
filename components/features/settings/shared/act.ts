'use client';

import { useCallback, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { apiFetch, ApiResponseError, isNetworkError, isUncertain, TIMEOUT_MS } from '@/lib/clientApi';
import { ReauthNeeded } from '@/lib/reauthClient';

/** 設定區的寫入。太久沒有回應就當成沒收到回應，按鈕才不會一直轉。 */
export async function send(method: 'POST' | 'PUT' | 'PATCH' | 'DELETE', url: string, body?: unknown): Promise<any> {
  const wait = new AbortController(), timer = setTimeout(() => wait.abort(), TIMEOUT_MS);
  try {
    return await apiFetch(url, {
      method, signal: wait.signal, headers: { 'Content-Type': 'application/json' }, body: body === undefined ? undefined : JSON.stringify(body),
    });
  } catch (error) {
    throw wait.signal.aborted ? new TypeError('伺服器沒有回應') : error;
  } finally {
    clearTimeout(timer);
  }
}

/** 文字，或是要先確認身分。 */
export type ActError = string | ReauthNeeded | null;

/**
 * 按一下就做的事：做的時候擋住重複按，失敗時分清楚是「沒有改」還是「不確定有沒有改」。
 * 不確定時會呼叫 onUnsure，讓畫面重新讀取現在的樣子。
 */
export function useAct(onUnsure?: () => void) {
  const { t } = useT();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<ActError>(null);
  const running = useRef(false);

  const run = useCallback(async (work: () => Promise<unknown>, unsureText?: string): Promise<boolean> => {
    if (running.current) return false;
    running.current = true;
    const offline = navigator.onLine === false;
    setBusy(true);
    setError(null);
    try {
      await work();
      return true;
    } catch (reason) {
      if (reason instanceof ReauthNeeded) setError(reason);
      else if (offline && isNetworkError(reason)) setError(t('ui.settings.offline'));
      else if (isUncertain(reason)) { setError(unsureText ?? t('ui.settings.unsure')); onUnsure?.(); }
      // 自己丟出來的錯誤才有給人看的中文，瀏覽器的英文訊息不顯示。
      else setError((reason instanceof ApiResponseError || (reason instanceof Error && /[^\x00-\x7f]/.test(reason.message))) ? (reason as Error).message : t('ui.settings.failed'));
      return false;
    } finally {
      running.current = false;
      setBusy(false);
    }
  }, [t, onUnsure]);

  return { busy, error, run, clear: useCallback(() => setError(null), []) };
}
