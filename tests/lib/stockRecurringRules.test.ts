// tests/lib/stockRecurringRules.test.ts — 定期定額的日期與價格。案例與 Go 的 internal/stocks/stockapi 共用。
// 需要 DATABASE_URL，沒有設定時略過。
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test, { after } from "node:test";

interface RuleCase {
  name: string;
  now?: string; // 沒填是台北 12 月 23 日中午，還沒收盤
  market?: string;
  venue?: "otc" | "none" | "gone"; // 沒填是上市，gone 是 Yahoo 回 404 的下市股票
  down?: boolean; // 所有行情網站都連不上
  closed?: string[]; // 不在休市日清單上的休市日，也可以是一整個月
  halted?: string[]; // 只有這檔股票停牌，大盤照常開市
  resume?: boolean; // 開始前是暫停的，先恢復再執行
  frequency?: string;
  start: string;
  last?: string; // 開始前的 last_generated
  bought?: string[]; // 開始前已經入帳的期數
  edit?: { frequency?: string; start: string }; // 執行一次之後修改，再執行一次
  want: string[]; // 新增的排程日、交易日、單價
  skipped?: number;
  postponed?: number;
  progress?: string; // 最後的 last_generated，沒填是最後買進的那一期
}

const cases: RuleCase[] = JSON.parse(
  readFileSync(new URL("../../server/testdata/rules/stock-recurring.json", import.meta.url), "utf8"),
);
const NOON = "2026-12-23T04:00:00Z";
const DAY = 864e5;
const RealDate = Date;
const isoDay = (ms: number) => new RealDate(ms).toISOString().slice(0, 10);

/** 平日的價格都是 100 加上日期。closed 是沒有資料的日子，only 是目前為止有資料的日子。 */
function prices(closed: string[], first: number, last: number, only: (day: string) => boolean): [string, number][] {
  const out: [string, number][] = [];
  for (let at = first; at <= last; at += DAY) {
    const day = isoDay(at);
    const weekday = new RealDate(at).getUTCDay();
    if (weekday === 0 || weekday === 6 || !only(day) || closed.some((prefix) => day.startsWith(prefix))) continue;
    out.push([day, 100 + Number(day.slice(8))]);
  }
  return out;
}

/** 台股收盤後才有當天的資料，美股在盤中就有當天的價格。 */
function reply(c: RuleCase, address: string): Response {
  const url = new URL(address);
  if (url.pathname.includes("holidaySchedule")) return Response.json([{ Date: "1151225", Name: "行憲紀念日" }]);
  if (c.down) return new Response("", { status: 503 });
  const now = RealDate.parse(c.now ?? NOON);
  if (url.hostname.includes("yahoo")) {
    const market = url.pathname.endsWith("/SPY");
    if (!market && c.venue === "none") return Response.json({ chart: { result: [] } });
    if (!market && c.venue === "gone") return Response.json({ chart: { result: null } }, { status: 404 });
    const [from, to] = ["period1", "period2"].map((name) => Number(url.searchParams.get(name)) * 1000);
    const rows = prices([...(c.closed ?? []), ...(market ? [] : c.halted ?? [])], from, to, (day) => RealDate.parse(day) + 14.5 * 36e5 <= now);
    const timestamp = rows.map(([day]) => RealDate.parse(day) / 1000);
    return Response.json({ chart: { result: [{ meta: { gmtoffset: 0 }, timestamp, indicators: { quote: [{ close: rows.map((row) => row[1]) }] } }] } });
  }
  const twse = url.hostname.includes("twse");
  const market = url.pathname.endsWith("/FMTQIK");
  const month = (url.searchParams.get("date") ?? "").replaceAll("/", "").slice(0, 6);
  const [year, number] = [Number(month.slice(0, 4)), Number(month.slice(4))];
  const rows = market || (c.venue ?? "twse") === (twse ? "twse" : "otc")
    ? prices([...(c.closed ?? []), ...(market ? [] : c.halted ?? [])], RealDate.UTC(year, number - 1, 1), RealDate.UTC(year, number, 0), (day) => RealDate.parse(day) + 6 * 36e5 <= now)
    : [];
  const data = rows.map(([day, price]) => [
    `${year - 1911}/${day.slice(5, 7)}/${day.slice(8)}`, "1", "1", "1", "1", "1", `${price}.00`,
  ]);
  if (!twse) return Response.json({ stat: "ok", tables: [{ data }] });
  return Response.json(data.length ? { stat: "OK", data } : { stat: "很抱歉，沒有符合條件的資料!" });
}

