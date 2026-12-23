import { withLedgerWriteAudit } from '../../../../lib/ledgerContext';
import { NextRequest, NextResponse } from "next/server";
import { requireAuth } from "../../../../lib/apiHelpers";
import { getDB, queryAll, queryOne, saveDB } from "../../../../lib/db";
import { lockInvoiceChanges } from "../../../../lib/invoiceStore";
import { normalizeDate } from "../../../../lib/accountHelpers";
import { CategoryNames } from "../../../../lib/transactionImportCategories";
import { importedTwdAmount } from "../../../../lib/transactionImportAmount";
import { uid } from "../../../../lib/userDefaults";
import { createTag, findTagByName, setTransactionTags } from "../../../../lib/transactionTags";
import { tagNameKey, parseTagCell, validateTagName, TAGGABLE_TYPES, TAG_DEFAULT_COLOR, TAG_MAX_PER_TRANSACTION } from "../../../../lib/transactionTagRules";
import {
  auditActor,
  writeOperationAudit,
  makeTxHash,
} from "../../../../lib/auditHelpers";
import { getRequestIpFromHeaders } from "../../../../lib/loginHelpers";

const CSV_IMPORT_MAX_ROWS = 20000;
import { importLocks, importProgress } from "@/lib/transactionImportState";

type ImportPhase =
  | "parsing"
  | "validating"
  | "auto_create"
  | "writing"
  | "pairing"
  | "finalizing";
type TransactionType = "income" | "expense" | "transfer_out" | "transfer_in";
type ImportCellValue =
  | string
  | number
  | boolean
  | null
  | undefined
  | Record<string, unknown>
  | unknown[];
type ImportTransactionRow = Record<string, ImportCellValue>;

interface ImportTransactionsRequest {
  rows?: ImportTransactionRow[];
  autoCreate?: boolean;
}

interface ImportError {
  row: number;
  reason: string;
}

interface ImportWarning extends ImportError {
  type: string;
}

interface TransactionImportResult {
  imported: number;
  skipped: number;
  errors: ImportError[];
  warnings: ImportWarning[];
  created: { categories: string[]; accounts: string[] };
  unknownColumns: string[];
}

interface CategoryLookupRow {
  id: string;
  name: string;
  type: string;
  parent_id?: string | null;
}

interface AccountLookupRow {
  id: string;
  name: string;
}

interface ExistingTransactionRow {
  date: string;
  type: string;
  category_id: string | null;
  amount: number | string;
  account_id: string | null;
  note: string | null;
}

interface ParsedTransactionImportRow {
  idx: number;
  dbType: TransactionType;
  date: string;
  amt: number;
  catId: string;
  accId: string;
  note: string;
  currency: string;
  originalAmount: number;
  fxRate: string;
  twdAmount: number;
  fxFee: number;
  transferToAccountId: string;
  tags: string;
  tagNames: string[];
  excludeFromStats: 0 | 1;
  txId?: string;
}

interface TransferGroup {
  outs: Array<{ idx: number; txId: string }>;
  ins: Array<{ idx: number; txId: string }>;
}

function asRows<T>(rows: Array<Record<string, string | number | null>>): T[] {
  // SAFETY: queryAll rows are selected from the fixed categories/accounts schema;
  // callers provide the corresponding domain row type for those SELECT lists.
  return rows as unknown as T[];
}

function asRow<T>(
  row: Record<string, string | number | null> | null,
): T | null {
  // SAFETY: queryOne rows are selected from a fixed schema and the caller's
  // generic describes exactly those selected columns.
  return row as unknown as T | null;
}

function cell(row: ImportTransactionRow, ...keys: string[]): ImportCellValue {
  for (const key of keys) {
    if (row[key] != null && row[key] !== "") return row[key];
  }
  return "";
}

function parseBool(value: unknown): boolean {
  const s = String(value || "")
    .trim()
    .toLowerCase();
  return s === "1" || s === "true" || s === "yes" || s === "y" || s === "是";
}

function acquireImportLock(userId: string): boolean {
  if (importLocks.has(userId)) return false;
  importLocks.add(userId);
  return true;
}

function releaseImportLock(userId: string): void {
  importLocks.delete(userId);
}

