// tests/lib/stockDayColumns.test.ts — 日成交資訊依欄位名稱讀取，即時價的千分位逗號。
import assert from "node:assert/strict";
import test from "node:test";

import { dayColumns } from "../../lib/stockDayColumns.ts";
import { parseTpexHistoryResponse, parseTwseHistoryResponse } from "../../lib/stockHistory.ts";
import { fetchTwseRealtime, fetchTwseStockDay } from "../../lib/twseFetchNext.ts";

const TWSE = ["日期", "成交股數", "成交金額", "開盤價", "最高價", "最低價", "收盤價", "漲跌價差", "成交筆數"];
const TPEX = ["日 期", "成交張數", "成交仟元", "開盤", "最高", "最低", "收盤", "漲跌", "筆數"];
const row = ["115/12/22", "1,000", "1,000", "1,040.00", "1,060.00", "1,030.00", "1,055.00", "+5.00", "123"];

async function answer<T>(body: unknown, run: () => Promise<T>): Promise<T> {
  const original = globalThis.fetch;
  globalThis.fetch = (async () => Response.json(body)) as typeof fetch;
  try {
    return await run();
  } finally {
    globalThis.fetch = original;
  }
}

test("證交所與櫃買的欄位名稱都認得", () => {
  const expected = { date: 0, volume: 1, open: 3, high: 4, low: 5, close: 6 };
  assert.deepEqual(dayColumns(TWSE), expected);
  assert.deepEqual(dayColumns(TPEX), expected);
  assert.deepEqual(dayColumns(undefined), expected);
  assert.equal(dayColumns(TWSE.slice(0, 6)), null);
  assert.equal(dayColumns([]), null);
});

test("最前面多一欄時仍讀到收盤價，不會變成最低價", async () => {
  const body = { stat: "OK", fields: ["序號", ...TWSE], data: [["1", ...row]] };
  assert.equal((await answer(body, () => fetchTwseStockDay("C001", "20261222")))?.closingPrice, 1055);
  assert.equal(parseTwseHistoryResponse(body)[0].close, 1055);
  const otc = { stat: "ok", tables: [{ fields: ["序號", ...TPEX], data: [["1", ...row]] }] };
  assert.deepEqual(parseTpexHistoryResponse(otc)[0], { date: "2026-12-22", open: 1040, high: 1060, low: 1030, close: 1055, volume: 1_000_000 });
});

test("欄位名稱對不上時當成查不到", async () => {
  const body = { stat: "OK", fields: TWSE.map((name) => (name === "收盤價" ? "均價" : name)), data: [row] };
  assert.equal(await answer(body, () => fetchTwseStockDay("C002", "20261222")), null);
  assert.deepEqual(parseTwseHistoryResponse(body), []);
});

test("即時價與昨收價的千分位逗號", async () => {
  const quote = (z: string) => ({ msgArray: [{ c: "C003", n: "測試", z, y: "1,045.0000", d: "20261223", t: "10:00:00" }] });
  assert.equal((await answer(quote("1,050.0000"), () => fetchTwseRealtime("C003")))?.closingPrice, 1050);
  assert.equal((await answer({ msgArray: [{ ...quote("-").msgArray[0], c: "C004" }] }, () => fetchTwseRealtime("C004")))?.closingPrice, 1045);
});
