// @ts-nocheck
import { getDB, queryAll, queryOne, saveDB } from "./db";
import { uid } from "./userDefaults";
import { todayInUserTz } from "./userTime";
import { getStockSettings, calcStockFee } from "./stockHelpers";
import { fetchFirstStockClose, isValidStockHistoryDate } from "./stockHistory";
import { skipPeriodsBefore } from "./recurringSchedule";
import {
  calculateStockSharesForAmount,
  isValidStockShareQuantity,
  normalizeStockMarket,
} from "./stockMarket";
import { fetchUsStockCloseRange } from "./usStockFetch";

export interface StockRecurringResult {
  generated: number;
  skipped: number;
  postponed: number;
}

export interface StockRecurringOptions {
  userTimezone?: string;
}

/**
 * prev 那一期的下一期，看不懂的日期或週期回傳 null。日子以起始日為準，1/31 開始的計畫過了 2/28 之後是 3/31。
 * 改過起始日或週期時，prev 所在的那一天、那一週、那個月或那一年都算執行過，新的日子從下一期開始。
 */
export function getNextStockRecurringDate(
  prev: string,
  freq: string,
  startDate = "",
): string | null {
  const m = String(prev).match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!m) return null;
  const [year, month, day] = m.slice(1).map(Number);
  const anchored = isValidStockHistoryDate(startDate);
  // 舊版計畫的起始日可能看不懂，沿用上一期的日子。
  const [, anchorMonth, anchorDay] = anchored
    ? startDate.split("-").map(Number)
    : [year, month, day];
  // 短的月份改用最後一天，2/29 在平年是 2/28。
  const fit = (y: number, mo: number) =>
    isoDate(y, mo, Math.min(anchorDay, new Date(Date.UTC(y, mo, 0)).getUTCDate()));
  let next: string;
  if (freq === "daily") {
    next = new Date(Date.UTC(year, month - 1, day + 1)).toISOString().slice(0, 10);
  } else if (freq === "weekly") {
    const fromMonday = (date: Date) => (date.getUTCDay() + 6) % 7;
    const last = new Date(Date.UTC(year, month - 1, day));
    const weekday = anchored ? fromMonday(new Date(`${startDate}T00:00:00Z`)) : fromMonday(last);
    last.setUTCDate(last.getUTCDate() - fromMonday(last) + 7 + weekday);
    next = last.toISOString().slice(0, 10);
  } else if (freq === "monthly") {
    next = month >= 12 ? fit(year + 1, 1) : fit(year, month + 1);
  } else if (freq === "yearly") {
    next = fit(year + 1, anchorMonth);
  } else {
    return null;
  }
  return anchored && next < startDate ? startDate : next;
}

// 舊版在修改起始日時會清空 last_generated，所以也要看已經入帳的最後一期。
export const LAST_PERIOD_SQL = `GREATEST(COALESCE(r.last_generated, ''), COALESCE((
    SELECT MAX(t.period_start_date) FROM stock_transactions t
     WHERE t.recurring_plan_id = r.id AND t.user_id = r.user_id), ''))`;
const PLANS_SQL = `SELECT r.*, ${LAST_PERIOD_SQL} AS last_period
  FROM stock_recurring r WHERE r.user_id = ? AND r.is_active = 1`;

/** 計畫的下一期，還沒處理過時是起始日。舊版的計畫把週期和起始日存在 freq 與 next_date。 */
function getScheduledDate(plan: Record<string, unknown>): string | null {
  const start = String(plan.start_date || plan.next_date || "");
  if (!plan.last_period) return start;
  return getNextStockRecurringDate(String(plan.last_period), String(plan.frequency || plan.freq || ""), start);
}

/** 恢復暫停的計畫時的 last_generated，暫停期間不補買，今天這一期照常。 */
export function resumeStockRecurring(planId: string, userId: string, today: string): string | null {
  const plan = queryOne(
    `SELECT r.*, ${LAST_PERIOD_SQL} AS last_period FROM stock_recurring r WHERE r.id = ? AND r.user_id = ?`,
    [planId, userId],
  );
  return skipPeriodsBefore(today, (plan.last_generated as string) || null, getScheduledDate(plan), (period) =>
    getScheduledDate({ ...plan, last_period: period }));
}

