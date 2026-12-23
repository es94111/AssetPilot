// @ts-nocheck
import { withLedgerWriteAudit } from "../../../../lib/ledgerContext";
import { NextResponse } from "next/server";
import { requireAuth } from "../../../../lib/apiHelpers";
import { getDB, queryAll, queryOne, saveDB } from "../../../../lib/db";
import { uid } from "../../../../lib/userDefaults";
import { normalizeDate } from "../../../../lib/accountHelpers";
import {
  writeOperationAudit,
  isValidIso8601Date,
} from "../../../../lib/auditHelpers";
import { getRequestIpFromHeaders } from "../../../../lib/loginHelpers";
import {
  DRIP_SYNTH_NOTE_PREFIX,
  makeDividendHash,
  validateDripInput,
} from "../../../../lib/stockHelpers";
import { inferStockType } from "../../../../lib/twseFetchNext";
import {
  isValidStockSymbol,
  normalizeStockMarket,
  normalizeStockSymbol,
  stockCurrency,
} from "../../../../lib/stockMarket";

const CSV_IMPORT_MAX_ROWS = 20000;

const importLocks = new Set();
const importProgress = new Map();

function cell(row, ...keys) {
  for (const key of keys) {
    if (row[key] != null && row[key] !== "") return row[key];
  }
  return "";
}

function resolveImportedTransactionId(value) {
  const candidate = String(value ?? "").trim();
  if (/^[a-f0-9]{32}$/i.test(candidate) && !queryOne("SELECT id FROM stock_transactions WHERE id = ?", [candidate])) {
    return candidate;
  }
  return uid();
}

function parseImportedCreatedAt(value, columnPresent = false) {
  const raw = String(value ?? "").trim();
  if (!raw) return columnPresent ? null : Date.now();
  const parsed = Number(raw);
  return Number.isSafeInteger(parsed) && parsed >= 0 ? parsed : Date.now();
}

function acquireImportLock(userId) {
  if (importLocks.has(userId)) return false;
  importLocks.add(userId);
  return true;
}

function releaseImportLock(userId) {
  importLocks.delete(userId);
}

