// @ts-nocheck
import { withLedgerWriteAudit } from "../../../lib/ledgerContext";
import { NextResponse } from "next/server";
import { requireAuth } from "../../../lib/apiHelpers";
import { getDB, queryAll, queryOne, saveDB } from "../../../lib/db";
import { uid } from "../../../lib/userDefaults";
import { normalizeDate } from "../../../lib/accountHelpers";
import {
  getStockSettings,
  calcStockFeeForTrade,
  calcStockTaxForTrade,
  canMarkDayTrade,
  hasQualifyingDayTradePurchase,
  hasValidDayTradeCoverageAfterChanges,
  normalizeDayTradeFlag,
} from "../../../lib/stockHelpers";
import { findWorsenedHolding, getSharesAtClose } from "../../../lib/stockHoldings";
import { isValidStockShareQuantity } from "../../../lib/stockMarket";

function hasManualCharge(value) {
  return value !== undefined && value !== null && value !== "";
}

function parseCharge(value, label) {
  const n = Number(value);
  if (!Number.isFinite(n) || n < 0) {
    throw new Error(`${label}不可為負或非數字`);
  }
  return n;
}

export async function GET(request) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const { searchParams } = new URL(request.url);
  const stockId = searchParams.get("stockId") || "";
  const page = searchParams.get("page") || "";
  const pageSize = searchParams.get("pageSize") || "";
  const dateFrom = searchParams.get("dateFrom") || "";
  const dateTo = searchParams.get("dateTo") || "";
  const sortBy = searchParams.get("sortBy") || "";
  const sortDir = searchParams.get("sortDir") || "";

  let whereSql = "WHERE st.user_id = ?";
  const params = [auth.userId];
  if (stockId) {
    whereSql += " AND st.stock_id = ?";
    params.push(stockId);
  }
  if (dateFrom) {
    whereSql += " AND st.date >= ?";
    params.push(normalizeDate(dateFrom));
  }
  if (dateTo) {
    whereSql += " AND st.date <= ?";
    params.push(normalizeDate(dateTo));
  }

  const validSortCols = {
    date: "st.date",
    type: "st.type",
    symbol: "s.symbol",
    shares: "st.shares",
    price: "st.price",
    fee: "st.fee",
    tax: "st.tax",
    subtotal: "(st.shares * st.price)",
  };
  const dir = sortDir === "asc" ? "ASC" : "DESC";
  const sortCol = validSortCols[sortBy] || "st.date";
  // 最後用 id 決定順序，換頁時才不會重複或漏掉。
  const orderSql = ` ORDER BY ${sortCol} ${dir}, st.created_at DESC, st.id DESC`;

  if (page && pageSize) {
    const p = Math.max(1, parseInt(page));
    const ps = Math.max(1, Math.min(9999, parseInt(pageSize)));
    const countRow = queryOne(
      `SELECT COUNT(*) as cnt FROM stock_transactions st ${whereSql}`,
      params,
    );
    const total = countRow ? countRow.cnt : 0;
    const totalPages = Math.ceil(total / ps);
    const dataSql = `SELECT st.*, s.symbol, s.name as stock_name, s.market, s.currency FROM stock_transactions st LEFT JOIN stocks s ON st.stock_id = s.id AND s.user_id = st.user_id ${whereSql}${orderSql} LIMIT ? OFFSET ?`;
    const data = queryAll(dataSql, [...params, ps, (p - 1) * ps]);
    return NextResponse.json({ data, total, page: p, totalPages });
  }

  const sql = `SELECT st.*, s.symbol, s.name as stock_name, s.market, s.currency FROM stock_transactions st LEFT JOIN stocks s ON st.stock_id = s.id AND s.user_id = st.user_id ${whereSql}${orderSql}`;
  return NextResponse.json(queryAll(sql, params));
}

