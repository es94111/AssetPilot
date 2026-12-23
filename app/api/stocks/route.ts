// @ts-nocheck
import { withLedgerWriteAudit } from "../../../lib/ledgerContext";
import Decimal from "decimal.js";
import { NextResponse } from "next/server";
import { requireAuth } from "../../../lib/apiHelpers";
import { getDB, queryAll, queryOne, saveDB } from "../../../lib/db";
import { getExchangeRateToTwd } from "../../../lib/accountHelpers";
import { todayInUserTz } from "../../../lib/userTime";
import { uid } from "../../../lib/userDefaults";
import {
  isValidStockSymbol,
  normalizeStockMarket,
  normalizeStockSymbol,
  stockCurrency,
} from "../../../lib/stockMarket";
import { calcFifoLots, roundHalfCeil, withUnbookedStockDividends } from "../../../lib/moneyDecimal";
import {
  getStockSettings,
  calcStockFeeForTrade,
  calcStockTaxForTrade,
} from "../../../lib/stockHelpers";
import { inferStockType } from "../../../lib/twseFetchNext";

export async function GET(request) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const stockSettings = getStockSettings(auth.userId);
  const today = todayInUserTz(auth.userTimezone);
  const stocks = queryAll(
    "SELECT * FROM stocks WHERE user_id = ? ORDER BY symbol",
    [auth.userId],
  );

  const result = stocks.map((s) => {
    const txs = queryAll(
      "SELECT * FROM stock_transactions WHERE stock_id = ? AND user_id = ? ORDER BY date, created_at, id",
      [s.id, auth.userId],
    );
    const divs = queryAll(
      "SELECT * FROM stock_dividends WHERE stock_id = ? AND user_id = ? ORDER BY date DESC",
      [s.id, auth.userId],
    );

    const fifo = calcFifoLots(withUnbookedStockDividends(txs, divs));
    const market = normalizeStockMarket(s.market);
    const currency = stockCurrency(market);
    const fxRateToTwd = getExchangeRateToTwd(auth.userId, currency);

    const totalShares = fifo.totalShares.toNumber();
    const totalCost = fifo.totalCost;
    // 金額全部用十進位計算，剛好在整數或半分邊界時才不會少 1 元或 1 分。
    const avgCost = totalShares > 0 ? totalCost.div(totalShares) : new Decimal(0);
    const currentPrice = Number(s.current_price || 0);
    // 賣超的舊帳沒有市值，和儀表板、報表信相同。它不列在持股裡，算成負的會讓總市值和看得到的對不起來。
    const marketValue = new Decimal(Math.max(0, totalShares)).times(currentPrice);
    const estSellFee = calcStockFeeForTrade(totalShares, currentPrice, stockSettings, market);
    const estSellTax = calcStockTaxForTrade(
      totalShares,
      currentPrice,
      s.stock_type,
      stockSettings,
      market,
      false,
      today,
      s.symbol,
    );
    const estimatedNet = marketValue.minus(estSellFee).minus(estSellTax);
    const estimatedProfit = estimatedNet.minus(totalCost);
    const returnRate = totalCost.gt(0) ? estimatedProfit.div(totalCost).times(100) : new Decimal(0);
    const totalDividend = divs.reduce(
      (sum, d) => sum.plus(Number(d.cash_dividend || 0)),
      new Decimal(0),
    );
    const isDelisted = !!s.delisted;
    const dividendMonths = Array.from(
      new Set(
        divs
          .filter(
            (d) =>
              Number(d.cash_dividend || 0) > 0 ||
              Number(d.stock_dividend_shares || 0) > 0,
          )
          .map((d) => Number(String(d.date || "").slice(5, 7))),
      ),
    )
      .filter((m) => m >= 1 && m <= 12)
      .sort((a, b) => a - b);

    return {
      ...s,
      market,
      currency,
      fxRateToTwd,
      totalShares,
      avgCost: roundHalfCeil(avgCost, 2),
      totalCost: roundHalfCeil(totalCost, 2),
      totalCostTwd: roundHalfCeil(totalCost.times(fxRateToTwd)),
      marketValue: roundHalfCeil(marketValue, 2),
      marketValueTwd: roundHalfCeil(marketValue.times(fxRateToTwd)),
      estSellFee,
      estSellTax,
      estimatedNet: roundHalfCeil(estimatedNet, 2),
      estimatedProfit: roundHalfCeil(estimatedProfit, 2),
      estimatedProfitTwd: roundHalfCeil(estimatedProfit.times(fxRateToTwd)),
      returnRate: roundHalfCeil(returnRate, 2),
      realizedPL: roundHalfCeil(fifo.realizedPL, 2),
      totalDividend: roundHalfCeil(totalDividend, 2),
      totalDividendTwd: roundHalfCeil(totalDividend.times(fxRateToTwd)),
      dividendMonths,
      currentPrice,
      updatedAt: s.updated_at,
      stockType: s.stock_type,
      delisted: isDelisted,
      lastQuotedAt: s.updated_at,
      priceSource: isDelisted ? "frozen" : null,
    };
  });

  const totalMarketValue = result.reduce(
    (sum, x) => sum + (x.marketValueTwd || 0),
    0,
  );
  const totalCostSum = result.reduce(
    (sum, x) => sum + (x.totalCostTwd || 0),
    0,
  );
  const totalPL = totalMarketValue - totalCostSum;
  const totalDividendTwd = result.reduce(
    (sum, x) => sum + (x.totalDividendTwd || 0),
    0,
  );
  const totalReturnRate =
    totalCostSum > 0
      ? Math.round((totalPL / totalCostSum) * 10000) / 100
      : null;
  const portfolioSummary = {
    totalMarketValue: Math.round(totalMarketValue),
    totalCost: Math.round(totalCostSum),
    totalPL: Math.round(totalPL),
    totalDividendTwd: Math.round(totalDividendTwd),
    totalReturnRate,
  };

  return NextResponse.json({ stocks: result, portfolioSummary });
}

