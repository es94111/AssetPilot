// tests/lib/stockDividendSync.test.ts — 股利同步的判斷。案例與 Go 的 internal/dividends 共用。
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

import { withUnbookedStockDividends } from "../../lib/moneyDecimal.ts";
import { planDividendSync, type DividendDetail } from "../../lib/stockDividendSync.ts";

interface RuleCase {
  name: string;
  market?: string;
  trades: [string, number, ("配股" | "已連結")?][]; // 已連結的是第一筆股利產生的買進，備註被改過
  recorded?: [string, number, number, string][];
  events: [string, string, number][];
  details?: Record<string, [number, number] | null>;
  want: string[];
  skipped?: number;
  errors?: string[];
  notes?: string[]; // 新增的備註，沒填就不檢查
}

const cases: RuleCase[] = JSON.parse(
  readFileSync(new URL("../../server/testdata/rules/dividend-sync.json", import.meta.url), "utf8"),
);

for (const c of cases) {
  test(c.name, () => {
    const market = c.market ?? "TW";
    const recorded = (c.recorded ?? []).map(([date, cash, shares, note], i) => ({
      id: String(i),
      date,
      note,
      cash_dividend: cash,
      stock_dividend_shares: shares,
    }));
    const trades = c.trades.map(([date, shares, kind]) => ({
      date,
      type: shares > 0 ? "buy" : "sell",
      shares: Math.abs(shares),
      price: kind ? 0 : 5,
      ...(kind === "配股" ? { note: "[SYNTH] 股票股利配發" } : kind ? { note: "贈股", linked_dividend_id: "0" } : {}),
    }));
    const holding = {
      txs: withUnbookedStockDividends(trades, recorded) as { date: string; type: string; shares: number }[],
      recorded,
    };
    const events = c.events.map(([date, type, valuePerShare]) => ({ market, symbol: "2330", date, type, valuePerShare }));
    const detailOf = (event: { date: string }): DividendDetail | null => {
      const detail = c.details?.[event.date];
      return detail ? { cashDividendPerShare: detail[0], stockDividendPer1000: detail[1] } : null;
    };
    const before = JSON.stringify(holding);
    const plan = planDividendSync(events, () => holding, detailOf);
    assert.deepEqual(
      plan.records.map((r) => `${r.event.date} ${r.cashDividend} ${r.stockDividendShares}`),
      c.want,
    );
    if (c.notes) assert.deepEqual(plan.records.map((r) => r.note), c.notes);
    assert.equal(plan.skipped, c.skipped ?? 0);
    assert.deepEqual(plan.errors, c.errors ?? []);
    assert.equal(JSON.stringify(holding), before, "不能修改傳入的持股，寫入前還要重新判斷一次");
  });
}

test("還沒查過明細時先回報要查哪一筆，查好後才算得出來", () => {
  const holding = { txs: [{ date: "2026-01-02", type: "buy", shares: 1000 }], recorded: [] };
  const event = { market: "TW", symbol: "2330", date: "2026-07-15", type: "權息", valuePerShare: 9.9 };
  assert.equal(planDividendSync([event], () => holding, () => undefined).missing, event);
});