async function handlePOST(request) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const body = await request.json().catch(() => ({}));
  const { stockId, type, shares, price, fee, tax, accountId, note } = body;
  const date = normalizeDate(body.date);

  if (!stockId || !date || !type || !shares || !price) {
    return NextResponse.json({ error: "必填欄位未填" }, { status: 400 });
  }
  if (!["buy", "sell"].includes(type)) {
    return NextResponse.json({ error: "交易類型無效" }, { status: 400 });
  }
  const shareNum = Number(shares);
  const priceNum = Number(price);
  if (!Number.isFinite(shareNum) || !(shareNum > 0))
    return NextResponse.json({ error: "股數必須為正數" }, { status: 400 });
  if (!Number.isFinite(priceNum) || !(priceNum > 0))
    return NextResponse.json({ error: "價格必須為正數" }, { status: 400 });
  const feeProvided = hasManualCharge(fee);
  const taxProvided = hasManualCharge(tax);
  let manualFee = 0;
  let manualTax = 0;
  try {
    if (feeProvided) manualFee = parseCharge(fee, "手續費");
    if (taxProvided) manualTax = parseCharge(tax, "稅費");
  } catch (e) {
    return NextResponse.json({ error: e.message }, { status: 400 });
  }

  const stock = queryOne(
    "SELECT id, symbol, stock_type, market FROM stocks WHERE id = ? AND user_id = ?",
    [stockId, auth.userId],
  );
  if (!stock)
    return NextResponse.json({ error: "股票不存在" }, { status: 400 });
  if (!isValidStockShareQuantity(shareNum, stock.market))
    return NextResponse.json({ error: "股數必須為整數" }, { status: 400 });

  // 現股當沖僅適用台股股票類型（證券交易稅條例第 2 條之 2）；ETF／權證不適用。
  const dayTrade = normalizeDayTradeFlag(body.dayTrade);
  if (dayTrade && !canMarkDayTrade(stock.stock_type, stock.market, date)) {
    return NextResponse.json(
      { error: "現股當沖僅適用台股一般股票（ETF／權證不適用）" },
      { status: 400 },
    );
  }
  if (dayTrade && type !== "sell") {
    return NextResponse.json(
      { error: "現股當沖標記僅適用於賣出交易" },
      { status: 400 },
    );
  }

  let selectedAccount = null;
  if (accountId) {
    selectedAccount = queryOne(
      "SELECT id, category, account_type FROM accounts WHERE id = ? AND user_id = ?",
      [accountId, auth.userId],
    );
    if (!selectedAccount)
      return NextResponse.json(
        { error: "帳戶不存在或無權限" },
        { status: 400 },
      );
  }
  if (dayTrade && selectedAccount?.category !== "securities" && selectedAccount?.account_type !== "證券帳戶") {
    return NextResponse.json(
      { error: "現股當沖需指定證券帳戶類型的帳戶" },
      { status: 400 },
    );
  }
  if (
    dayTrade &&
    !hasQualifyingDayTradePurchase(
      auth.userId,
      stockId,
      date,
      shareNum,
      String(accountId || ""),
    )
  ) {
    return NextResponse.json(
      { error: "現股當沖需有同帳戶、同日、同標的且股數足夠的現款買進交易" },
      { status: 400 },
    );
  }

  if (type === "sell") {
    const sharesAt = getSharesAtClose(auth.userId, stockId, date);
    if (sharesAt < shareNum) {
      return NextResponse.json(
        { error: `賣出股數不可超過 ${date} 當下持有 (${sharesAt} 股)` },
        { status: 400 },
      );
    }
    const conflict = findWorsenedHolding(auth.userId, [String(stockId)], {
      addedTrades: [{ stock_id: String(stockId), date, type, shares: shareNum, price: priceNum }],
    });
    if (conflict) {
      return NextResponse.json(
        { error: `此交易會造成 ${conflict.date} 持有量為負 (預期 ${conflict.shares} 股)` },
        { status: 400 },
      );
    }
  }

  const taxAutoCalc =
    body.tax === undefined || body.tax === null || body.tax === "" ? 1 : 0;
  const settings = getStockSettings(auth.userId);
  const finalFee = feeProvided
    ? manualFee
    : calcStockFeeForTrade(
        shares,
        price,
        settings,
        stock.market || "TW",
      );
  const finalTax =
    type === "sell"
      ? taxProvided
        ? manualTax
        : calcStockTaxForTrade(
            shares,
            price,
            stock.stock_type || "stock",
            settings,
            stock.market || "TW",
            dayTrade,
            date,
            stock.symbol,
          )
      : taxProvided
        ? manualTax
        : 0;
  const id = uid();
  if (
    type === "sell" &&
    !hasValidDayTradeCoverageAfterChanges(auth.userId, [
      {
        id,
        stockId: String(stockId),
        date,
        type,
        shares: shareNum,
        price: priceNum,
        accountId: String(accountId || ""),
        dayTrade,
      },
    ])
  ) {
    return NextResponse.json(
      { error: "此賣出會使同日現股當沖賣出超出現款買進股數" },
      { status: 400 },
    );
  }
  const db = getDB();
  db.run(
    "INSERT INTO stock_transactions (id,user_id,stock_id,date,type,shares,price,fee,tax,account_id,note,created_at,tax_auto_calculated,day_trade) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
    [
      id,
      auth.userId,
      stockId,
      date,
      type,
      shareNum,
      priceNum,
      finalFee,
      finalTax,
      accountId || "",
      note || "",
      Date.now(),
      taxAutoCalc,
      dayTrade ? 1 : 0,
    ],
  );
  saveDB();

  return NextResponse.json({ id }, { status: 201 });
}

export const POST = withLedgerWriteAudit(handlePOST);
