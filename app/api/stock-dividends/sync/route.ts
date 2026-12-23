// @ts-nocheck
import { withLedgerWriteAudit } from "../../../../lib/ledgerContext";
import { NextResponse } from "next/server";
import { requireAuth } from "../../../../lib/apiHelpers";
import { getDB, queryAll, queryOne, saveDB } from "../../../../lib/db";
import { uid } from "../../../../lib/userDefaults";
import {
  normalizeStockMarket,
  stockMarketKey,
} from "../../../../lib/stockMarket";
import { fetchUsDividends } from "../../../../lib/usStockFetch";
import { planDividendSync } from "../../../../lib/stockDividendSync";

const DIVIDEND_CACHE_TTL = 30 * 60 * 1000;
const dividendCache = {};

function convertRocDate(rocStr) {
  const m = rocStr.match(/(\d+)年(\d+)月(\d+)日/);
  if (!m) return "";
  const year = parseInt(m[1]) + 1911;
  return `${year}-${m[2].padStart(2, "0")}-${m[3].padStart(2, "0")}`;
}

// 查不到時回傳 null，和「這段期間真的沒有除權息」的空清單分開。
async function fetchTwseDividendList(startDate, endDate) {
  const key = `${startDate}_${endDate}`;
  const now = Date.now();
  if (
    dividendCache[key] &&
    now - dividendCache[key].timestamp < DIVIDEND_CACHE_TTL
  ) {
    return dividendCache[key].data;
  }
  try {
    const url = `https://www.twse.com.tw/rwd/zh/exRight/TWT49U?response=json&startDate=${startDate}&endDate=${endDate}`;
    const res = await fetch(url);
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const json = await res.json();
    // 證交所只用文字說明沒有資料或日期超出範圍，其他文字都當成查詢失敗。
    if (/沒有符合|小於|大於/.test(String(json.stat))) return [];
    if (json.stat !== "OK") throw new Error(`stat ${json.stat}`);
    const records = json.data.map((row) => ({
      dateRoc: row[0],
      date: convertRocDate(row[0]),
      symbol: row[1],
      name: row[2],
      valuePerShare: parseFloat(String(row[5]).replace(/,/g, "")) || 0,
      type: row[6],
      detailKey: row[11],
    }));
    if (records.length > 0 && !records.some((r) => r.date))
      throw new Error("日期欄位無法辨識");
    dividendCache[key] = { data: records, timestamp: now };
    return records;
  } catch (e) {
    console.error("TWSE TWT49U 查詢失敗:", e.message);
    return null;
  }
}

async function fetchTwseDividendDetail(symbol, dateStr8) {
  const key = `detail_${symbol}_${dateStr8}`;
  const now = Date.now();
  if (
    dividendCache[key] &&
    now - dividendCache[key].timestamp < DIVIDEND_CACHE_TTL
  ) {
    return dividendCache[key].data;
  }
  try {
    const url = `https://www.twse.com.tw/rwd/zh/exRight/TWT49UDetail?response=json&STK_NO=${symbol}&T1=${dateStr8}`;
    const res = await fetch(url);
    const json = await res.json();
    if (json.stat !== "ok" || !json.data || json.data.length === 0) return null;
    const row = json.data[0];
    const cashMatch = String(row[2]).match(/([\d.]+)/);
    const stockMatch = String(row[4]).match(/([\d.]+)/);
    const result = {
      symbol: row[0],
      name: row[1],
      cashDividendPerShare: cashMatch ? parseFloat(cashMatch[1]) : 0,
      stockDividendPer1000: stockMatch ? parseFloat(stockMatch[1]) : 0,
    };
    dividendCache[key] = { data: result, timestamp: now };
    return result;
  } catch (e) {
    console.error("TWSE TWT49UDetail 查詢失敗:", e.message);
    return null;
  }
}

