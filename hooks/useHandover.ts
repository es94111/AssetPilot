'use client';

import { useEffect, useState } from 'react';

/** 和灰塊出現的時間相同：這段時間內讀完就直接換成新的，不會先閃一片空白。 */
const HOLD_MS = 300;

/**
 * 換月份時先留著上一份，淡到一半；300 毫秒還沒讀到才換成灰塊。
 * 讀取失敗時不留，舊的內容不是他要看的那個月。stale 時要加 inert，不能按到上一個月的內容。
 */
export function useHandover<T>(data: T | null, failed: boolean): { shown: T | null; stale: boolean } {
  const [kept, setKept] = useState(data);
  if (data !== null && data !== kept) setKept(data);
  const waiting = data === null && !failed;
  const [late, setLate] = useState(false);
  useEffect(() => {
    if (!waiting) return;
    const timer = setTimeout(() => setLate(true), HOLD_MS);
    return () => { clearTimeout(timer); setLate(false); };
  }, [waiting]);
  const stale = waiting && !late && kept !== null;
  return { shown: stale ? kept : data, stale };
}
