'use client';

import { useCallback, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { apiFetch, isNetworkError, isUncertain, TIMEOUT_MS } from '@/lib/clientApi';
import { ReauthNeeded } from '@/lib/reauthClient';

type Method = 'POST' | 'PUT' | 'DELETE';

/** 送出一個後台操作。太久沒有回應當成沒收到；wait 是 0 時不計時，給照片壓縮這類本來就要做很久的。 */
export async function send(method: Method, url: string, body?: unknown, wait = TIMEOUT_MS): Promise<any> {
  const signal = wait ? AbortSignal.timeout(wait) : undefined;
  try {
    return await apiFetch(url, { method, signal, headers: { 'Content-Type': 'application/json' }, body: body === undefined ? undefined : JSON.stringify(body) });
  } catch (error) {
    throw signal?.aborted ? new TypeError('伺服器沒有回應') : error;
  }
}

/** 失敗的說明。沒收到回應時不能說沒有做，也不能說做好了。 */
export function useExplain() {
  const { t } = useT();
  return useCallback((error: unknown, online: boolean): string => {
    if (isNetworkError(error) && !online) return t('ui.admin.act.offline');
    if (isUncertain(error)) return t('ui.admin.act.unsure');
    return error instanceof Error ? error.message : String(error);
  }, [t]);
}

/**
 * 一次只送出一個操作。busy 是正在做的那一個的名稱，failure 是失敗的說明，ReauthNeeded 代表要先確認身分。
 * 不管成功或不確定，都要用 onSettled 重讀，畫面才會是伺服器真正的樣子。
 */
export function useAction(onSettled?: () => void) {
  const explain = useExplain();
  const [busy, setBusy] = useState('');
  const [failure, setFailure] = useState<{ name: string; text: string | ReauthNeeded } | null>(null);
  const running = useRef(false);

  const run = useCallback(async (name: string, work: () => Promise<unknown>): Promise<boolean> => {
    if (running.current) return false;
    running.current = true;
    const online = navigator.onLine !== false;
    setBusy(name);
    setFailure(null);
    try {
      await work();
      onSettled?.();
      return true;
    } catch (error) {
      setFailure({ name, text: error instanceof ReauthNeeded ? error : explain(error, online) });
      if (isUncertain(error) && online) onSettled?.();
      return false;
    } finally {
      running.current = false;
      setBusy('');
    }
  }, [explain, onSettled]);

  return { busy, failure, run, clear: useCallback(() => setFailure(null), []) };
}