// 讀取曾經持有的股票，包含交易、持有期間與已經有的股利。
function loadHoldings(userId) {
  const holdings = {};
  queryAll("SELECT * FROM stocks WHERE user_id = ?", [userId]).forEach((s) => {
    const txs = queryAll(
      "SELECT * FROM stock_transactions WHERE stock_id = ? AND user_id = ? ORDER BY date, created_at, id",
      [s.id, userId],
    );
    if (txs.length === 0) return;
    const periods = [];
    let shares = 0,
      periodStart = null;
    txs.forEach((t) => {
      if (t.type === "buy") {
        if (shares === 0) periodStart = t.date;
        shares += t.shares;
      } else {
        shares -= t.shares;
        if (shares <= 0) {
          if (periodStart) periods.push({ start: periodStart, end: t.date });
          shares = 0;
          periodStart = null;
        }
      }
    });
    if (shares > 0 && periodStart)
      periods.push({ start: periodStart, end: null });
    if (periods.length > 0)
      holdings[stockMarketKey(s.market, s.symbol)] = {
        stock: s,
        txs,
        periods,
        recorded: queryAll(
          "SELECT date, note, cash_dividend, stock_dividend_shares FROM stock_dividends WHERE user_id = ? AND stock_id = ? ORDER BY date, id",
          [userId, s.id],
        ),
      };
  });
  return holdings;
}

function writeDividend(userId, stock, record) {
  const db = getDB();
  const divId = uid();
  const account = queryOne(
    `SELECT st.account_id FROM stock_transactions st
     JOIN accounts a ON a.id = st.account_id AND a.user_id = st.user_id
     WHERE st.user_id = ? AND st.stock_id = ? AND st.type = 'buy'
       AND st.account_id IS NOT NULL AND st.account_id != ''
     ORDER BY st.date DESC, st.created_at DESC NULLS LAST, st.id DESC LIMIT 1`,
    [userId, stock.id],
  );
  const accountId = account?.account_id || null;
  db.run(
    "INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, account_id, note, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
    [
      divId,
      userId,
      stock.id,
      record.event.date,
      record.cashDividend,
      record.stockDividendShares,
      accountId,
      record.note,
      Date.now(),
    ],
  );
  if (record.stockDividendShares > 0) {
    db.run(
      "INSERT INTO stock_transactions (id,user_id,stock_id,date,type,shares,price,fee,tax,account_id,note,created_at,tax_auto_calculated,linked_dividend_id) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
      [
        uid(),
        userId,
        stock.id,
        record.event.date,
        "buy",
        record.stockDividendShares,
        0,
        0,
        0,
        accountId,
        `[SYNTH] 股票股利配發 | ${record.note}`,
        Date.now(),
        1,
        divId,
      ],
    );
  }
}

function todayStr() {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}

const delay = (ms) => new Promise((r) => setTimeout(r, ms));

