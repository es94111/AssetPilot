'use client';

import { useEffect, useState } from 'react';

/** 有一項特別慢的時候，最多等這麼久，其他的先給人看。 */
const LONGEST_MS = 2_500;

/**
 * 第一次讀取時先留在灰塊，幾項都到了再一起換成內容，畫面才不會一塊一塊往下推。
 * 放開之後就不會再回到灰塊，重新讀取時照樣看得到舊的內容。
 */
export function useHold(waiting: boolean): boolean {
  const [open, setOpen] = useState(!waiting);
  useEffect(() => {
    if (open) return;
    if (!waiting) { setOpen(true); return; }
    const timer = window.setTimeout(() => setOpen(true), LONGEST_MS);
    return () => window.clearTimeout(timer);
  }, [open, waiting]);
  return waiting && !open;
}