function getDueStockRecurringPlans(userId: string, today: string) {
  return queryAll(PLANS_SQL, [userId]).filter((plan) => {
    const scheduledDate = getScheduledDate(plan);
    return Boolean(scheduledDate && scheduledDate <= today);
  });
}

export function getDueStockRecurringPlanIds(
  userId: string,
  userTimezone = "Asia/Taipei",
): string[] {
  return getDueStockRecurringPlans(userId, todayInUserTz(userTimezone || "Asia/Taipei"))
    .map((plan) => String(plan.id));
}

const twseHolidayCache = { set: null, timestamp: 0, lastFailedAt: 0 };
const TWSE_HOLIDAY_CACHE_TTL = 24 * 60 * 60 * 1000;
const TWSE_HOLIDAY_FAILURE_BACKOFF = 5 * 60 * 1000;
let twseHolidayInflight = null;

async function fetchTwseHolidaySet(): Promise<Set<string>> {
  const now = Date.now();
  if (
    twseHolidayCache.set &&
    now - twseHolidayCache.timestamp < TWSE_HOLIDAY_CACHE_TTL
  ) {
    return twseHolidayCache.set;
  }
  if (now - twseHolidayCache.lastFailedAt < TWSE_HOLIDAY_FAILURE_BACKOFF) {
    return twseHolidayCache.set || new Set();
  }
  if (twseHolidayInflight) return twseHolidayInflight;
  twseHolidayInflight = (async () => {
    try {
      const res = await fetch(
        "https://openapi.twse.com.tw/v1/holidaySchedule/holidaySchedule",
        {
          headers: { Accept: "application/json", "User-Agent": "Mozilla/5.0" },
          signal: AbortSignal.timeout(8000),
        },
      );
      if (!res.ok) {
        twseHolidayCache.lastFailedAt = Date.now();
        return twseHolidayCache.set || new Set();
      }
      const list = await res.json();
      const set = new Set<string>();
      list.forEach((item) => {
        if (/開始交易|最後交易/.test(item.Name || "")) return;
        const rocDate = String(item.Date || "");
        if (!/^\d{7}$/.test(rocDate)) return;
        const y = parseInt(rocDate.slice(0, 3), 10) + 1911;
        set.add(`${y}-${rocDate.slice(3, 5)}-${rocDate.slice(5, 7)}`);
      });
      twseHolidayCache.set = set;
      twseHolidayCache.timestamp = Date.now();
      twseHolidayCache.lastFailedAt = 0;
      return set;
    } catch (_) {
      twseHolidayCache.lastFailedAt = Date.now();
      return twseHolidayCache.set || new Set();
    } finally {
      twseHolidayInflight = null;
    }
  })();
  return twseHolidayInflight;
}

function isoDate(year: number, month: number, day: number): string {
  return `${year}-${String(month).padStart(2, "0")}-${String(day).padStart(2, "0")}`;
}

function nthWeekday(
  year: number,
  month: number,
  weekday: number,
  occurrence: number,
): string {
  const first = new Date(Date.UTC(year, month - 1, 1));
  const day =
    1 + ((weekday - first.getUTCDay() + 7) % 7) + (occurrence - 1) * 7;
  return isoDate(year, month, day);
}

function lastWeekday(year: number, month: number, weekday: number): string {
  const last = new Date(Date.UTC(year, month, 0));
  const day = last.getUTCDate() - ((last.getUTCDay() - weekday + 7) % 7);
  return isoDate(year, month, day);
}

function observedFixedDate(year: number, month: number, day: number): string {
  const date = new Date(Date.UTC(year, month - 1, day));
  const weekday = date.getUTCDay();
  if (weekday === 6) date.setUTCDate(day - 1);
  if (weekday === 0) date.setUTCDate(day + 1);
  return date.toISOString().slice(0, 10);
}

