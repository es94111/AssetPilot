'use client';

import { useCallback, useEffect, useState } from 'react';
import type { Booked, BookedItems, Mark, Marks } from './gap';

/** lines：匯入前整理過列數的檔案，伺服器的第幾列對應原檔的第幾列。 */
export interface Progress { marks: Marks; /** 補記的在帳上是多少錢。 */ booked: BookedItems; done: boolean; lines: number[]; /** 從這裡打開去改的交易，回來時檢查改好了沒有。 */ visited: string[] }
const EMPTY: Progress = { marks: {}, booked: {}, done: false, lines: [], visited: [] };
/** 和伺服器列出的歷次紀錄一樣多，再舊的就清掉。 */
const KEEP = 60;
const keyOf = (ledgerId: string) => `assetpilot.reconcile-progress:${ledgerId}`;

function readAll(ledgerId: string): Record<string, Progress> {
  try {
    const saved = JSON.parse(window.localStorage.getItem(keyOf(ledgerId)) ?? '{}');
    return saved && typeof saved === 'object' && !Array.isArray(saved) ? saved : {};
  } catch {
    return {};
  }
}
export function saveProgress(ledgerId: string, sessionId: string, patch: Partial<Progress>): Progress {
  const { [sessionId]: before, ...others } = readAll(ledgerId);
  const next = { ...EMPTY, ...before, ...patch };
  try {
    window.localStorage.setItem(keyOf(ledgerId), JSON.stringify({ ...Object.fromEntries(Object.entries(others).slice(-KEEP)), [sessionId]: next }));
  } catch { /* 瀏覽器不給存時只在這次有效 */ }
  return next;
}
export const isFinished = (ledgerId: string, sessionId: string) => !!readAll(ledgerId)[sessionId]?.done;

/** 對帳處理到哪裡。伺服器只留比對結果，沒有「已處理」的欄位，所以記在這台裝置。 */
export function useMarks(ledgerId: string, sessionId: string) {
  const [progress, setProgress] = useState<Progress>(EMPTY);
  useEffect(() => { setProgress({ ...EMPTY, ...readAll(ledgerId)[sessionId] }); }, [ledgerId, sessionId]);
  const update = useCallback((change: (before: Progress) => Partial<Progress>) => {
    setProgress((before) => ({ ...before, ...change(before) }));
    const saved = { ...EMPTY, ...readAll(ledgerId)[sessionId] };
    saveProgress(ledgerId, sessionId, change(saved));
  }, [ledgerId, sessionId]);
  const setMark = useCallback((id: string, mark: Mark | null, money?: Booked) => update(({ marks: { [id]: _, ...rest }, booked: { [id]: __, ...others } }) => ({ marks: mark ? { ...rest, [id]: mark } : rest, booked: money ? { ...others, [id]: money } : others, done: false })), [update]);
  const setDone = useCallback((done: boolean) => update(() => ({ done })), [update]);
  const visit = useCallback((id: string) => update(({ visited }) => ({ visited: visited.includes(id) ? visited : [...visited, id] })), [update]);
  return { ...progress, setMark, setDone, visit };
}
