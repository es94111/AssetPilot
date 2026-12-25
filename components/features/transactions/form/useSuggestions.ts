import { useEffect, useRef, useState } from 'react';
import { apiGet } from '@/lib/clientApi';

export interface Suggestion {
  categoryId: string;
  categoryName: string;
  parentName: string | null;
  confidence: number;
  matchedCount: number;
}

const NONE: Suggestion[] = [];

/** 店名打兩個字後的分類建議。只是提示，使用者選了才算數。 */
export function useSuggestions({ note, type, enabled }: { note: string; type: string; enabled: boolean }): Suggestion[] {
  const [found, setFound] = useState<Suggestion[]>(NONE);
  const request = useRef(0);
  const text = note.trim();
  const active = enabled && type !== 'transfer' && text.length >= 2;

  useEffect(() => {
    // 用序號認領回應，快速輸入時舊的結果不會蓋掉新的。
    const current = ++request.current;
    if (!active) {
      setFound(NONE);
      return;
    }
    const timer = setTimeout(() => {
      apiGet(`/api/transactions/suggestions?${new URLSearchParams({ type, note: text })}`)
        .then((reply) => { if (current === request.current) setFound(Array.isArray(reply?.suggestions) ? reply.suggestions.slice(0, 3) : NONE); })
        .catch(() => { if (current === request.current) setFound(NONE); });
    }, 250);
    return () => clearTimeout(timer);
  }, [active, type, text]);

  useEffect(() => () => { request.current += 1; }, []);
  return active ? found : NONE;
}