function easterDate(year: number): Date {
  const a = year % 19;
  const b = Math.floor(year / 100);
  const c = year % 100;
  const d = Math.floor(b / 4);
  const e = b % 4;
  const f = Math.floor((b + 8) / 25);
  const g = Math.floor((b - f + 1) / 3);
  const h = (19 * a + b - d - g + 15) % 30;
  const i = Math.floor(c / 4);
  const k = c % 4;
  const l = (32 + 2 * e + 2 * i - h - k) % 7;
  const m = Math.floor((a + 11 * h + 22 * l) / 451);
  const month = Math.floor((h + l - 7 * m + 114) / 31);
  const day = ((h + l - 7 * m + 114) % 31) + 1;
  return new Date(Date.UTC(year, month - 1, day));
}

function usMarketHolidays(year: number): Set<string> {
  const easter = easterDate(year);
  easter.setUTCDate(easter.getUTCDate() - 2);
  return new Set([
    // 元旦在星期六時前一天照常開市，和其他假日不同。
    observedFixedDate(year, 1, 1),
    nthWeekday(year, 1, 1, 3),
    nthWeekday(year, 2, 1, 3),
    easter.toISOString().slice(0, 10),
    lastWeekday(year, 5, 1),
    // 六月節從 2022 年才開始休市。
    ...(year >= 2022 ? [observedFixedDate(year, 6, 19)] : []),
    observedFixedDate(year, 7, 4),
    nthWeekday(year, 9, 1, 1),
    nthWeekday(year, 11, 4, 4),
    observedFixedDate(year, 12, 25),
  ]);
}

function nextUsTradingDay(dateStr: string): string {
  let cur = dateStr;
  let safety = 15;
  while (safety-- > 0) {
    const [y, m, d] = cur.split("-").map(Number);
    const dow = new Date(Date.UTC(y, m - 1, d)).getUTCDay();
    if (dow !== 0 && dow !== 6 && !usMarketHolidays(y).has(cur)) break;
    const nx = new Date(Date.UTC(y, m - 1, d + 1));
    cur = nx.toISOString().slice(0, 10);
  }
  return cur;
}

function nextTwseTradingDay(dateStr: string, holidaySet: Set<string>): string {
  let cur = dateStr;
  let safety = 60;
  while (safety-- > 0) {
    const [y, m, d] = cur.split("-").map(Number);
    const dow = new Date(Date.UTC(y, m - 1, d)).getUTCDay();
    if (dow !== 0 && dow !== 6 && !(holidaySet && holidaySet.has(cur))) break;
    const nx = new Date(Date.UTC(y, m - 1, d + 1));
    cur = nx.toISOString().slice(0, 10);
  }
  return cur;
}

// 美股的休市日推算不含臨時休市，所以多看幾天。
const US_CLOSE_WINDOW_DAYS = 10;

/**
 * from 起第一個交易日的日期與收盤價，還沒有收盤價時回傳 null，查詢失敗丟出錯誤。
 * 不能改用股票目前的價格，那是別天的價格。
 */
async function resolveStockPrice(
  symbol: string,
  market: string,
  from: string,
  today: string,
  utcToday: string,
): Promise<{ date: string; close: number } | null> {
  if (!isValidStockHistoryDate(from)) return null; // 舊版留下的 2026-02-31
  if (market !== "US") return fetchFirstStockClose(symbol, from, today);
  const until = new Date(
    Date.parse(`${from}T00:00:00Z`) + US_CLOSE_WINDOW_DAYS * 864e5,
  );
  const to = until.toISOString().slice(0, 10);
  const closes = await fetchUsStockCloseRange(symbol, from, to < today ? to : today);
  // 盤中也查得到當天的價格，但還不是收盤價。
  return closes.find((c) => c.date >= from && c.date <= today && c.date < utcToday) ?? null;
}

