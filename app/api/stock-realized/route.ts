// @ts-nocheck
import { NextResponse } from "next/server";
import { requireAuth } from "../../../lib/apiHelpers";
import { queryAll } from "../../../lib/db";
import { getExchangeRateToTwd } from "../../../lib/accountHelpers";
import { calcFifoLots } from "../../../lib/moneyDecimal";
import { normalizeStockMarket, stockCurrency } from "../../../lib/stockMarket";

function roundStockMoney(value, currency) {
  const precision = currency === "TWD" ? 1 : 100;
  return Math.round(value * precision) / precision;
}

export async function GET(request) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const { searchParams } = new URL(request.url);
  const stockId = searchParams.get("stockId") || "";

  let stocks = queryAll("SELECT * FROM stocks WHERE user_id = ?", [
    auth.userId,
  ]);
  if (stockId) stocks = stocks.filter((s) => s.id === stockId);

  const realized = [];
  stocks.forEach((s) => {
    const txs = queryAll(
      "SELECT * FROM stock_transactions WHERE stock_id = ? AND user_id = ? ORDER BY date, created_at, id",
      [s.id, auth.userId],
    );
    const market = normalizeStockMarket(s.market);
    const currency = stockCurrency(market);
    const fxRateToTwd = getExchangeRateToTwd(auth.userId, currency);
    calcFifoLots(txs).sellEntries.forEach((entry) => {
      const t = entry.tx;
      realized.push({
        id: t.id,
        date: t.date,
        stockId: s.id,
        market,
        currency,
        symbol: s.symbol,
        name: s.name,
        shares: t.shares,
        sellPrice: t.price,
        fee: t.fee || 0,
        tax: t.tax || 0,
        sellRevenue: roundStockMoney(entry.sellRevenue.toNumber(), currency),
        costPerShare: Math.round(entry.costPerShare.toNumber() * 100) / 100,
        totalCost: roundStockMoney(entry.totalCost.toNumber(), currency),
        realizedPL: roundStockMoney(entry.realizedPL.toNumber(), currency),
        returnRate: Math.round(entry.returnRate.toNumber() * 100) / 100,
        realizedPLTwd: Math.round(entry.realizedPL.toNumber() * fxRateToTwd),
      });
    });
  });

  realized.sort((a, b) => b.date.localeCompare(a.date));
  return NextResponse.json(realized);
}
