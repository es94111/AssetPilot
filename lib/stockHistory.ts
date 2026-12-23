import { dayColumns } from "./stockDayColumns.ts";

export interface StockHistoryCandle {
  date: string;
  open: number;
  high: number;
  low: number;
  close: number;
  volume: number;
}

export interface StockHistoryTrade {
  id: string;
  date: string;
  type: "buy" | "sell";
  shares: number;
  price: number;
}

interface CachedMonth {
  value: unknown;
  expiresAt: number;
}

const TPEX_TRADING_LOT_SIZE = 1000;
const HISTORY_TTL_MS = 6 * 60 * 60 * 1000;
const CURRENT_MONTH_TTL_MS = 5 * 60 * 1000;
const monthCache = new Map<string, CachedMonth>();
const inFlightMonths = new Map<string, Promise<unknown>>();

function toNumber(value: unknown): number {
  const parsed = Number.parseFloat(String(value ?? "").replace(/,/g, ""));
  return Number.isFinite(parsed) ? parsed : 0;
}

function parseRocDate(value: unknown): string | null {
  const match = String(value ?? "").trim().match(/^(\d{2,3})\/(\d{1,2})\/(\d{1,2})$/);
  if (!match) return null;
  const year = Number(match[1]) + 1911;
  const month = Number(match[2]);
  const day = Number(match[3]);
  const date = new Date(Date.UTC(year, month - 1, day));
  if (
    date.getUTCFullYear() !== year ||
    date.getUTCMonth() !== month - 1 ||
    date.getUTCDate() !== day
  ) {
    return null;
  }
  return `${year}-${String(month).padStart(2, "0")}-${String(day).padStart(2, "0")}`;
}

function parseRows(fields: unknown, rows: unknown, volumeMultiplier = 1): StockHistoryCandle[] {
  const at = dayColumns(fields);
  if (!at || !Array.isArray(rows)) return [];
  return rows.flatMap((row: unknown) => {
    if (!Array.isArray(row) || row.length < 7) return [];
    const date = parseRocDate(row[at.date]);
    const open = toNumber(row[at.open]);
    const high = toNumber(row[at.high]);
    const low = toNumber(row[at.low]);
    const close = toNumber(row[at.close]);
    if (!date || open <= 0 || high <= 0 || low <= 0 || close <= 0) return [];
    return [{ date, open, high, low, close, volume: toNumber(row[at.volume]) * volumeMultiplier }];
  });
}

export function parseTwseHistoryResponse(payload: unknown): StockHistoryCandle[] {
  if (!payload || typeof payload !== "object") return [];
  const body = payload as { stat?: string; fields?: unknown; data?: unknown };
  return body.stat === "OK" ? parseRows(body.fields, body.data) : [];
}

export function parseTpexHistoryResponse(payload: unknown): StockHistoryCandle[] {
  if (!payload || typeof payload !== "object") return [];
  const body = payload as { stat?: string; tables?: Array<{ fields?: unknown; data?: unknown }> };
  if (body.stat !== "ok" || !Array.isArray(body.tables)) return [];
  return body.tables.flatMap((table) => parseRows(table?.fields, table?.data, TPEX_TRADING_LOT_SIZE));
}

export function isValidStockHistoryDate(value: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const [year, month, day] = value.split("-").map(Number);
  const date = new Date(Date.UTC(year, month - 1, day));
  return (
    date.getUTCFullYear() === year &&
    date.getUTCMonth() === month - 1 &&
    date.getUTCDate() === day
  );
}

const MAX_CONCURRENT_REQUESTS = 4;
const MAX_ATTEMPTS = 3;
const RETRY_DELAY_MS = 250;
let activeRequests = 0;
const requestWaiters: Array<() => void> = [];

async function withRequestSlot<T>(task: () => Promise<T>): Promise<T> {
  if (activeRequests >= MAX_CONCURRENT_REQUESTS) {
    await new Promise<void>((resolve) => requestWaiters.push(resolve));
  } else {
    activeRequests++;
  }
  try {
    return await task();
  } finally {
    const next = requestWaiters.shift();
    if (next) next();
    else activeRequests--;
  }
}

async function getJson(url: string, referer: string): Promise<unknown> {
  return withRequestSlot(async () => {
    const response = await fetch(url, {
      headers: { "User-Agent": "Mozilla/5.0", Referer: referer },
      signal: AbortSignal.timeout(10000),
    });
    if (!response.ok) throw new Error(`Historical price service returned ${response.status}`);
    return response.json();
  });
}

