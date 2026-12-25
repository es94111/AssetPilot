import { useCallback, useEffect, useState, useSyncExternalStore } from 'react';
import { loadReference, rememberedReference, watchReference } from '@/lib/referenceData';

/** 記憶體裡的帳戶、分類、標籤，更新時跟著換。還沒讀到是 null；要讀取用 loadReference。 */
export function useReferenceData(key: string) {
  return useSyncExternalStore(watchReference, useCallback(() => rememberedReference(key), [key]), () => null);
}

/** 讀取並看著那一份。failed 是讀不到而且手上也沒有，表單要擋住存檔，並給「再試一次」。 */
export function useReferenceLoad(key: string) {
  const reference = useReferenceData(key);
  const [failed, setFailed] = useState(false);
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    if (!key) return;
    let active = true;
    setFailed(false);
    loadReference(key).catch(() => { if (active) setFailed(true); });
    return () => { active = false; };
  }, [key, attempt]);
  return { reference, failed: failed && !reference, retry: useCallback(() => setAttempt((value) => value + 1), []) };
}
