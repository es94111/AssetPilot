// @ts-nocheck
import { withLedgerWriteAudit } from "../../../lib/ledgerContext";
import { NextResponse } from "next/server";
import crypto from "crypto";
import { requireAuth } from "../../../lib/apiHelpers";
import { getDB, queryOne, queryAll, saveDB } from "../../../lib/db";
import { normalizeDate } from "../../../lib/accountHelpers";
import { listStockRecurringStops } from "../../../lib/stockRecurringStop";
import { todayInUserTz } from "../../../lib/userTime";

function uid() {
  return crypto.randomUUID().replace(/-/g, "");
}

export async function GET(request) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const rows = queryAll(
    `SELECT sr.*, s.symbol, s.name as stock_name, s.market, s.currency
     FROM stock_recurring sr
     LEFT JOIN stocks s ON sr.stock_id = s.id AND s.user_id = sr.user_id
     WHERE sr.user_id = ?
     ORDER BY sr.start_date DESC, sr.created_at DESC`,
    [auth.userId],
  );
  const stops = listStockRecurringStops(auth.userId, todayInUserTz(auth.userTimezone));
  return NextResponse.json(
    rows.map((r) => ({
      ...r,
      market: r.market || "TW",
      currency: r.currency || "TWD",
      stockId: r.stock_id,
      accountId: r.account_id,
      startDate: r.start_date,
      isActive: !!r.is_active,
      lastGenerated: r.last_generated,
      stockName: r.stock_name,
      lastBoughtDate: stops.get(r.id)?.lastBoughtDate ?? null,
      stopReason: stops.get(r.id)?.stop?.reason ?? null,
      stopSince: stops.get(r.id)?.stop?.since ?? null,
    })),
  );
}

async function handlePOST(request) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const body = await request.json().catch(() => ({}));
  const {
    stockId,
    amount,
    frequency,
    startDate: rawStartDate,
    accountId,
    note,
  } = body;
  const startDate = normalizeDate(rawStartDate);
  const nAmount = Number(amount);
  const validFreq = ["daily", "weekly", "monthly", "yearly"];
  if (
    !stockId ||
    !Number.isFinite(nAmount) ||
    !(nAmount > 0) ||
    !startDate ||
    !validFreq.includes(frequency)
  ) {
    return NextResponse.json({ error: "欄位格式不正確" }, { status: 400 });
  }
  const stock = queryOne("SELECT id FROM stocks WHERE id = ? AND user_id = ?", [
    stockId,
    auth.userId,
  ]);
  if (!stock)
    return NextResponse.json({ error: "股票不存在" }, { status: 400 });
  if (accountId) {
    const account = queryOne(
      "SELECT id FROM accounts WHERE id = ? AND user_id = ?",
      [accountId, auth.userId],
    );
    if (!account)
      return NextResponse.json(
        { error: "帳戶不存在或無權限" },
        { status: 400 },
      );
  }

  const id = uid();
  const now = Date.now();
  getDB().run(
    "INSERT INTO stock_recurring (id, user_id, stock_id, amount, frequency, start_date, account_id, note, is_active, last_generated, created_at, updated_at) VALUES (?,?,?,?,?,?,?,?,1,NULL,?,?)",
    [
      id,
      auth.userId,
      stockId,
      nAmount,
      frequency,
      startDate,
      accountId || "",
      note || "",
      now,
      now,
    ],
  );
  saveDB();
  return NextResponse.json({ id });
}

export const POST = withLedgerWriteAudit(handlePOST);