async function withRetry<T>(task: () => Promise<T>): Promise<T> {
  let lastError: unknown;
  for (let attempt = 1; attempt <= MAX_ATTEMPTS; attempt++) {
    try {
      return await task();
    } catch (error) {
      lastError = error;
      if (attempt < MAX_ATTEMPTS) {
        await new Promise((resolve) => setTimeout(resolve, RETRY_DELAY_MS * attempt));
      }
    }
  }
  throw lastError;
}

function isTwseNoDataStat(stat: string): boolean {
  return /NO DATA|沒有符合|查詢日期大於今日/i.test(stat);
}

// Upstream replies with HTTP 200 and an unexpected stat when throttled, so only
// known "no data" replies count as empty; anything else is a retryable failure.
async function fetchMonthFromTwse(symbol: string, month: string): Promise<StockHistoryCandle[]> {
  const date = `${month.replace("-", "")}01`;
  const url = `https://www.twse.com.tw/exchangeReport/STOCK_DAY?response=json&date=${date}&stockNo=${encodeURIComponent(symbol)}`;
  return withRetry(async () => {
    const payload = await getJson(url, "https://www.twse.com.tw/");
    const stat = (payload as { stat?: unknown } | null)?.stat;
    if (stat !== "OK" && !(typeof stat === "string" && isTwseNoDataStat(stat))) {
      throw new Error(`Unexpected TWSE response: ${String(stat ?? "invalid payload")}`);
    }
    return parseTwseHistoryResponse(payload);
  });
}

async function fetchMonthFromTpex(symbol: string, month: string): Promise<StockHistoryCandle[]> {
  const [year, monthNumber] = month.split("-");
  const date = `${year}/${monthNumber}/01`;
  const url = new URL("https://www.tpex.org.tw/www/zh-tw/afterTrading/tradingStock");
  url.searchParams.set("code", symbol);
  url.searchParams.set("date", date);
  return withRetry(async () => {
    const payload = await getJson(url.toString(), "https://www.tpex.org.tw/");
    const body = payload as { stat?: unknown; tables?: unknown } | null;
    if (body?.stat !== "ok" || !Array.isArray(body.tables)) {
      throw new Error(`Unexpected TPEx response: ${String(body?.stat ?? "invalid payload")}`);
    }
    return parseTpexHistoryResponse(payload);
  });
}

async function cachedMonth<T>(cacheKey: string, month: string, load: () => Promise<T>): Promise<T> {
  const cached = monthCache.get(cacheKey);
  if (cached && cached.expiresAt > Date.now()) return cached.value as T;
  const pending = inFlightMonths.get(cacheKey);
  if (pending) return pending as Promise<T>;

  const request = load();
  inFlightMonths.set(cacheKey, request);
  try {
    const value = await request;
    const currentMonth = new Date().toISOString().slice(0, 7);
    const ttl = month === currentMonth ? CURRENT_MONTH_TTL_MS : HISTORY_TTL_MS;
    monthCache.set(cacheKey, { value, expiresAt: Date.now() + ttl });
    return value;
  } finally {
    inFlightMonths.delete(cacheKey);
  }
}

/** 台股大盤某個月有開市的日子。颱風休市的日子不在裡面，個股停牌不影響。 */
async function fetchOpenDays(month: string): Promise<string[]> {
  return cachedMonth(`大盤:${month}`, month, () => withRetry(async () => {
    const url = `https://www.twse.com.tw/exchangeReport/FMTQIK?response=json&date=${month.replace("-", "")}01`;
    const payload = await getJson(url, "https://www.twse.com.tw/") as { stat?: unknown; data?: unknown } | null;
    const stat = payload?.stat;
    if (typeof stat === "string" && isTwseNoDataStat(stat)) return [];
    const days = stat === "OK" && Array.isArray(payload?.data)
      ? payload.data.flatMap((row: unknown) => (Array.isArray(row) && parseRocDate(row[0])) || [])
      : [];
    // 格式改變時不能當成整個月沒有開市。
    if (days.length === 0) throw new Error(`Unexpected TWSE market response: ${String(stat ?? "invalid payload")}`);
    return days.sort();
  }));
}

