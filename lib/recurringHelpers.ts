// lib/recurringHelpers.ts — 固定收支處理邏輯
import Decimal from 'decimal.js';
import { getDB, queryOne, queryAll, saveDB } from './db';
import { normalizeCurrency } from './accountHelpers';
import { insertFeeTransaction } from './overseasFee';
import { isDisabledCreditCard } from './transactionWriteCore';
import { uid } from './userDefaults';
import * as userTime from './userTime';
import { getNextRecurringDate, rescheduleLastGenerated, skipPeriodsBefore } from './recurringSchedule';

export { getNextRecurringDate } from './recurringSchedule';

/** 已經入帳的最後一期，沒有入帳過是空字串。 */
export function getLastPostedPeriod(userId: string, recurringId: string): string {
  return String(queryOne(
    `SELECT COALESCE(MAX(scheduled_date), '') AS last FROM transactions
      WHERE user_id = ? AND source_recurring_id = ? AND is_fx_fee = 0`,
    [userId, recurringId]
  )?.last || '');
}

/** 已經入帳到哪一期。舊版在修改起始日時會清空 last_generated，改用已經入帳的期數，才不會再入帳一次。 */
function getProgress(r: Record<string, unknown>, userId: string): string | null {
  return (r.last_generated as string | null)
    || rescheduleLastGenerated(getLastPostedPeriod(userId, r.id as string), r.frequency as string, String(r.start_date || ''));
}

/** 恢復暫停的固定收支時的 last_generated，暫停期間不補記，今天這一期照常。 */
export function resumeRecurring(r: Record<string, unknown>, userId: string, today: string): string | null {
  const next = (period: string) => getNextRecurringDate(period, r.frequency as string, String(r.start_date || ''));
  const progress = getProgress(r, userId);
  return skipPeriodsBefore(today, progress, progress ? next(progress) : (r.start_date as string), next);
}