async function handlePOST(request) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  try {
    const { searchParams } = new URL(request.url);
    const yearParam = searchParams.get("year")
      ? parseInt(searchParams.get("year"), 10)
      : null;
    if (
      yearParam !== null &&
      (!Number.isInteger(yearParam) || yearParam < 2010 || yearParam > 2099)
    ) {
      return NextResponse.json(
        { error: "year 參數必須為 2010-2099" },
        { status: 400 },
      );
    }

    const stocks = queryAll("SELECT * FROM stocks WHERE user_id = ?", [
      auth.userId,
    ]);
    if (stocks.length === 0)
      return NextResponse.json({ synced: 0, skipped: 0, errors: [] });

    const twSymbolSet = new Set(
      stocks
        .filter((s) => normalizeStockMarket(s.market) === "TW")
        .map((s) => s.symbol),
    );
    const stockHoldingPeriods = loadHoldings(auth.userId);

    if (Object.keys(stockHoldingPeriods).length === 0) {
      return NextResponse.json({
        synced: 0,
        skipped: 0,
        errors: [],
        message: "尚無交易紀錄",
      });
    }

    const today = todayStr();
    let minYear, maxYear;
    if (yearParam !== null) {
      minYear = yearParam;
      maxYear = yearParam;
    } else {
      minYear = parseInt(today.slice(0, 4));
      maxYear = minYear;
      Object.values(stockHoldingPeriods)
        .filter(({ stock }) => normalizeStockMarket(stock.market) === "TW")
        .forEach(({ periods }) => {
          periods.forEach((p) => {
            const sy = parseInt(p.start.slice(0, 4));
            if (sy < minYear) minYear = sy;
            if (p.end) {
              const ey = parseInt(p.end.slice(0, 4));
              if (ey > maxYear) maxYear = ey;
            }
          });
        });
      maxYear = Math.min(maxYear, parseInt(today.slice(0, 4)));
    }

    let allDividends = [];
    const listErrors = [];
    if (twSymbolSet.size > 0) {
      for (let y = minYear; y <= maxYear; y++) {
        const sd = `${y}0101`;
        const ed = y === maxYear ? today.replace(/-/g, "") : `${y}1231`;
        const divs = await fetchTwseDividendList(sd, ed);
        if (!divs) {
          // 少了這一年的配股，之後年度的股數就算不出來，等下次一起同步。
          listErrors.push(
            `台股 ${y} 年${y < maxYear ? "起" : ""}的除權息清單查詢失敗，請稍後再同步`,
          );
          break;
        }
        allDividends = allDividends.concat(
          divs.map((d) => ({ ...d, market: "TW" })),
        );
        if (y < maxYear) await delay(2000);
      }
    }

    for (const holding of Object.values(stockHoldingPeriods)) {
      if (normalizeStockMarket(holding.stock.market) !== "US") continue;
      const starts = holding.periods
        .map((p) => p.start)
        .filter(Boolean)
        .sort();
      if (starts.length === 0) continue;
      const usStart = yearParam === null ? starts[0] : `${yearParam}-01-01`;
      const usEnd =
        yearParam === null || yearParam === Number(today.slice(0, 4))
          ? today
          : `${yearParam}-12-31`;
      const usDividends = await fetchUsDividends(
        holding.stock.symbol,
        usStart,
        usEnd,
      );
      allDividends.push(
        ...usDividends.map((d) => ({
          market: "US",
          symbol: holding.stock.symbol,
          date: d.date,
          valuePerShare: d.amountPerShare,
          type: "息",
          detailKey: `US:${holding.stock.symbol}:${d.date}`,
        })),
      );
    }

    const relevantDivs = allDividends.filter(
      (d) => stockHoldingPeriods[stockMarketKey(d.market, d.symbol)],
    );
    const seenKeys = new Set();
    const uniqueDivs = relevantDivs.filter((d) => {
      const key = d.detailKey || `${d.market}:${d.symbol},${d.date}`;
      if (seenKeys.has(key)) return false;
      seenKeys.add(key);
      return true;
    });

    // 明細要連外，先查好；寫入前再讀一次資料並重新判斷，中間不等待，
    // 查詢期間的修改或另一次同步才不會造成重複。
    const details = new Map();
    let holdings = stockHoldingPeriods;
    const makePlan = () =>
      planDividendSync(
        uniqueDivs,
        (d) => holdings[stockMarketKey(d.market, d.symbol)],
        (d) => details.get(d),
      );
    let plan;
    do {
      while ((plan = makePlan()).missing) {
        const { missing } = plan;
        await delay(500);
        details.set(
          missing,
          await fetchTwseDividendDetail(
            missing.symbol,
            missing.date.replace(/-/g, ""),
          ),
        );
      }
      holdings = loadHoldings(auth.userId);
      plan = makePlan();
    } while (plan.missing);
    for (const record of plan.records)
      writeDividend(auth.userId, record.holding.stock, record);

    if (plan.records.length > 0) saveDB();
    return NextResponse.json({
      synced: plan.records.length,
      skipped: plan.skipped,
      errors: [...listErrors, ...plan.errors].slice(0, 10),
    });
  } catch (e) {
    console.error("股利同步失敗:", e.message);
    return NextResponse.json(
      { error: "同步失敗：" + e.message },
      { status: 500 },
    );
  }
}

export const POST = withLedgerWriteAudit(handlePOST);