async function handlePOST(request) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const body = await request.json().catch(() => ({}));
  const { rows } = body;

  if (!Array.isArray(rows) || rows.length === 0) {
    return NextResponse.json({ error: "沒有資料" }, { status: 400 });
  }
  if (rows.length > CSV_IMPORT_MAX_ROWS) {
    return NextResponse.json(
      { error: `單次最多匯入 ${CSV_IMPORT_MAX_ROWS} 筆，請分批上傳` },
      { status: 413 },
    );
  }

  if (!acquireImportLock(auth.userId)) {
    return NextResponse.json(
      {
        error: "IMPORT_IN_PROGRESS",
        message: "您已有匯入進行中，請稍候完成後再試",
      },
      { status: 409 },
    );
  }

  importProgress.set(auth.userId, {
    processed: 0,
    total: rows.length,
    phase: "parsing",
    startedAt: Date.now(),
    completedAt: null,
  });

  let imported = 0;
  let skipped = 0;
  const errors = [];
  let txStarted = false;
  let failureStage = null;
  const db = getDB();

  try {
    failureStage = "validating";
    const existing = queryAll(
      `SELECT sd.date, sd.cash_dividend, sd.stock_dividend_shares, s.symbol, s.market
       FROM stock_dividends sd JOIN stocks s ON sd.stock_id = s.id AND s.user_id = sd.user_id WHERE sd.user_id = ?`,
      [auth.userId],
    );
    const existingHashes = new Set();
    existing.forEach((d) => {
      existingHashes.add(
        makeDividendHash(
          d.date,
          d.symbol,
          d.cash_dividend,
          d.stock_dividend_shares,
          d.market,
        ),
      );
    });
    const batchHashes = new Set();

    const securityAccounts = queryAll(
      "SELECT id, name FROM accounts WHERE user_id = ? AND (account_type = 'securities' OR icon = 'fa-chart-line' OR LOWER(name) LIKE '%證券%')",
      [auth.userId],
    );

    db.run("BEGIN");
    txStarted = true;
    failureStage = "writing";

    rows.forEach((row, idx) => {
      const rawDate = cell(row, "date", "日期");
      const market = normalizeStockMarket(cell(row, "market", "市場"));
      const symbol = normalizeStockSymbol(
        cell(row, "symbol", "股票代號"),
        market,
      );
      const stockName = cell(row, "name", "股票名稱");
      const stockType = cell(row, "stockType", "stock_type", "股票類型");
      const currency = stockCurrency(market);
      const cashDividend = cell(row, "cashDividend", "現金股利");
      const stockDividend = cell(row, "stockDividend", "股票股利");
      const reinvestRaw = cell(row, "reinvest", "再投資");
      const reinvestSharesRaw = cell(row, "reinvestShares", "再投資股數");
      const reinvestPriceRaw = cell(row, "reinvestPrice", "再投資價格");
      const stockDividendTxCreatedAtKeys = ["stockDividendTxCreatedAt", "股票股利 FIFO 排序時間"];
      const reinvestTxCreatedAtKeys = ["reinvestTxCreatedAt", "再投資 FIFO 排序時間"];
      const hasStockDividendTxCreatedAtColumn = stockDividendTxCreatedAtKeys.some((key) => Object.hasOwn(row, key));
      const hasReinvestTxCreatedAtColumn = reinvestTxCreatedAtKeys.some((key) => Object.hasOwn(row, key));
      const stockDividendTxCreatedAtRaw = cell(row, ...stockDividendTxCreatedAtKeys);
      const reinvestTxCreatedAtRaw = cell(row, ...reinvestTxCreatedAtKeys);
      const stockDividendTxIdRaw = cell(row, "stockDividendTxId", "股票股利 FIFO 排序識別碼");
      const reinvestTxIdRaw = cell(row, "reinvestTxId", "再投資 FIFO 排序識別碼");
      const accountName = cell(row, "accountName", "帳戶");
      const note = cell(row, "note", "備註");
      if (!rawDate || !symbol || !isValidStockSymbol(symbol, market)) {
        errors.push({
          row: idx + 2,
          reason: `略過不完整資料（${symbol || "?"}）`,
        });
        skipped++;
        return;
      }
      const date = isValidIso8601Date(rawDate)
        ? rawDate
        : normalizeDate(rawDate);
      if (!date || !isValidIso8601Date(date)) {
        errors.push({ row: idx + 2, reason: "日期格式必須為 YYYY-MM-DD" });
        skipped++;
        return;
      }
      const cash =
        cashDividend == null || String(cashDividend).trim() === ""
          ? 0
          : Number(cashDividend);
      const stock_d =
        stockDividend == null || String(stockDividend).trim() === ""
          ? 0
          : Number(stockDividend);
      if (
        !Number.isFinite(cash) ||
        !Number.isFinite(stock_d) ||
        cash < 0 ||
        stock_d < 0
      ) {
        errors.push({
          row: idx + 2,
          reason: "股利數值必須為有限且不可為負的數值",
        });
        skipped++;
        return;
      }
      if (!cash && !stock_d) {
        errors.push({
          row: idx + 2,
          reason: `現金股利與股票股利至少填一項（${symbol} ${date}）`,
        });
        skipped++;
        return;
      }
      if (cash > 0 && !accountName) {
        errors.push({ row: idx + 2, reason: "現金股利 > 0 時必填帳戶" });
        skipped++;
        return;
      }

      let stock = queryOne(
        "SELECT * FROM stocks WHERE user_id = ? AND market = ? AND symbol = ?",
        [auth.userId, market, symbol],
      );
      const h = makeDividendHash(date, symbol, cash, stock_d, market);
      if (existingHashes.has(h) || batchHashes.has(h)) {
        skipped++;
        return;
      }

      // 股利再投資（DRIP）：驗證必須先於新增持倉，避免無效 CSV 列留下空股票。
      const reinvestShares =
        reinvestSharesRaw == null || String(reinvestSharesRaw).trim() === ""
          ? 0
          : Number(reinvestSharesRaw);
      const reinvestPrice =
        reinvestPriceRaw == null || String(reinvestPriceRaw).trim() === ""
          ? 0
          : Number(reinvestPriceRaw);
      let drip;
      try {
        drip = validateDripInput({
          reinvest: reinvestRaw,
          cashDividend: cash,
          reinvestShares,
          reinvestPrice,
          market,
        });
      } catch (e) {
        errors.push({
          row: idx + 2,
          reason: e.message,
        });
        skipped++;
        return;
      }

      let accountId = "";
      if (accountName) {
        const acc = queryOne(
          "SELECT id FROM accounts WHERE user_id = ? AND name = ?",
          [auth.userId, accountName],
        );
        if (acc) accountId = acc.id;
      }

      let synthAccountId = accountId;
      if (stock_d > 0 && !synthAccountId) {
        const lastBuy = stock
          ? queryOne(
              `SELECT st.account_id FROM stock_transactions st
               JOIN accounts a ON a.id = st.account_id AND a.user_id = st.user_id
               WHERE st.user_id = ? AND st.stock_id = ? AND st.type = 'buy'
                 AND st.account_id IS NOT NULL AND st.account_id != ''
               ORDER BY st.date DESC, st.created_at DESC NULLS LAST, st.id DESC LIMIT 1`,
              [auth.userId, stock.id],
            )
          : null;
        if (lastBuy?.account_id) {
          synthAccountId = lastBuy.account_id;
        } else if (securityAccounts.length === 1) {
          synthAccountId = securityAccounts[0].id;
        } else if (securityAccounts.length > 1) {
          errors.push({
            row: idx + 2,
            reason:
              "純股票股利合成交易無法判定所屬帳戶，請於 CSV 帳戶欄位明示",
          });
          skipped++;
          return;
        }
      }

      // All validation and duplicate checks passed; only now create/update stock data.
      if (!stock) {
        const sid = uid();
        const inferredType =
          stockType || (market === "TW" ? inferStockType(symbol) : "stock");
        const fallbackName =
          (stockName && String(stockName).trim()) || "（未命名）";
        db.run(
          "INSERT INTO stocks (id, user_id, symbol, market, name, current_price, stock_type, currency, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
          [
            sid,
            auth.userId,
            symbol,
            market,
            fallbackName,
            0,
            inferredType,
            currency,
            Date.now(),
          ],
        );
        stock = queryOne("SELECT * FROM stocks WHERE id = ?", [sid]);
      } else if (stock.name === symbol && stockName && stockName !== symbol) {
        db.run("UPDATE stocks SET name = ? WHERE id = ?", [
          stockName,
          stock.id,
        ]);
      }
      batchHashes.add(h);

      const dividendId = uid();
      const stockDividendTxCreatedAt = parseImportedCreatedAt(
        stockDividendTxCreatedAtRaw,
        hasStockDividendTxCreatedAtColumn,
      );
      const reinvestTxCreatedAt = parseImportedCreatedAt(
        reinvestTxCreatedAtRaw,
        hasReinvestTxCreatedAtColumn,
      );
      if (stock_d > 0) {
        const synthNote = "[SYNTH] 股票股利配發 " + (note || "");
        db.run(
          "INSERT INTO stock_transactions (id, user_id, stock_id, type, date, shares, price, fee, tax, account_id, note, created_at, linked_dividend_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
          [
            resolveImportedTransactionId(stockDividendTxIdRaw),
            auth.userId,
            stock.id,
            "buy",
            date,
            stock_d,
            0,
            0,
            0,
            synthAccountId || "",
            synthNote,
            stockDividendTxCreatedAt,
            dividendId,
          ],
        );
      }

      if (Number(drip.reinvest)) {
        const dripNote = `${DRIP_SYNTH_NOTE_PREFIX} | 每股 $${drip.reinvestPrice} ${note || ""}`.trim();
        db.run(
          "INSERT INTO stock_transactions (id, user_id, stock_id, type, date, shares, price, fee, tax, account_id, note, created_at, linked_dividend_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
          [
            resolveImportedTransactionId(reinvestTxIdRaw),
            auth.userId,
            stock.id,
            "buy",
            date,
            drip.reinvestShares,
            drip.reinvestPrice,
            0,
            0,
            accountId || "",
            dripNote,
            reinvestTxCreatedAt,
            dividendId,
          ],
        );
      }

      db.run(
        "INSERT INTO stock_dividends (id, user_id, stock_id, date, cash_dividend, stock_dividend_shares, account_id, note, created_at, reinvest, reinvest_shares, reinvest_price) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
        [
          dividendId,
          auth.userId,
          stock.id,
          date,
          cash,
          stock_d,
          accountId || null,
          note || "",
          Date.now(),
          drip.reinvest ? 1 : 0,
          drip.reinvestShares,
          drip.reinvestPrice,
        ],
      );
      imported++;

      if ((idx + 1) % 500 === 0) {
        const cur = importProgress.get(auth.userId);
        if (cur)
          importProgress.set(auth.userId, {
            ...cur,
            processed: idx + 1,
            phase: "writing",
          });
      }
    });

    failureStage = "finalizing";
    db.run("COMMIT");
    saveDB();

    const completedEntry = importProgress.get(auth.userId) || {};
    importProgress.set(auth.userId, {
      ...completedEntry,
      processed: rows.length,
      phase: "finalizing",
      completedAt: Date.now(),
    });
    setTimeout(() => importProgress.delete(auth.userId), 5000);

    writeOperationAudit({
      userId: auth.userId,
      role: "user",
      action: "import_stock_dividends",
      ipAddress: getRequestIpFromHeaders(request.headers) || "",
      userAgent: request.headers.get("user-agent") || "",
      result: "success",
      isAdminOperation: false,
      metadata: {
        rows: rows.length,
        imported,
        skipped,
        errors: errors.length,
        warnings: 0,
      },
    });

    return NextResponse.json({
      imported,
      skipped,
      errors: errors.slice(0, 50),
      warnings: [],
    });
  } catch (e) {
    if (txStarted) {
      try {
        db.run("ROLLBACK");
      } catch (_) {
        /* noop */
      }
    }
    importProgress.set(auth.userId, {
      processed: 0,
      total: rows.length,
      phase: "finalizing",
      startedAt: Date.now(),
      completedAt: Date.now(),
    });
    setTimeout(() => importProgress.delete(auth.userId), 5000);

    writeOperationAudit({
      userId: auth.userId,
      role: "user",
      action: "import_stock_dividends",
      ipAddress: getRequestIpFromHeaders(request.headers) || "",
      userAgent: request.headers.get("user-agent") || "",
      result: "failed",
      isAdminOperation: false,
      metadata: {
        rows: rows.length,
        failure_stage: failureStage || "unknown",
        failure_reason: String(e?.message || e).slice(0, 200),
      },
    });

    return NextResponse.json(
      {
        error: "匯入失敗",
        message: String(e?.message || e),
        failedAt: failureStage || "unknown",
      },
      { status: 500 },
    );
  } finally {
    releaseImportLock(auth.userId);
  }
}

export const POST = withLedgerWriteAudit(handlePOST);
