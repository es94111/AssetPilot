// @ts-nocheck
import { withLedgerWriteAudit } from "../../../../lib/ledgerContext";
import { NextResponse } from "next/server";
import { requireAuth } from "../../../../lib/apiHelpers";
import { getDB, queryAll, queryOne, saveDB } from "../../../../lib/db";
import { getStockSettings, calcStockTaxForTrade, normalizeDayTradeFlag } from "../../../../lib/stockHelpers";
import { normalizeStockMarket } from "../../../../lib/stockMarket";

async function handlePUT(request, { params }) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const { id } = await params;
  const body = await request.json().catch(() => ({}));
  const { name, currentPrice, stockType } = body;

  const s = queryOne("SELECT * FROM stocks WHERE id = ? AND user_id = ?", [
    id,
    auth.userId,
  ]);
  if (!s) return NextResponse.json({ error: "股票不存在" }, { status: 404 });

  const validTypes = ["stock", "etf", "warrant"];
  const type = validTypes.includes(stockType)
    ? stockType
    : s.stock_type || "stock";
  const typeChanged = type !== s.stock_type;
  const market = normalizeStockMarket(s.market);
  if (
    currentPrice != null &&
    (!Number.isFinite(Number(currentPrice)) || Number(currentPrice) < 0)
  ) {
    return NextResponse.json(
      { error: "股價必須為大於或等於 0 的數字" },
      { status: 400 },
    );
  }

  const db = getDB();
  db.run(
    "UPDATE stocks SET name = ?, current_price = ?, stock_type = ?, updated_at = ? WHERE id = ? AND user_id = ?",
    [
      name || s.name,
      currentPrice == null ? s.current_price : currentPrice,
      type,
      Date.now(),
      id,
      auth.userId,
    ],
  );

  let recalculated = 0;
  if (typeChanged) {
    const settings = getStockSettings(auth.userId);
    const historicalSells = queryAll(
      "SELECT id, date, shares, price, day_trade FROM stock_transactions WHERE user_id = ? AND stock_id = ? AND type = 'sell' AND COALESCE(tax_auto_calculated, 1) = 1",
      [auth.userId, id],
    );
    historicalSells.forEach((t) => {
      const newTax = calcStockTaxForTrade(
        t.shares, t.price, type, settings, market, normalizeDayTradeFlag(t.day_trade), t.date, s.symbol,
      );
      db.run("UPDATE stock_transactions SET tax = ? WHERE id = ?", [
        newTax,
        t.id,
      ]);
      recalculated += 1;
    });
  }
  saveDB();

  return NextResponse.json({ ok: true, recalculated });
}

async function handleDELETE(request, { params }) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const { id } = await params;
  const s = queryOne("SELECT id FROM stocks WHERE id = ? AND user_id = ?", [
    id,
    auth.userId,
  ]);
  if (!s) return NextResponse.json({ error: "股票不存在" }, { status: 404 });

  const db = getDB();
  db.run("DELETE FROM stock_transactions WHERE stock_id = ? AND user_id = ?", [
    id,
    auth.userId,
  ]);
  db.run("DELETE FROM stock_dividends WHERE stock_id = ? AND user_id = ?", [
    id,
    auth.userId,
  ]);
  db.run("DELETE FROM stocks WHERE id = ? AND user_id = ?", [id, auth.userId]);
  saveDB();

  return NextResponse.json({ ok: true });
}

export const PUT = withLedgerWriteAudit(handlePUT);
export const DELETE = withLedgerWriteAudit(handleDELETE);
