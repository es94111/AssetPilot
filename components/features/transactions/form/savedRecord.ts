import { ApiResponseError, apiFetch } from '@/lib/clientApi';
import { formatMoney } from '@/lib/money';
import { fetchTodayExpense } from './useFormData';
import type { SavedRecord } from './types';

/** 合計晚一點才到時不等它，先告訴使用者已經記好。 */
const TOTAL_WAIT_MS = 1200;

/** 「咖啡 120」；不是今天的加上日期，記錯日子時看得出來。 */
export function describeRecord(record: SavedRecord, { today, hidden }: { today: string; hidden: boolean }) {
  const [, month, day] = record.date.split('-').map(Number);
  const amount = hidden ? '•••••' : formatMoney(record.amount, { currency: record.currency });
  return `${record.title} ${amount}${record.date === today ? '' : `（${month}/${day}）`}`;
}

/** 今天的支出合計。不是今天的支出、或等太久時是 null。 */
export function todayTotal(record: SavedRecord, today: string): Promise<number | null> {
  if (!record.counted || record.date !== today) return Promise.resolve(null);
  return Promise.race([
    fetchTodayExpense(today),
    new Promise<null>((resolve) => { setTimeout(() => resolve(null), TOTAL_WAIT_MS); }),
  ]);
}

export type UndoResult = 'done' | 'gone' | 'failed';

/** 刪掉剛記的那一筆。伺服器確認刪除才算成功；後來又被改過的不刪。 */
export async function undoRecord(record: SavedRecord): Promise<UndoResult> {
  try {
    await apiFetch(`/api/transactions/${record.id}`, {
      method: 'DELETE',
      // 就算已經換到別的帳本，也只刪原本那一本的。
      headers: { 'Content-Type': 'application/json', 'x-ledger-id': record.ledgerId },
      body: JSON.stringify(record.updatedAt ? { expectedUpdatedAt: record.updatedAt } : {}),
    });
    return 'done';
  } catch (error) {
    return error instanceof ApiResponseError && error.status === 404 ? 'gone' : 'failed';
  }
}