async function handlePOST(request) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const body = await request.json().catch(() => ({}));
  const market = normalizeStockMarket(body.market);
  const symbol = normalizeStockSymbol(body.symbol, market);
  const { name, stockType } = body;

  if (!symbol)
    return NextResponse.json({ error: "股票代號為必填" }, { status: 400 });
  if (!isValidStockSymbol(symbol, market)) {
    return NextResponse.json(
      {
        error:
          market === "US"
            ? "美股代號格式不正確"
            : "台股代號格式不正確（限 1-8 字 ASCII 數字 / 字母）",
      },
      { status: 400 },
    );
  }

  const dup = queryOne(
    "SELECT id FROM stocks WHERE user_id = ? AND market = ? AND symbol = ?",
    [auth.userId, market, symbol],
  );
  if (dup)
    return NextResponse.json({ error: "此股票代號已存在" }, { status: 400 });

  const validTypes = ["stock", "etf", "warrant"];
  const type = validTypes.includes(stockType)
    ? stockType
    : market === "TW"
      ? inferStockType(symbol)
      : "stock";
  const currency = stockCurrency(market);
  const finalName = (name && String(name).trim()) || "（未命名）";
  const id = uid();

  const db = getDB();
  db.run(
    "INSERT INTO stocks (id, user_id, symbol, market, name, current_price, stock_type, currency, updated_at) VALUES (?,?,?,?,?,0,?,?,?)",
    [
      id,
      auth.userId,
      symbol,
      market,
      finalName,
      type,
      currency,
      Date.now(),
    ],
  );
  saveDB();

  return NextResponse.json(
    { id, market, currency, stockType: type },
    { status: 201 },
  );
}

export const POST = withLedgerWriteAudit(handlePOST);