const IMPORT_TYPES = new Map<unknown, TransactionType>([
  ["收入", "income"],
  ["支出", "expense"],
  ["轉出", "transfer_out"],
  ["轉入", "transfer_in"],
]);

/** 讀出一列的日期、類型與金額。problem 不是空白時，這一列不匯入，其他欄位沒有意義。 */
function readRow(row: ImportTransactionRow) {
  const rawDate = cell(row, "date", "日期");
  const type = cell(row, "type", "類型");
  const originalRaw = cell(row, "originalAmount", "original_amount", "原始金額");
  const twdAmountRaw = cell(row, "twdAmount", "twd_amount", "台幣金額");
  const fxFeeRaw = cell(row, "fxFee", "fx_fee", "匯兌手續費");
  const currency = String(cell(row, "currency", "幣別") || "TWD").trim() || "TWD";
  const fxRate = String(cell(row, "fxRate", "fx_rate", "匯率") || "1");
  const date = normalizeDate(String(rawDate || ""));
  const fileAmount = Number(cell(row, "amount", "金額"));
  const originalAmount = originalRaw === "" ? fileAmount : Number(originalRaw);
  const fileTwdAmount = twdAmountRaw === "" ? null : Number(twdAmountRaw);
  const fxFee = fxFeeRaw === "" ? 0 : Number(fxFeeRaw);
  const fxRateNumber = Number(fxRate);
  const dbType = IMPORT_TYPES.get(type);

  let problem = "";
  let amt = fileAmount;
  if (!date) problem = "日期不存在，或格式不是 YYYY-MM-DD";
  else if (!Number.isFinite(fileAmount) || fileAmount <= 0) problem = "金額無效";
  else if (
    !Number.isFinite(originalAmount) ||
    originalAmount < 0 ||
    (fileTwdAmount !== null && (!Number.isFinite(fileTwdAmount) || fileTwdAmount < 0)) ||
    !Number.isFinite(fxFee) ||
    fxFee < 0
  ) problem = "原始金額、台幣金額與手續費必須為有限且不可為負的數值";
  // 台幣金額 0 是舊版自己匯出的 Excel 留下的，和畫面一樣當成沒有填。
  else if (fileTwdAmount && Math.abs(fileTwdAmount - fileAmount) > 0.001) problem = "台幣金額必須與交易金額一致";
  else if (!Number.isFinite(fxRateNumber) || fxRateNumber <= 0) problem = "匯率必須為有限且大於 0 的數值";
  else if (!dbType) problem = `未知類型「${type}」`;
  else {
    // 0 只會出現在自己的匯出檔，金額原樣還原。留白才可能是使用者只填了原幣金額。
    if (fileTwdAmount === null) amt = importedTwdAmount({ amount: fileAmount, originalAmount, currency, fxRate: fxRateNumber });
    if (!(amt > 0)) problem = "金額無效";
  }
  return {
    problem, date, dbType: dbType ?? "expense", currency, originalAmount, fxRate, fileAmount, amt,
    twdAmount: fileTwdAmount || amt, fxFee,
  };
}