export async function processStockRecurringForUser(
  userId: string,
  opts: StockRecurringOptions = {},
): Promise<StockRecurringResult> {
  const todayS = todayInUserTz(opts.userTimezone || "Asia/Taipei");
  const dueRecs = getDueStockRecurringPlans(userId, todayS);
  if (dueRecs.length === 0) return { generated: 0, skipped: 0, postponed: 0 };

  const settings = getStockSettings(userId);
  const holidaySet = await fetchTwseHolidaySet();
  const db = getDB();
  const now = Date.now();
  // UTC 換日時紐約已經收盤，早於這一天的美股才有收盤價。
  const utcToday = new Date(now).toISOString().slice(0, 10);
  let generated = 0;
  let skipped = 0;
  let postponed = 0;
  let touched = false;

  for (const r of dueRecs) {
    const frequency = String(r.frequency || r.freq || "");
    const startDate = String(r.start_date || r.next_date || "");
    const recurringAmount =
      Number(r.amount) > 0
        ? Number(r.amount)
        : Number(r.shares || 0) * Number(r.price || 0);
    let scheduledDate = getScheduledDate(r);

    while (scheduledDate && scheduledDate <= todayS) {
      const stock = queryOne(
        "SELECT symbol, market FROM stocks WHERE id = ? AND user_id = ?",
        [r.stock_id, userId],
      );
      const market = normalizeStockMarket(stock?.market);
      const accountId = String(r.account_id || "").trim();
      if (
        accountId &&
        !queryOne("SELECT id FROM accounts WHERE id = ? AND user_id = ?", [accountId, userId])
      ) {
        db.run(
          "UPDATE stock_recurring SET last_generated = ?, updated_at = ? WHERE id = ? AND user_id = ?",
          [scheduledDate, now, r.id, userId],
        );
        touched = true;
        skipped++;
        scheduledDate = getNextStockRecurringDate(scheduledDate, frequency, startDate);
        continue;
      }
      const symbol = String(stock?.symbol || "");
      let actualDate =
        market === "US"
          ? nextUsTradingDay(scheduledDate)
          : nextTwseTradingDay(scheduledDate, holidaySet);
      if (actualDate > todayS) break;
      if (symbol && market === "US" && actualDate >= utcToday) break;

      let price = 0;
      let failed = !symbol;
      try {
        const found = symbol
          ? await resolveStockPrice(symbol, market, actualDate, todayS, utcToday)
          : null;
        if (found) {
          actualDate = found.date;
          price = found.close;
        }
      } catch (e) {
        failed = true;
        console.warn("[stock-recurring] price query failed", {
          recurringId: r.id,
          actualDate,
          error: e?.message || String(e),
        });
      }

      // 當天的收盤價還沒公布，等下次檢查，不算略過。
      if (!(price > 0) && !failed && actualDate === todayS) break;
      if (actualDate !== scheduledDate) postponed++;
      if (!(price > 0)) {
        skipped++;
        break;
      }

      const shares = calculateStockSharesForAmount(
        recurringAmount,
        price,
        market,
      );
      if (!isValidStockShareQuantity(shares, market)) {
        db.run(
          "UPDATE stock_recurring SET last_generated = ?, updated_at = ? WHERE id = ?",
          [scheduledDate, now, r.id],
        );
        touched = true;
        skipped++;
        scheduledDate = getNextStockRecurringDate(scheduledDate, frequency, startDate);
        continue;
      }

      const amount = shares * price;
      const fee = calcStockFee(amount, shares, settings, market);
      const noteParts = [r.note || "", "定期定額自動"];
      if (actualDate !== scheduledDate)
        noteParts.push(`原排程 ${scheduledDate} 順延`);
      try {
        db.run(
          "INSERT INTO stock_transactions (id,user_id,stock_id,date,type,shares,price,fee,tax,account_id,note,created_at,tax_auto_calculated,recurring_plan_id,period_start_date) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?) ON CONFLICT DO NOTHING",
          [
            uid(),
            userId,
            r.stock_id,
            actualDate,
            "buy",
            shares,
            price,
            fee,
            0,
            r.account_id || "",
            noteParts.filter(Boolean).join(" | "),
            now,
            1,
            r.id,
            scheduledDate,
          ],
        );
        if (db.getRowsModified() > 0) generated++;
        else skipped++;
      } catch (e) {
        console.warn(
          "[stock-recurring] INSERT failed:",
          e?.message || String(e),
        );
        skipped++;
      }

      db.run(
        "UPDATE stock_recurring SET last_generated = ?, updated_at = ? WHERE id = ?",
        [scheduledDate, now, r.id],
      );
      touched = true;
      scheduledDate = getNextStockRecurringDate(scheduledDate, frequency, startDate);
    }
  }

  if (touched) saveDB();
  return { generated, skipped, postponed };
}
