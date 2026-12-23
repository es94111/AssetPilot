import { withLedgerWriteAudit } from '../../../../lib/ledgerContext';
import { NextRequest, NextResponse } from "next/server";
import { requireAuth } from "../../../../lib/apiHelpers";
import { getDB, queryAll, queryOne, saveDB } from "../../../../lib/db";
import { lockInvoiceChanges } from "../../../../lib/invoiceStore";
import { normalizeDate } from "../../../../lib/accountHelpers";
import { CategoryNames } from "../../../../lib/transactionImportCategories";
import { contentKey, ImportDuplicates } from "../../../../lib/transactionImportDuplicates";
import { linkTransfers, type Half } from "../../../../lib/transactionImportLinks";
import { feeOf, linkFees, purchaseKey } from "../../../../lib/transactionImportFees";
import { importedTwdAmount } from "../../../../lib/transactionImportAmount";
import { uid } from "../../../../lib/userDefaults";
import { createTag, findTagByName, setTransactionTags } from "../../../../lib/transactionTags";
import { tagNameKey, parseTagCell, validateTagName, TAGGABLE_TYPES, TAG_DEFAULT_COLOR, TAG_MAX_PER_TRANSACTION } from "../../../../lib/transactionTagRules";
import {
  auditActor,
  writeOperationAudit,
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

interface ParsedTransactionImportRow {
  idx: number;
  dbType: TransactionType;
  date: string;
  amt: number;
  fileAmount: number;
  catId: string;
  otherCatId: string;
  accId: string;
  note: string;
  currency: string;
  originalAmount: number;
  fxRate: string;
  twdAmount: number;
  fxFee: number;
  transferToAccountId: string;
  /** 找不到的帳戶名稱，加上記號才不會和識別碼相同。 */
  accName: string;
  transferToName: string;
  tags: string;
  tagNames: string[];
  excludeFromStats: 0 | 1;
  /** 「手續費原交易」，不是手續費時是空字串。 */
  feeOf: string;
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

    const accountNames = new Map(accounts.map((a) => [a.id, String(a.name)]));
    const existing = new ImportDuplicates(
      queryAll(
        "SELECT date, type, category_id, amount, account_id, note, transfer_to_account_id FROM transactions WHERE user_id = ?",
        [auth.userId],
      ),
      categoryNames,
      (id) => accMap[accountNames.get(id) ?? ""]?.id || "",
    );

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
          const other = found.other && existing.has(contentKey(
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
    const readable: ParsedTransactionImportRow[] = []; // 可以匯入的，包含帳本裡已經有的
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
      let transferToAccountId = "";
      const toAcc = accMap[String(transferToAccount)];
      if (toAcc) transferToAccountId = toAcc.id;
      readable.push({
        idx,
        dbType,
        date,
        amt,
        fileAmount,
        catId,
        otherCatId,
        accId,
        note: noteStr,
        currency,
        originalAmount,
        fxRate,
        twdAmount,
        fxFee,
        transferToAccountId,
        accName: String(account) && "?" + String(account),
        transferToName: String(transferToAccount) && "?" + String(transferToAccount),
        tags,
        tagNames: parseTagCell(tags).slice(0, TAG_MAX_PER_TRANSACTION),
        excludeFromStats: excludeFromStats ? 1 : 0,
        feeOf: feeOf(cell(row, "feeOf", "fee_of", "手續費原交易")),
      });
    });

    if (readable.some((p) => p.feeOf)) {
      existing.addFees(queryAll(
        `SELECT f.date, f.category_id, f.amount, f.account_id, f.note, m.currency, m.original_amount, m.amount AS main_amount
         FROM transactions f JOIN transactions m ON m.id = f.linked_id AND m.user_id = f.user_id
         WHERE f.user_id = ? AND f.is_fx_fee = 1 AND f.type = 'expense'`,
        [auth.userId],
      ), purchaseKey);
    }
    const parsedRows = existing.drop(readable);
    skipped += readable.length - parsedRows.length;

    updateProgress(0, "pairing");
    const halves = parsedRows.map((p): Half => ({
      id: uid(), kind: p.dbType, date: p.date, amount: p.amt, from: p.accId || p.accName, to: p.transferToAccountId || p.transferToName, note: p.note, linkedId: "",
    }));
    const lineOf = new Map(halves.map((half, i) => [half, parsedRows[i].idx + 2]));
    const { unpaired, old } = linkTransfers(halves, (dates) =>
      queryAll(
        // 同時匯入的建立時間相同，用內容排序，結果才不會隨識別碼改變。
        `SELECT t.id, t.type, t.date, t.amount, t.account_id, t.transfer_to_account_id, t.note FROM transactions t
         LEFT JOIN accounts a ON a.id = t.account_id AND a.user_id = t.user_id
         LEFT JOIN accounts b ON b.id = t.transfer_to_account_id AND b.user_id = t.user_id
         WHERE t.user_id = ? AND t.date IN (SELECT jsonb_array_elements_text(?::jsonb)) AND COALESCE(t.linked_id, '') = '' AND t.type IN ('transfer_out', 'transfer_in')
         ORDER BY t.created_at, t.note COLLATE "C", a.name COLLATE "C", b.name COLLATE "C", t.id`,
        [auth.userId, JSON.stringify(dates)],
      ).map((t) => ({
        id: String(t.id), kind: String(t.type), date: String(t.date), amount: Number(t.amount),
        from: String(t.account_id || ""), to: String(t.transfer_to_account_id || ""), note: String(t.note || ""), linkedId: "",
      })));
    unpaired.forEach(({ half, reason }) => warnings.push({ row: lineOf.get(half)!, type: "unpaired_transfer", reason }));

    const fees = parsedRows.flatMap((p, i) => (p.feeOf ? [{ half: halves[i], feeOf: p.feeOf }] : []));
    const purchases = fees.length === 0 ? [] : parsedRows.flatMap((p, i) =>
      p.dbType === "expense" && !p.feeOf ? [{ half: halves[i], currency: p.currency, original: p.originalAmount, fee: p.fxFee }] : []);
    const feeLinks = linkFees(fees, purchases, (dates) =>
      queryAll(
        `SELECT id, date, account_id, currency, original_amount, amount, fx_fee FROM transactions
         WHERE user_id = ? AND date IN (SELECT jsonb_array_elements_text(?::jsonb)) AND COALESCE(linked_id, '') = '' AND type = 'expense' AND COALESCE(is_fx_fee, 0) = 0
         ORDER BY created_at, note COLLATE "C", id`,
        [auth.userId, JSON.stringify(dates)],
      ).map((t) => ({
        half: { id: String(t.id), kind: "expense", date: String(t.date), amount: 0, from: String(t.account_id || ""), to: "", note: "", linkedId: "" },
        currency: String(t.currency || "TWD"), original: Number(t.original_amount) || Number(t.amount), fee: Number(t.fx_fee) || 0,
      })));

    updateProgress(0, "writing");
    parsedRows.forEach((p, i) => {
      const { id: txId, linkedId: linked } = halves[i];
      const isFee = feeLinks.linked.has(halves[i]);
      db.run(
        "INSERT INTO transactions (id,user_id,type,amount,currency,original_amount,fx_rate,fx_fee,twd_amount,date,category_id,account_id,note,linked_id,transfer_to_account_id,tags,exclude_from_stats,is_fx_fee,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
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
          isFee ? 1 : 0,
          now,
          now,
        ],
      );
      if (p.tagNames.length > 0 && TAGGABLE_TYPES.has(p.dbType) && !isFee) { // 手續費不能加標籤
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

    [...old, ...feeLinks.old].forEach((h) => db.run("UPDATE transactions SET linked_id = ?, updated_at = ? WHERE id = ? AND user_id = ?", [h.linkedId, now, h.id, auth.userId]));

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
      errors, // 畫面要顯示有幾筆，也要讓人看得到每一筆，所以不截短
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