async function handlePOST(request: NextRequest) {
  const auth = await requireAuth(request);
  if (auth instanceof NextResponse) return auth;

  const body = (await request
    .json()
    .catch(() => ({}))) as ImportTransactionsRequest;
  const { rows, autoCreate } = body;
  if (!Array.isArray(rows) || rows.length === 0) {
    return NextResponse.json({ error: "無有效資料" }, { status: 400 });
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

  const updateProgress = (processed: number, phase: ImportPhase) => {
    const cur = importProgress.get(auth.userId);
    if (cur) importProgress.set(auth.userId, { ...cur, processed, phase });
  };

  let imported = 0;
  let skipped = 0;
  const errors: ImportError[] = [];
  const warnings: ImportWarning[] = [];
  const createdCats: string[] = [];
  const createdAccs: string[] = [];
  const unknownColumnsSet = new Set<string>();
  const KNOWN_COLUMNS = new Set([
    "date",
    "type",
    "category",
    "amount",
    "account",
    "note",
  ]);
  let txStarted = false;
  let failureStage: ImportPhase | null = null;

  const ipAddress = getRequestIpFromHeaders(request.headers);
  const userAgent = request.headers.get("user-agent") || "";
  const userRow = queryOne("SELECT is_admin FROM users WHERE id = ?", [
    auth.actorUserId,
  ]);
  const userRole = userRow?.is_admin ? "admin" : "user";

  try {
    if (rows.length > 0 && rows[0] && typeof rows[0] === "object") {
      Object.keys(rows[0]).forEach((k) => {
        if (!KNOWN_COLUMNS.has(k)) unknownColumnsSet.add(k);
      });
    }
    if (unknownColumnsSet.size > 0) {
      console.log(
        JSON.stringify({
          event: "csv_unknown_columns",
          userId: auth.userId,
          action: "import_transactions",
          columns: [...unknownColumnsSet],
        }),
      );
    }

    updateProgress(0, "validating");

    const categories = asRows<CategoryLookupRow>(
      queryAll("SELECT * FROM categories WHERE user_id = ?", [auth.userId]),
    );
    const accounts = asRows<AccountLookupRow>(
      queryAll("SELECT * FROM accounts WHERE user_id = ?", [auth.userId]),
    );
    const categoryNames = new CategoryNames(categories);
    const accMap: Record<string, AccountLookupRow> = {};
    accounts.forEach((a) => {
      accMap[String(a.name)] = a;
    });

    const existingTx = asRows<ExistingTransactionRow>(
      queryAll(
        "SELECT date, type, category_id, amount, account_id, note FROM transactions WHERE user_id = ?",
        [auth.userId],
      ),
    );
    const existingHashes = new Set<string>();
    existingTx.forEach((t) => {
      existingHashes.add(
        makeTxHash(
          t.date,
          t.type,
          t.category_id || "",
          t.amount,
          t.account_id || "",
          t.note || "",
        ),
      );
    });
    const batchHashes = new Set<string>();

    const db = getDB();
    db.run("BEGIN");
    lockInvoiceChanges(auth.userId);
    txStarted = true;
    failureStage = "auto_create";

    if (autoCreate) {
      const maxOrder =
        Number(
          asRow<{ m: number }>(
            queryOne(
              "SELECT COALESCE(MAX(sort_order),0) as m FROM categories WHERE user_id = ?",
              [auth.userId],
            ),
          )?.m,
        ) || 0;
      let orderCounter = maxOrder;
      const defaultColors = [
        "#6366f1",
        "#f59e0b",
        "#10b981",
        "#ef4444",
        "#3b82f6",
        "#8b5cf6",
        "#ec4899",
        "#14b8a6",
      ];
      let colorIdx = 0;
      rows.forEach((row) => {
        // 不會匯入的列不建立分類與帳戶，否則會留下空的分類與帳戶。
        const parsed = readRow(row);
        if (parsed.problem) return;
        const category = cell(row, "category", "分類");
        const account = cell(row, "account", "帳戶");
        const transferToAccount = cell(
          row,
          "transferToAccount",
          "transfer_to_account",
          "轉入帳戶",
        );
        const kind = parsed.dbType;
        if ((kind === "income" || kind === "expense") && category) {
          // 收支類型不同的同名分類不能共用。例外是帳本裡已經有這筆交易、而且就掛在那個分類。
          const found = categoryNames.find(kind, String(category));
          const other = found.other && existingHashes.has(makeTxHash(
            parsed.date, kind, found.other, parsed.amt, accMap[String(account)]?.id || "", String(cell(row, "note", "備註") || "")));
          if (!found.id && !other) categoryNames.create(kind, String(category), (name, shown, parentId) => {
            const id = uid();
            orderCounter++;
            db.run(
              "INSERT INTO categories (id, user_id, name, type, color, parent_id, is_default, sort_order) VALUES (?,?,?,?,?,?,0,?)",
              [id, auth.userId, name, kind, defaultColors[colorIdx % defaultColors.length], parentId, orderCounter],
            );
            colorIdx++;
            createdCats.push(shown);
            return id;
          });
        }
        const accountName = String(account);
        if (account && !accMap[accountName]) {
          const accId = uid();
          db.run(
            "INSERT INTO accounts (id, user_id, name, initial_balance, icon, currency) VALUES (?,?,?,0,'fa-wallet','TWD')",
            [accId, auth.userId, accountName],
          );
          accMap[accountName] = { id: accId, name: accountName };
          createdAccs.push(accountName);
        }
        const transferAccountName = String(transferToAccount);
        if (transferToAccount && !accMap[transferAccountName]) {
          const accId = uid();
          db.run(
            "INSERT INTO accounts (id, user_id, name, initial_balance, icon, currency) VALUES (?,?,?,0,'fa-wallet','TWD')",
            [accId, auth.userId, transferAccountName],
          );
          accMap[transferAccountName] = {
            id: accId,
            name: transferAccountName,
          };
          createdAccs.push(transferAccountName);
        }
      });
    }

    failureStage = "writing";
    updateProgress(0, "writing");
    const tagByName = new Map<string, ReturnType<typeof createTag>>();

    const now = Date.now();
    const parsedRows: ParsedTransactionImportRow[] = [];
    rows.forEach((row, idx) => {
      const {
        problem, date, dbType, currency, originalAmount, fxRate, fileAmount, amt, twdAmount, fxFee,
      } = readRow(row);
      if (problem) {
        errors.push({ row: idx + 2, reason: problem });
        skipped++;
        return;
      }
      const category = cell(row, "category", "分類");
      const account = cell(row, "account", "帳戶");
      const note = cell(row, "note", "備註");
      const transferToAccount = cell(
        row,
        "transferToAccount",
        "transfer_to_account",
        "轉入帳戶",
      );
      const tags = String(cell(row, "tags", "標籤") || "[]");
      const excludeFromStats = parseBool(
        cell(row, "excludeFromStats", "exclude_from_stats", "排除統計"),
      );
      let catId = "";
      let otherCatId = ""; // 另一種收支類型的同名分類，只用來判斷重複
      if (dbType === "income" || dbType === "expense") {
        const found = categoryNames.find(dbType, String(category));
        [catId, otherCatId] = found.id ? [found.id, found.other] : [found.other, ""];
      }
      let accId = "";
      const acc = accMap[String(account)];
      if (acc) accId = acc.id;
      const noteStr = String(note || "");
      const h = makeTxHash(date, dbType, catId, amt, accId, noteStr);
      // 修正前匯入的外幣交易，amount 存的是檔案裡的原幣金額，也要認得。
      const oldHash = makeTxHash(date, dbType, catId, fileAmount, accId, noteStr);
      // 舊版匯入時不看收支類型，帳本裡同一筆交易可能掛在另一種類型的同名分類。
      const other = otherCatId !== "" && existingHashes.has(makeTxHash(date, dbType, otherCatId, amt, accId, noteStr));
      if (existingHashes.has(h) || existingHashes.has(oldHash) || other || batchHashes.has(h)) {
        skipped++;
        return;
      }
      batchHashes.add(h);
      let transferToAccountId = "";
      const toAcc = accMap[String(transferToAccount)];
      if (toAcc) transferToAccountId = toAcc.id;
      parsedRows.push({
        idx,
        dbType,
        date,
        amt,
        catId,
        accId,
        note: noteStr,
        currency,
        originalAmount,
        fxRate,
        twdAmount,
        fxFee,
        transferToAccountId,
        tags,
        tagNames: parseTagCell(tags).slice(0, TAG_MAX_PER_TRANSACTION),
        excludeFromStats: excludeFromStats ? 1 : 0,
      });
    });

    updateProgress(0, "pairing");
    const groupMap = new Map<string, TransferGroup>();
    parsedRows.forEach((p) => {
      if (p.dbType === "transfer_out" || p.dbType === "transfer_in") {
        const key = `${p.date}|${p.amt}`;
        if (!groupMap.has(key)) groupMap.set(key, { outs: [], ins: [] });
        const grp = groupMap.get(key)!;
        const txId = uid();
        p.txId = txId;
        if (p.dbType === "transfer_out") grp.outs.push({ idx: p.idx, txId });
        else grp.ins.push({ idx: p.idx, txId });
      } else {
        p.txId = uid();
      }
    });
    const linkedIdMap = new Map<string, string>();
    groupMap.forEach((grp) => {
      const pairs = Math.min(grp.outs.length, grp.ins.length);
      for (let i = 0; i < pairs; i++) {
        linkedIdMap.set(grp.outs[i].txId, grp.ins[i].txId);
        linkedIdMap.set(grp.ins[i].txId, grp.outs[i].txId);
      }
      for (let i = pairs; i < grp.outs.length; i++) {
        warnings.push({
          row: grp.outs[i].idx + 2,
          type: "unpaired_transfer",
          reason: "未找到對應轉入",
        });
      }
      for (let i = pairs; i < grp.ins.length; i++) {
        warnings.push({
          row: grp.ins[i].idx + 2,
          type: "unpaired_transfer",
          reason: "未找到對應轉出",
        });
      }
    });

    updateProgress(0, "writing");
    parsedRows.forEach((p, i) => {
      const txId = p.txId || uid();
      const linked = linkedIdMap.get(p.txId || "") || "";
      db.run(
        "INSERT INTO transactions (id,user_id,type,amount,currency,original_amount,fx_rate,fx_fee,twd_amount,date,category_id,account_id,note,linked_id,transfer_to_account_id,tags,exclude_from_stats,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
        [
          txId,
          auth.userId,
          p.dbType,
          p.amt,
          p.currency,
          p.originalAmount,
          p.fxRate,
          p.fxFee,
          p.twdAmount,
          p.date,
          p.catId,
          p.accId,
          p.note,
          linked,
          p.transferToAccountId,
          p.tags,
          p.excludeFromStats,
          now,
          now,
        ],
      );
      if (p.tagNames.length > 0 && TAGGABLE_TYPES.has(p.dbType)) {
        const ids: string[] = [];
        for (const raw of p.tagNames) {
          const v = validateTagName(raw);
          if (!v.ok) continue;
          const name = v.name;
          const key = tagNameKey(name);
          let tag = tagByName.get(key) || findTagByName(auth.userId, name);
          if (!tag) tag = createTag(auth.userId, name, TAG_DEFAULT_COLOR);
          tagByName.set(key, tag);
          if (tag.isActive) ids.push(tag.id);
        }
        if (ids.length > 0) setTransactionTags(auth.userId, txId, ids);
      }
      imported++;
      if ((i + 1) % 500 === 0) updateProgress(i + 1, "writing");
    });

    failureStage = "finalizing";
    updateProgress(parsedRows.length, "finalizing");
    db.run("COMMIT");
    saveDB();

    const completedEntry = importProgress.get(auth.userId) || {};
    importProgress.set(auth.userId, {
      ...completedEntry,
      processed: parsedRows.length,
      phase: "finalizing",
      completedAt: Date.now(),
    });
    setTimeout(() => importProgress.delete(auth.userId), 5000);

    writeOperationAudit({
      ...auditActor(auth),
      role: userRole,
      action: "import_transactions",
      ipAddress,
      userAgent,
      result: "success",
      isAdminOperation: false,
      metadata: {
        rows: rows.length,
        imported,
        skipped,
        errors: errors.length,
        warnings: warnings.length,
        unknown_columns: [...unknownColumnsSet],
      },
    });

    const result: TransactionImportResult = {
      imported,
      skipped,
      errors: errors.slice(0, 50),
      warnings,
      created: { categories: createdCats, accounts: createdAccs },
      unknownColumns: [...unknownColumnsSet],
    };
    return NextResponse.json(result);
  } catch (e) {
    if (txStarted) {
      try {
        getDB().run("ROLLBACK");
      } catch (rollbackError) {
        console.error("[transactions-import] rollback failed", rollbackError);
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
      ...auditActor(auth),
      role: userRole,
      action: "import_transactions",
      ipAddress,
      userAgent,
      result: "failed",
      isAdminOperation: false,
      metadata: {
        rows: rows.length,
        failure_stage: failureStage || "unknown",
        failure_reason: String(e instanceof Error ? e.message : e).slice(
          0,
          200,
        ),
      },
    });
    return NextResponse.json(
      {
        error: "匯入失敗",
        message: String(e instanceof Error ? e.message : e),
        failedAt: failureStage || "unknown",
      },
      { status: 500 },
    );
  } finally {
    releaseImportLock(auth.userId);
  }
}

export const POST = withLedgerWriteAudit(handlePOST);