async function fetchMonth(symbol: string, month: string): Promise<StockHistoryCandle[]> {
  return cachedMonth(`${symbol.toUpperCase()}:${month}`, month, async () => {
    let twseError: unknown;
    try {
      const twseRows = await fetchMonthFromTwse(symbol, month);
      if (twseRows.length > 0) return twseRows;
    } catch (error) {
      twseError = error;
    }

    let tpexRows: StockHistoryCandle[];
    try {
      tpexRows = await fetchMonthFromTpex(symbol, month);
    } catch (tpexError) {
      if (twseError) {
        throw new Error(
          `TWSE and TPEx historical price requests failed: ${String(twseError)}; ${String(tpexError)}`,
        );
      }
      throw tpexError;
    }
    // TPEx being empty is only trustworthy when TWSE gave a definitive "no data".
    if (tpexRows.length === 0 && twseError) throw twseError;
    return tpexRows;
  });
}

function monthRange(from: string, to: string): string[] {
  const [startYear, startMonth] = from.split("-").map(Number);
  const [endYear, endMonth] = to.split("-").map(Number);
  const months: string[] = [];
  for (let year = startYear, month = startMonth; year < endYear || (year === endYear && month <= endMonth);) {
    months.push(`${year}-${String(month).padStart(2, "0")}`);
    month++;
    if (month > 12) {
      month = 1;
      year++;
    }
  }
  return months;
}

export async function fetchStockHistory(
  symbol: string,
  from: string,
  to: string,
): Promise<StockHistoryCandle[]> {
  const months = monthRange(from, to);
  const collected: StockHistoryCandle[] = [];
  const failures: Array<{ month: string; reason: unknown }> = [];
  const concurrency = 3;
  for (let index = 0; index < months.length; index += concurrency) {
    const batch = months.slice(index, index + concurrency);
    const results = await Promise.allSettled(batch.map((month) => fetchMonth(symbol, month)));
    results.forEach((result, offset) => {
      if (result.status === "fulfilled") {
        collected.push(...result.value);
      } else {
        failures.push({ month: batch[offset], reason: result.reason });
      }
    });
  }

  if (failures.length > 0) {
    if (failures.length === months.length) throw failures[0].reason;
    console.warn(
      `[stockHistory] ${symbol}: missing months ${failures.map((item) => item.month).join(", ")}`,
    );
  }

  const byDate = new Map<string, StockHistoryCandle>();
  for (const candle of collected) {
    if (candle.date >= from && candle.date <= to) byDate.set(candle.date, candle);
  }
  return Array.from(byDate.values()).sort((a, b) => a.date.localeCompare(b.date));
}

/**
 * from 到 to 之間台股第一個開市的日子與這檔股票的收盤價，還沒有開市回傳 null。
 * 大盤有開市、這檔卻沒有成交（停牌、下市、還沒上市）時 close 是 0。
 * 查詢失敗會丟出錯誤，不能把連不上當成沒開市或停牌。
 */
export async function fetchFirstTradingDay(
  symbol: string,
  from: string,
  to: string,
): Promise<{ date: string; close: number } | null> {
  for (const month of monthRange(from, to)) {
    const date = (await fetchOpenDays(month)).find((day) => day >= from && day <= to);
    if (!date) continue;
    const candle = (await fetchMonth(symbol, month)).find((c) => c.date === date);
    return { date, close: candle?.close ?? 0 };
  }
  return null;
}

export type StockHistoryInterval = "day" | "week" | "month";

export function getStockHistoryBucketKey(date: string, interval: StockHistoryInterval): string {
  if (interval === "day") return date;
  if (interval === "month") return date.slice(0, 7);

  const [year, month, day] = date.split("-").map(Number);
  const utcDate = new Date(Date.UTC(year, month - 1, day));
  const weekday = utcDate.getUTCDay() || 7;
  utcDate.setUTCDate(utcDate.getUTCDate() - weekday + 1);
  return `${utcDate.getUTCFullYear()}-${String(utcDate.getUTCMonth() + 1).padStart(2, "0")}-${String(utcDate.getUTCDate()).padStart(2, "0")}`;
}

export function aggregateStockHistory(
  candles: StockHistoryCandle[],
  interval: StockHistoryInterval,
): StockHistoryCandle[] {
  if (interval === "day") return candles;
  const grouped = new Map<string, StockHistoryCandle>();
  for (const candle of candles) {
    const key = getStockHistoryBucketKey(candle.date, interval);
    const existing = grouped.get(key);
    if (!existing) {
      grouped.set(key, { ...candle, date: key });
      continue;
    }
    existing.date = key;
    existing.high = Math.max(existing.high, candle.high);
    existing.low = Math.min(existing.low, candle.low);
    existing.close = candle.close;
    existing.volume += candle.volume;
  }
  return Array.from(grouped.values());
}

export function clearStockHistoryCache(): void {
  monthCache.clear();
  inFlightMonths.clear();
}