export function processOneRecurring(
  r: Record<string, unknown>,
  userId: string,
  userTimezone: string
): number {
  const db = getDB();
  if (r.category_id) {
    const cat = queryOne('SELECT id FROM categories WHERE id = ? AND user_id = ?', [r.category_id as string, userId]);
    if (!cat) {
      db.run('UPDATE recurring SET needs_attention = 1, updated_at = ? WHERE id = ?', [Date.now(), r.id as string]);
      return 0;
    }
  }
  if (r.account_id) {
    const acct = queryOne('SELECT id FROM accounts WHERE id = ? AND user_id = ?', [r.account_id as string, userId]);
    if (!acct || (r.type === 'expense' && isDisabledCreditCard(userId, r.account_id as string))) {
      db.run('UPDATE recurring SET needs_attention = 1, updated_at = ? WHERE id = ?', [Date.now(), r.id as string]);
      saveDB();
      return 0;
    }
  }

  const todayS = userTime.todayInUserTz(userTimezone || 'Asia/Taipei');
  const startDate = String(r.start_date || '');
  let lastGenerated = getProgress(r, userId);
  let scheduledDate: string | null = lastGenerated
    ? getNextRecurringDate(lastGenerated, r.frequency as string, startDate)
    : r.start_date as string;
  let count = 0;

  while (scheduledDate && scheduledDate <= todayS) {
    const now = Date.now();
    const rCurrency = normalizeCurrency(r.currency as string || 'TWD');
    const rFxRate = String(r.fx_rate || '1');  // decimal 字符串
    
    // 使用 Decimal.js 精確計算原幣數額（統一縣幣単位）
    let rOriginalAmount: number;
    if (rCurrency === 'TWD') {
      rOriginalAmount = r.amount as number;
    } else {
      const fxRateDecimal = new Decimal(rFxRate);
      const twdAmountDecimal = new Decimal(r.amount as number);
      rOriginalAmount = twdAmountDecimal.dividedBy(fxRateDecimal).toDecimalPlaces(2, Decimal.ROUND_HALF_UP).toNumber();
    }
    // 海外手續費（固定收支設定值）另存為獨立交易；原交易 twd_amount 不含手續費。
    const rFxFee = Math.max(0, Math.round(Number(r.fx_fee) || 0));
    const twdAmount = Number(r.amount) || 0;
    const rExcludeFromStats = r.exclude_from_stats ? 1 : 0;
    const mainId = uid();

    try {
      db.run(
        `INSERT INTO transactions
         (id, user_id, type, amount, original_amount, currency, fx_rate, fx_fee, twd_amount,
          date, category_id, account_id, note, exclude_from_stats, linked_id,
          source_recurring_id, scheduled_date, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        [
          mainId, userId, r.type as string,
          twdAmount, rOriginalAmount as number, rCurrency, rFxRate, 0, twdAmount,
          scheduledDate, (r.category_id as string) || null, (r.account_id as string) || null,
          (String(r.note || '')) + ' (自動)', rExcludeFromStats, '',
          r.id as string, scheduledDate,
          now, now,
        ]
      );
      // 外幣信用卡「支出」：另存一筆手續費獨立交易並與主交易雙向 linked。
      if (r.type === 'expense' && rFxFee > 0) {
        const feeId = insertFeeTransaction(db, {
          userId, mainId, feeAmount: rFxFee, date: scheduledDate,
          categoryId: (r.category_id as string) || null,
          accountId: (r.account_id as string) || null,
          excludeFromStats: rExcludeFromStats,
          sourceRecurringId: r.id as string, scheduledDate,
          note: (String(r.note || '')) + ' 國外刷卡手續費 (自動)',
        });
        db.run('UPDATE transactions SET linked_id = ? WHERE id = ?', [feeId, mainId]);
      }
      db.run(
        'UPDATE recurring SET last_generated = ?, updated_at = ? WHERE id = ? AND (last_generated IS NULL OR last_generated < ?)',
        [scheduledDate, now, r.id as string, scheduledDate]
      );
      count++;
    } catch (e) {
      if (/UNIQUE constraint failed/i.test(String((e as Error)?.message || e))) {
        db.run(
          'UPDATE recurring SET last_generated = ?, updated_at = ? WHERE id = ? AND (last_generated IS NULL OR last_generated < ?)',
          [scheduledDate, now, r.id as string, scheduledDate]
        );
      } else {
        console.error('[004-recurring] INSERT failed for', r.id, scheduledDate, e);
        throw e;
      }
    }

    lastGenerated = scheduledDate;
    scheduledDate = getNextRecurringDate(lastGenerated, r.frequency as string, startDate);
  }

  return count;
}

export interface RecurringOptions {
  maxSync?: number;
  userTimezone?: string;
}

export function processRecurringForUser(userId: string, opts: RecurringOptions = {}): number {
  const maxSync = opts.maxSync != null ? opts.maxSync : 30;
  let generated = 0;
  let bgScheduled = false;

  const userRow = opts.userTimezone ? null : queryOne('SELECT timezone FROM users WHERE id = ?', [userId]);
  const ledgerTimezone = userRow ? '' : String(queryOne('SELECT timezone FROM financial_ledgers WHERE data_owner_id = ?', [userId])?.timezone || '');
  const userTimezone = opts.userTimezone || (userRow && userRow.timezone as string) || ledgerTimezone || 'Asia/Taipei';

  const recs = queryAll(
    'SELECT * FROM recurring WHERE user_id = ? AND is_active = 1 AND needs_attention = 0',
    [userId]
  );

  for (const r of recs) {
    if (generated >= maxSync) {
      if (!bgScheduled) {
        bgScheduled = true;
        setImmediate(() => {
          try { processRecurringForUser(userId, { maxSync: Infinity, userTimezone }); }
          catch (e) { console.error('[004-recurring] bg resume failed for', userId, e); }
        });
      }
      break;
    }
    try {
      generated += processOneRecurring(r, userId, userTimezone);
    } catch (e) {
      console.error('[004-recurring] processOneRecurring failed for', r.id, e);
    }
  }

  if (generated > 0) saveDB();
  return generated;
}
