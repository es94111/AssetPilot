import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useReferenceData } from '@/hooks/useReferenceData';
import { apiGet } from '@/lib/clientApi';
import { addCalendarDays } from '@/lib/calendarDates';
import { buildHabits, HABIT_DAYS, loadHabits, saveHabits, type Habits } from '@/lib/quickCategories';
import { loadReference, referenceKey, rememberedReference, type ReferenceData } from '@/lib/referenceData';
import { todayInUserTz } from '@/lib/userTime';
import type { FormAccount, FormCategory, FormTag } from './types';

const DEFAULT_CURRENCIES = ['TWD', 'USD', 'JPY', 'EUR', 'CNY', 'HKD', 'GBP', 'AUD', 'CAD', 'SGD'];
const HABITS_FRESH_MS = 10 * 60 * 1000;

export interface FormData {
  accounts: FormAccount[];
  categories: FormCategory[];
  tags: FormTag[];
  currencies: string[];
  defaultCurrency: string;
}

const EMPTY: FormData = { accounts: [], categories: [], tags: [], currencies: DEFAULT_CURRENCIES, defaultCurrency: 'TWD' };

type Pinned = { defaultCurrency?: string; pinnedCurrencies?: string[] };

/** 常用幣別，上次讀到的先用。帳戶、分類、標籤和清單共用，在 lib/referenceData.ts。 */
let pinnedMemory: { key: string; pinned: Pinned } | null = null;
let habitsMemory: { key: string; at: number; habits: Habits; shops: Map<string, string> } | null = null;

async function loadPinned(key: string) {
  const pinned = await apiGet('/api/user/settings/pinned-currencies').catch(() => null);
  if (pinned || pinnedMemory?.key !== key) pinnedMemory = { key, pinned: pinned ?? {} };
  return pinnedMemory!;
}

function combine({ accounts, categories, tags }: ReferenceData, pinned: Pinned): FormData {
  const defaultCurrency = String(pinned.defaultCurrency || 'TWD').toUpperCase();
  const used = (accounts as FormAccount[]).map((account) => String(account.currency || 'TWD').toUpperCase());
  return {
    accounts, categories, defaultCurrency, tags: tags ?? [],
    currencies: [...new Set([defaultCurrency, 'TWD', ...(pinned.pinnedCurrencies ?? []), ...used, ...DEFAULT_CURRENCIES])],
  };
}

/** 還沒打開就先讀好：打開時馬上能選，之後斷線也還選得到帳戶與分類。 */
export function usePreparedFormData(userId: string | null, ledgerId: string) {
  const key = referenceKey(userId, ledgerId);
  useEffect(() => {
    if (!key) return;
    if (!rememberedReference(key)) loadReference(key).catch(() => {}); // 打開時會再讀一次
    if (pinnedMemory?.key !== key) void loadPinned(key);
  }, [key]);
}

/** 帳戶、分類、標籤與幣別。讀取時就能先打金額，不擋輸入。 */
export function useFormData(userId: string | null, ledgerId: string) {
  const key = referenceKey(userId, ledgerId);
  const reference = useReferenceData(key);
  const [settings, setSettings] = useState(pinnedMemory);
  const [failed, setFailed] = useState(false);
  const [attempt, setAttempt] = useState(0);
  const pending = useRef<Promise<void>>(Promise.resolve());

  useEffect(() => {
    if (!key) return;
    let active = true;
    setFailed(false);
    pending.current = Promise.all([
      loadReference(key),
      loadPinned(key).then((next) => { if (active) setSettings(next); }),
    ]).then(() => {}, () => { if (active) setFailed(true); });
    return () => { active = false; };
  }, [key, attempt]);

  const pinned = settings && settings.key === key ? settings.pinned : null;
  const known = useMemo(() => (reference && pinned ? combine(reference, pinned) : null), [reference, pinned]);
  return {
    data: known ?? EMPTY,
    status: known ? 'ready' as const : failed ? 'failed' as const : 'loading' as const,
    retry: useCallback(() => setAttempt((value) => value + 1), []),
    settled: useCallback(() => pending.current, []),
  };
}

/**
 * 這位使用者平常怎麼記帳。先用上次整理好的，讀到新的留到下次開啟才換，位置不會在眼前跳動；
 * 這個瀏覽器還沒有整理過時才直接換上。
 */
export function useHabits(userId: string | null, ledgerId: string, timezone: string, enabled: boolean) {
  const key = userId && ledgerId ? `${userId}|${ledgerId}` : '';
  const [habits, setHabits] = useState<Habits | null>(null);
  const [shops, setShops] = useState<Map<string, string>>(new Map());
  // 編輯時不讀新的，帳戶的順序仍然照上次整理好的，和新增時一樣。
  const saved = useMemo(() => (key ? loadHabits(userId!, ledgerId)?.accountUses : undefined), [key, userId, ledgerId]);

  useEffect(() => {
    if (!key || !timezone || !enabled) return;
    let active = true;
    const [user, ledger] = [userId!, ledgerId];
    const saved = loadHabits(user, ledger);
    const recent = habitsMemory?.key === key ? habitsMemory : null;
    setHabits(recent?.habits ?? saved);
    if (recent) setShops(recent.shops);
    if (recent && Date.now() - recent.at < HABITS_FRESH_MS) return;
    const today = todayInUserTz(timezone);
    const from = addCalendarDays(today, -HABIT_DAYS) ?? today;
    apiGet(`/api/transactions?dateFrom=${from}&limit=500`).then((reply) => {
      const rows = reply.items ?? reply.data ?? [];
      const next = buildHabits(rows, today, timezone, saved);
      const names = new Map<string, string>();
      for (const row of [...rows].reverse()) {
        const note = String(row.note ?? '').trim();
        if (note && row.categoryId && !row.isFxFee) names.set(note, row.categoryId);
      }
      habitsMemory = { key, at: Date.now(), habits: next, shops: names };
      saveHabits(user, ledger, next);
      if (!active) return;
      setShops(names);
      if (!saved && !recent) setHabits(next);
    }).catch(() => {
      // 沒有讀到就用預設的分類。
    });
    return () => { active = false; };
  }, [key, timezone, enabled, userId, ledgerId]);

  return { habits, shops, accountUses: habits?.accountUses ?? saved };
}

/** 今天算進統計的支出合計，讀不到時是 null。 */
export async function fetchTodayExpense(today: string): Promise<number | null> {
  try {
    const query = new URLSearchParams({ dateFrom: today, dateTo: today, type: 'expense', includedInStats: '1', summary: '1', limit: '1' });
    const total = Number((await apiGet(`/api/transactions?${query}`)).summary?.expense);
    return Number.isFinite(total) ? total : null;
  } catch {
    return null;
  }
}
