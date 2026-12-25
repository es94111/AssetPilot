'use client';

import { useCallback, useState } from 'react';
import { useHomeData } from '@/components/features/home/useHomeData';

/**
 * 會在這裡修改的設定。存好後先用伺服器回答的內容，等重讀回來再換掉，
 * 畫面才不會在「已存好」之後閃回舊的值，連續存兩次也不會帶到舊的版本。
 */
export function useFresh<T extends object>(url: string | null) {
  const loaded = useHomeData<T>(url);
  const [reply, setReply] = useState<{ at: number; data: Partial<T> } | null>(null);
  const apply = useCallback((data: Partial<T>) => setReply({ at: Date.now(), data }), []);
  // 送出以前就在路上的讀取，拿到的還是舊的。
  const data = loaded.data && reply && loaded.started < reply.at ? { ...loaded.data, ...reply.data } : loaded.data;
  return { ...loaded, data, apply };
}