if (!process.env.DATABASE_URL) {
  test("定期定額的日期與價格（略過：未設定 DATABASE_URL）", () => {});
} else {
  const { initDB, getDB, queryAll, queryOne } = await import("../../lib/db.ts");
  const { processStockRecurringForUser, resumeStockRecurring } = await import("../../lib/stockRecurringHelpers.ts");
  const { clearStockHistoryCache } = await import("../../lib/stockHistory.ts");
  await initDB();
  const db = getDB();
  const network = globalThis.fetch;
  const warn = console.warn;
  const tag = `rule${process.pid}`;
  after(() => {
    globalThis.fetch = network;
    globalThis.Date = RealDate;
    console.warn = warn;
  });

  cases.forEach((c, i) => {
    test(c.name, async () => {
      const id = `${tag}-${i}`;
      const run = async () => {
        const fixed = RealDate.parse(c.now ?? NOON);
        globalThis.Date = class extends RealDate {
          constructor(...args: unknown[]) {
            super(...((args.length ? args : [fixed]) as [number]));
          }
          static now() {
            return fixed;
          }
        } as DateConstructor;
        globalThis.fetch = (async (input: string | URL) => reply(c, String(input))) as typeof fetch;
        console.warn = () => {};
        try {
          return await processStockRecurringForUser(id, { userTimezone: "Asia/Taipei" });
        } finally {
          globalThis.Date = RealDate;
          globalThis.fetch = network;
          console.warn = warn;
        }
      };
      const bought = () =>
        queryAll(
          "SELECT period_start_date, date, price FROM stock_transactions WHERE user_id = ? AND note <> '舊' ORDER BY period_start_date",
          [id],
        ).map((row) => `${row.period_start_date} ${row.date} ${Number(row.price)}`);
      try {
        db.run("INSERT INTO users (id, email, password_hash, display_name, created_at) VALUES (?, ?, 'disabled', ?, ?)", [id, `${id}@example.test`, id, NOON]);
        // 代號各不相同，行情的快取才不會互相影響。目前的價格是 999，不能拿來入帳。
        db.run("INSERT INTO stocks (id, user_id, symbol, name, market, current_price, updated_at) VALUES (?, ?, ?, '', ?, 999, 1)", [id, id, `R${i}`, c.market ?? "TW"]);
        db.run("INSERT INTO stock_recurring (id, user_id, stock_id, amount, frequency, start_date, last_generated, account_id, note, is_active, created_at, updated_at) VALUES (?, ?, ?, 100000, ?, ?, ?, '', '', 1, 1, 1)", [id, id, id, c.frequency ?? "yearly", c.start, c.last ?? null]);
        for (const period of c.bought ?? []) {
          db.run("INSERT INTO stock_transactions (id, user_id, stock_id, date, type, shares, price, note, recurring_plan_id, period_start_date, created_at) VALUES (?, ?, ?, ?, 'buy', 1, 1, '舊', ?, ?, 1)", [`${id}-${period}`, id, id, period, id, period]);
        }
        clearStockHistoryCache(); // 每個案例的大盤休市日不同
        if (c.resume) {
          db.run("UPDATE stock_recurring SET last_generated = ? WHERE id = ?", [resumeStockRecurring(id, id, (c.now ?? NOON).slice(0, 10)), id]);
        }
        const result = await run();
        if (c.edit) {
          db.run("UPDATE stock_recurring SET start_date = ?, frequency = ? WHERE id = ?", [c.edit.start, c.edit.frequency ?? c.frequency ?? "yearly", id]);
          const again = await run();
          for (const key of ["generated", "skipped", "postponed"] as const) result[key] += again[key];
        }
        assert.deepEqual(bought(), c.want);
        assert.deepEqual(result, { generated: c.want.length, skipped: c.skipped ?? 0, postponed: c.postponed ?? 0 });
        const last = c.progress ?? c.want.at(-1)?.slice(0, 10) ?? c.last ?? null;
        assert.equal(queryOne("SELECT last_generated FROM stock_recurring WHERE id = ?", [id])?.last_generated ?? null, last);
      } finally {
        for (const table of ["stock_transactions", "stock_recurring", "stocks", "stock_settings"]) db.run(`DELETE FROM ${table} WHERE user_id = ?`, [id]);
        db.run("DELETE FROM users WHERE id = ?", [id]);
      }
    });
  });
  after(() => db.close());

  const { getStockRecurringStop } = await import("../../lib/stockRecurringStop.ts");
  const stops = JSON.parse(readFileSync(new URL("../../server/testdata/rules/stock-recurring-stop.json", import.meta.url), "utf8"));
  for (const c of stops) {
    test(`停住的原因：${c.name}`, () => {
      const [boughtPeriod, boughtDate] = c.bought ?? ["", ""];
      const stop = getStockRecurringStop({
        active: !c.inactive, accountMissing: Boolean(c.accountMissing), frequency: c.frequency, start: c.start,
        lastPeriod: c.last ?? "", boughtPeriod, boughtDate, amount: 1000, price: c.price ?? 100, market: c.market ?? "TW",
      }, c.today ?? "2026-12-23");
      assert.deepEqual(stop && [stop.reason, stop.since], c.want);
    });
  }
}
