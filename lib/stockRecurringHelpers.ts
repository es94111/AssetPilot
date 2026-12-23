// @ts-nocheck
import { getDB, queryAll, queryOne, saveDB } from "./db";
import { uid } from "./userDefaults";
import { todayInUserTz } from "./userTime";
import { getStockSettings, calcStockFee } from "./stockHelpers";
import { fetchFirstTradingDay, isValidStockHistoryDate } from "./stockHistory";
import { skipPeriodsBefore } from "./recurringSchedule";
import {
  calculateStockSharesForAmount,
  isValidStockShareQuantity,
  normalizeStockMarket,
} from "./stockMarket";
import { fetchUsStockCloseRange, type UsClosePoint } from "./usStockFetch";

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

const US_MARKET_SYMBOL = "SPY"; // 每個交易日都有成交，用來判斷美股有沒有開市
const US_CLOSED_DAYS_LIMIT = 10; // 美股沒有連續休市這麼久，超過就是大盤資料不完整

/** 一次處理共用的美股走勢，補很多期時不必每期重查。 */
function createUsCloses(today: string) {
  const loaded = new Map<string, { from: string; closes: UsClosePoint[] }>();
  return async (symbol: string, from: string): Promise<UsClosePoint[]> => {
    const hit = loaded.get(symbol);
    if (hit && hit.from <= from) return hit.closes;
    let closes: UsClosePoint[] = [];
    try {
      closes = await fetchUsStockCloseRange(symbol, from, today);
    } catch (e) {
      // 下市或不存在的代號會回 404。Yahoo 本身有問題時，大盤也查不到，一樣會停下來。
      if (e?.status !== 404 || symbol === US_MARKET_SYMBOL) throw e;
    }
    loaded.set(symbol, { from, closes });
    return closes;
  };
}

/**
 * from 起第一個開市的日子與這檔股票的收盤價。還沒開市、或收盤價還沒公布時回傳 null，查詢失敗丟出錯誤。
 * 大盤有開市、這檔卻沒有成交時 close 是 0，代表停牌、下市或代號不對，這一期要跳過，不能用別天的價格補買。
 */
async function resolveStockPrice(
  symbol: string,
  market: string,
  from: string,
  today: string,
  utcToday: string,
  usCloses: ReturnType<typeof createUsCloses>,
): Promise<{ date: string; close: number } | null> {
  if (!isValidStockHistoryDate(from)) return { date: from, close: 0 }; // 舊版留下的 2026-02-31
  if (market !== "US") {
    const found = await fetchFirstTradingDay(symbol, from, today);
    // 大盤和個股的資料不是同時公布，當天還不能說是停牌。
    return found && !(found.close > 0) && found.date === today ? null : found;
  }
  const daysAfter = (day: string) => (Date.parse(utcToday) - Date.parse(day)) / 864e5;
  // 盤中也查得到當天的價格，但還不是收盤價。
  const date = (await usCloses(US_MARKET_SYMBOL, from)).find((c) => c.date >= from && c.date < utcToday)?.date;
  if (!date) {
    if (daysAfter(from) > US_CLOSED_DAYS_LIMIT) throw new Error("美股大盤資料不完整");
    return null;
  }
  const close = (await usCloses(symbol, from)).find((c) => c.date === date)?.close ?? 0;
  // Yahoo 的個股資料偶爾晚一天才補上。
  return !(close > 0) && daysAfter(date) < 2 ? null : { date, close };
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
  const usCloses = createUsCloses(todayS);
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

      let found = null;
      let failed = !symbol;
      try {
        if (symbol)
          found = await resolveStockPrice(symbol, market, actualDate, todayS, utcToday, usCloses);
      } catch (e) {
        failed = true;
        console.warn("[stock-recurring] price query failed", {
          recurringId: r.id,
          actualDate,
          error: e?.message || String(e),
        });
      }

      if (failed) skipped++; // 停在這一期，下次再試
      if (!found) break; // 還沒開市或收盤價還沒公布時等下次檢查，不算略過
      actualDate = found.date;
      const price = found.close;

      const shares = price > 0
        ? calculateStockSharesForAmount(recurringAmount, price, market)
        : 0;
      // 停牌、不足一股，或同一個交易日已經買過（例如六、日的兩期都順延到星期一）都跳過，不補買。
      if (
        !isValidStockShareQuantity(shares, market) ||
        queryOne(
          "SELECT 1 AS found FROM stock_transactions WHERE recurring_plan_id = ? AND user_id = ? AND date = ?",
          [r.id, userId, actualDate],
        )
      ) {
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
        if (db.getRowsModified() > 0) {
          generated++;
          if (actualDate !== scheduledDate) postponed++;
        } else skipped++;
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
