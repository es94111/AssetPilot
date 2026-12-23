// lib/userDataBundle.ts — 使用者個人資料完整打包匯出 / 上傳合併還原
//
// 匯出：把目前使用者「全部個人資料」（記帳 + 股票 + 偏好設定 + 交易憑證圖片）
//       打包成單一 ZIP（manifest.json + data/<table>.json + attachments/<id>）。
// 還原：上傳同格式 ZIP，採「合併式」——依主鍵查重，已存在略過、不存在才新增；
//       既有資料一律不刪除/不覆蓋。資料列在 BEGIN/COMMIT 內寫入，成功後才還原圖片。
//       上傳的內容不可信任：大小由 lib/bundleArchive.ts 限制，每一列指向的資料由
//       lib/bundleReferences.ts 核對屬於同一個擁有者。
import JSZip from "jszip";
import { getDB, saveDB, queryAll, queryOne, readPostgresSnapshot } from "./db";
import { BUNDLE_LIMITS, BundleError, openBundle, readJson, readPhoto } from "./bundleArchive";
import {
  BUNDLE_RESTORE_ORDER,
  clearLooseReferences,
  keepOwnReferences,
} from "./bundleReferences";
import {
  readTransactionAttachment,
  restoreAttachmentFromBundle,
  type TransactionAttachmentRow,
} from "./transactionAttachments";
import changelog from "../changelog.json";
import { tagNameKey } from "./transactionTagRules";
import { resolveBundleLedger } from "./ledgerScope";
import { lockInvoiceChanges } from "./invoiceStore";

export const BUNDLE_FORMAT = "assetpilot-user-bundle";
export const BUNDLE_VERSION = 1;

interface BundleTable {
  table: string;
  keys: string[]; // 合併查重用的主鍵欄位
}

// 依外鍵安全順序插入：被參照的表在前（categories/accounts 早於 transactions；
// stocks 早於 stock_transactions/stock_dividends/stock_recurring）。
// transaction_attachments 另行處理（需還原圖片實體）。
const DATA_TABLES: BundleTable[] = [
  { table: "categories", keys: ["id"] },
  { table: "deleted_defaults", keys: ["user_id", "default_key"] },
  { table: "accounts", keys: ["id"] },
  { table: "transactions", keys: ["id"] },
  { table: "expense_invoices", keys: ["id"] },
  { table: "expense_invoice_items", keys: ["id"] },
  { table: "transaction_tags", keys: ["id"] },
  { table: "transaction_tag_links", keys: ["transaction_id", "tag_id"] },
  { table: "credit_card_repayment_summaries", keys: ["id"] },
  { table: "exchange_rates", keys: ["user_id", "currency"] },
  { table: "exchange_rate_settings", keys: ["user_id"] },
  { table: "budgets", keys: ["id"] },
  { table: "recurring", keys: ["id"] },
  { table: "stocks", keys: ["id"] },
  { table: "stock_transactions", keys: ["id"] },
  { table: "stock_dividends", keys: ["id"] },
  { table: "stock_recurring", keys: ["id"] },
  { table: "stock_settings", keys: ["user_id"] },
  { table: "user_settings", keys: ["user_id"] },
];

const LEGACY_DATA_TABLES: BundleTable[] = [
  { table: "invoice_carriers", keys: ["id"] },
  { table: "invoice_imports", keys: ["id"] },
];

const ATTACHMENTS_TABLE = "transaction_attachments";

function hasDatabaseTable(table: string): boolean {
  return Boolean(
    queryOne(
      "SELECT 1 AS present FROM information_schema.tables WHERE table_schema = current_schema() AND table_name = ?",
      [table],
    ),
  );
}

export { BundleError };

export interface RestoreSummary {
  perTable: Record<string, { inserted: number; skipped: number }>;
  attachmentsRestored: number;
  attachmentsFailed: number;
}

type Row = Record<string, unknown>;

function isJsonObject(value: unknown): value is Row {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function bundleTimestamp(date = new Date()): string {
  return date.toISOString().replace(/[-:T]/g, "").slice(0, 14);
}

function appVersion(): string {
  try {
    return String(
      (changelog as { currentVersion?: string }).currentVersion || "",
    );
  } catch {
    return "";
  }
}

// ───────────────────────── 匯出 ─────────────────────────

export async function exportUserBundle(
  userId: string,
  ledgerId?: string | null,
): Promise<{
  buffer: Buffer;
  filename: string;
  counts: Record<string, number>;
  ledgerId: string;
  isShared: boolean;
}> {
  const ledger = resolveBundleLedger({ userId, ledgerId });
  if (!ledger.ok) {
    throw new BundleError(
      ledger.reason === "not-owner"
        ? "只有共享帳本的擁有者可以備份或還原此帳本"
        : "找不到帳本或沒有存取權",
    );
  }
  // 共享帳本一律以帳本的資料擁有者為範圍；個人帳本即呼叫者本人。
  const dataOwnerId = ledger.dataOwnerId;
  const zip = new JSZip();
  const counts: Record<string, number> = {};

  const attachments = readPostgresSnapshot(() => {
    const exportTables = [
      ...DATA_TABLES,
      ...LEGACY_DATA_TABLES.filter(({ table }) => hasDatabaseTable(table)),
    ];
    for (const { table } of exportTables) {
      const rows = queryAll(`SELECT * FROM ${table} WHERE user_id = ?`, [dataOwnerId]);
      counts[table] = rows.length;
      zip.file(`data/${table}.json`, Buffer.from(JSON.stringify(rows), "utf8"));
    }
    // SAFETY: the fixed table schema supplies the metadata used by the storage helpers.
    return queryAll(
      `SELECT * FROM ${ATTACHMENTS_TABLE} WHERE user_id = ?`, [dataOwnerId],
    ) as unknown as TransactionAttachmentRow[];
  });
  counts[ATTACHMENTS_TABLE] = attachments.length;
  zip.file(
    `data/${ATTACHMENTS_TABLE}.json`,
    Buffer.from(JSON.stringify(attachments), "utf8"),
  );

  let imageCount = 0;
  for (const row of attachments) {
    try {
      const { body } = await readTransactionAttachment(row);
      zip.file(`attachments/${row.id}`, body);
      imageCount += 1;
    } catch {
      // 圖片實體缺失（檔案被刪/S3 不可達）時保留 metadata、略過實體，不中斷整包匯出
    }
  }
  counts.attachment_files = imageCount;

  const manifest = {
    format: BUNDLE_FORMAT,
    version: BUNDLE_VERSION,
    exportedAt: new Date().toISOString(), // UTC ISO 8601 Z（Constitution 原則 IV）
    appVersion: appVersion(),
    userId: dataOwnerId,
    ledgerId: ledger.ledgerId,
    counts,
  };
  zip.file(
    "manifest.json",
    Buffer.from(JSON.stringify(manifest, null, 2), "utf8"),
  );

  const buffer = await zip.generateAsync({ type: "nodebuffer" });
  const filename = `assetpilot-backup-${dataOwnerId.slice(0, 8)}-${bundleTimestamp()}.zip`;
  return { buffer, filename, counts, ledgerId: ledger.ledgerId, isShared: ledger.isShared };
}

// ───────────────────────── 還原（合併式） ─────────────────────────

/** 資料表真正有的欄位。資料表不存在時是空的。 */
function tableColumns(table: string): Set<string> {
  return new Set(
    queryAll(
      "SELECT column_name FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = ?",
      [table],
    ).map((row) => String(row.column_name)),
  );
}

function rowExists(table: string, keys: string[], row: Row): boolean {
  const where = keys.map((k) => `${k} = ?`).join(" AND ");
  const found = queryOne(
    `SELECT 1 AS x FROM ${table} WHERE ${where}`,
    keys.map((k) => row[k] as never),
  );
  return !!found;
}

function insertRow(
  db: ReturnType<typeof getDB>,
  table: string,
  row: Row,
): void {
  const cols = Object.keys(row); // 只有 tableColumns 裡的名稱，見 ownBatches
  const placeholders = cols.map(() => "?").join(", ");
  db.run(
    `INSERT INTO ${table} (${cols.join(", ")}) VALUES (${placeholders})`,
    cols.map((c) => row[c] as never),
  );
}

function tableRows(zip: JSZip, table: string): unknown[] {
  const rows = readJson(zip, `data/${table}.json`);
  return Array.isArray(rows) ? rows : [];
}

/**
 * 逐批整理一張表的資料列：擁有者一律改成 ownerId，只留下資料表真正有的欄位，
 * 並核對指向的資料。前一批寫入後才會核對下一批。
 * 資料庫不分大小寫，若接受 TRANSACTION_ID，只看 transaction_id 的檢查就會漏掉。
 */
function* ownBatches(
  zip: JSZip,
  table: string,
  ownerId: string,
  tagIdMap: Map<string, string>,
  summary: { skipped: number },
): Generator<Row[]> {
  const source = tableRows(zip, table);
  const columns = source.length > 0 ? tableColumns(table) : new Set<string>();
  for (let start = 0; start < source.length; start += RESTORE_BATCH) {
    const batch: Row[] = [];
    for (const raw of source.slice(start, start + RESTORE_BATCH)) {
      if (!isJsonObject(raw)) continue;
      const known = Object.entries(raw).filter(([name]) => columns.has(name));
      const row: Row = { ...Object.fromEntries(known), user_id: ownerId };
      if (table === "transaction_tag_links")
        row.tag_id = tagIdMap.get(String(row.tag_id)) ?? row.tag_id;
      batch.push(row);
    }
    const kept = keepOwnReferences(table, batch, ownerId);
    summary.skipped += batch.length - kept.length;
    yield kept;
  }
}

/** 這幾張表的檢查會用到前一列寫入的結果，要一列一列寫。其他的表整批新增。 */
const ROW_BY_ROW = new Set(["expense_invoices", "expense_invoice_items", "transaction_tags"]);

/**
 * 整批新增還沒有的資料列。資料庫呼叫是同步的，期間整個網站都會停住，逐列查重再新增要慢好幾倍。
 * 主鍵已經存在就略過，不論是資料庫裡的，還是備份裡前面出現過的。
 */
function insertMissing(
  db: ReturnType<typeof getDB>,
  table: string,
  keys: string[],
  rows: Row[],
  summary: { inserted: number; skipped: number },
): void {
  if (rows.length === 0) return;
  const keyOf = (row: Row) => JSON.stringify(keys.map((k) => String(row[k] ?? "")));
  const seen = new Set(
    queryAll(
      `SELECT ${keys.join(", ")} FROM ${table} WHERE (${keys.join(", ")}) IN (${rows.map(() => `(${keys.map(() => "?").join(",")})`).join(",")})`,
      rows.flatMap((row) => keys.map((k) => String(row[k] ?? ""))),
    ).map(keyOf),
  );
  const groups = new Map<string, Row[]>(); // 較舊的備份可能有些列缺少欄位，欄位相同的才能一起新增
  for (const row of rows) {
    const key = keyOf(row);
    if (seen.has(key)) {
      summary.skipped += 1;
      continue;
    }
    seen.add(key);
    const columns = Object.keys(row).join(", ");
    const group = groups.get(columns);
    if (group) group.push(row);
    else groups.set(columns, [row]);
  }
  for (const [columns, group] of groups) {
    const values = group.map((row) => `(${Object.keys(row).map(() => "?").join(",")})`);
    db.run(
      `INSERT INTO ${table} (${columns}) VALUES ${values.join(",")}`,
      group.flatMap((row) => Object.values(row) as never[]),
    );
    summary.inserted += group.length;
  }
}

const RESTORE_BATCH = 500;
const RESTORE_WAIT_MS = 30_000;
let restoring: Promise<unknown> | null = null;

/** 全站同時只還原一份，才不會同時把好幾份備份放進記憶體。等太久時請使用者稍後再試。 */
export class BundleBusyError extends Error {}

export async function restoreUserBundle(
  userId: string,
  zipBuffer: Buffer,
  ledgerId?: string | null,
): Promise<RestoreSummary> {
  const deadline = Date.now() + RESTORE_WAIT_MS;
  while (restoring) {
    const left = deadline - Date.now();
    if (left <= 0) throw new BundleBusyError("另一份備份正在處理，請稍後再試");
    let timer: NodeJS.Timeout | undefined;
    await Promise.race([
      restoring,
      new Promise((resolve) => {
        timer = setTimeout(resolve, left);
      }),
    ]);
    clearTimeout(timer);
  }
  const work = restoreBundle(userId, zipBuffer, ledgerId);
  restoring = work.catch(() => {}).finally(() => {
    restoring = null;
  });
  return work;
}

async function restoreBundle(
  userId: string,
  zipBuffer: Buffer,
  ledgerId?: string | null,
): Promise<RestoreSummary> {
  const ledger = resolveBundleLedger({ userId, ledgerId });
  if (!ledger.ok) {
    throw new BundleError(
      ledger.reason === "not-owner"
        ? "只有共享帳本的擁有者可以備份或還原此帳本"
        : "找不到帳本或沒有存取權",
    );
  }
  // 還原一律寫入這個範圍，成員無法藉由備份把資料塞進其他帳本或個人帳本。
  const targetUserId = ledger.dataOwnerId;
  const zip = await openBundle(zipBuffer);

  const manifestValue = readJson(zip, "manifest.json");
  if (!isJsonObject(manifestValue))
    throw new BundleError(
      "備份檔缺少 manifest.json，請確認這是 AssetPilot 完整備份",
    );
  if (String(manifestValue.format || "") !== BUNDLE_FORMAT)
    throw new BundleError("這不是 AssetPilot 完整備份檔");
  if (Number(manifestValue.version) > BUNDLE_VERSION)
    throw new BundleError("備份檔版本較新，請先更新 AssetPilot 後再還原");

  const db = getDB();
  const perTable: RestoreSummary["perTable"] = {};
  let attachmentsRestored = 0;
  let attachmentsFailed = 0;
  perTable[ATTACHMENTS_TABLE] = { inserted: 0, skipped: 0 };

  // 先確認每一份 JSON 都讀得懂，再開始寫入。讀完就放掉，記憶體裡一次只有一張表。
  let totalRows = tableRows(zip, ATTACHMENTS_TABLE).length;
  for (const table of BUNDLE_RESTORE_ORDER) {
    const rows = tableRows(zip, table);
    totalRows += rows.length;
    if (totalRows > BUNDLE_LIMITS.totalRows)
      throw new BundleError(`備份檔的資料超過 ${BUNDLE_LIMITS.totalRows} 列，無法還原`);
    if (rows.length > 0 && LEGACY_DATA_TABLES.some((t) => t.table === table) && !hasDatabaseTable(table)) {
      throw new BundleError(
        `備份包含舊版雲端發票資料（${table}），但目前資料庫沒有相容資料表；已停止還原以避免遺失資料。請使用仍支援舊資料表的版本還原後再備份。`,
      );
    }
  }
  const keysOf = new Map([...DATA_TABLES, ...LEGACY_DATA_TABLES].map(({ table, keys }) => [table, keys]));

  db.run("BEGIN");
  try {
    if (!ledger.isShared) lockInvoiceChanges(targetUserId);
    // 同名（name_key）但 id 不同的既有標籤：沿用既有標籤，並把備份連結改指向它。
    const tagIdMap = new Map<string, string>();
    for (const table of BUNDLE_RESTORE_ORDER) {
      const keys = keysOf.get(table)!;
      perTable[table] = { inserted: 0, skipped: 0 };
      for (const batch of ownBatches(zip, table, targetUserId, tagIdMap, perTable[table])) {
      if (!ROW_BY_ROW.has(table)) {
        insertMissing(db, table, keys, batch, perTable[table]);
        continue;
      }
      for (const row of batch) {
        if (table === "expense_invoices") {
          const discount = row.details_discount_total;
          if (typeof discount !== "string" || !/^\d{1,24}(\.\d{1,16})?$/.test(discount)) {
            row.details_discount_total = "0";
          }
          const duplicate = queryOne(
            "SELECT id FROM expense_invoices WHERE user_id = ? AND invoice_number = ? AND issue_date = ?",
            [targetUserId, String(row.invoice_number ?? ""), String(row.issue_date ?? "")],
          );
          if (ledger.isShared || duplicate) {
            perTable[table].skipped += 1;
            continue;
          }
          if (row.transaction_id) {
            const linked = queryOne(`
              SELECT t.id FROM transactions t
              WHERE t.user_id = ? AND t.id = ? AND t.type = 'expense' AND t.currency = 'TWD'
                AND COALESCE(t.is_fx_fee, 0) = 0
                AND NOT EXISTS (SELECT 1 FROM expense_invoices i WHERE i.transaction_id = t.id)
              FOR KEY SHARE OF t SKIP LOCKED
            `, [targetUserId, String(row.transaction_id)]);
            if (!linked) {
              row.transaction_id = null;
              row.bound_amount = null;
              row.auto_match_blocked = true;
            }
          }
        } else if (table === "expense_invoice_items") {
          const invoiceId = String(row.invoice_id ?? "");
          const invoice = queryOne("SELECT id FROM expense_invoices WHERE user_id = ? AND id = ?", [targetUserId, invoiceId]);
          const duplicate = queryOne(
            "SELECT id FROM expense_invoice_items WHERE invoice_id = ? AND position = ?",
            [invoiceId, Number(row.position)],
          );
          if (ledger.isShared || !invoice || duplicate) {
            perTable[table].skipped += 1;
            continue;
          }
          if (row.category_id && !queryOne(
            "SELECT id FROM categories WHERE user_id = ? AND id = ? AND type = 'expense'",
            [targetUserId, String(row.category_id)],
          )) {
            row.category_id = null;
          }
          for (const key of ["subtotal", "adjusted_subtotal"] as const) {
            const amount = row[key];
            if (typeof amount !== "string" || !/^\d{1,24}(\.\d{1,16})?$/.test(amount)) row[key] = "";
          }
        } else if (table === "transaction_tags") {
          if (!row.name_key) row.name_key = tagNameKey(row.name);
          const same = queryOne(
            "SELECT id FROM transaction_tags WHERE user_id = ? AND name_key = ?",
            [targetUserId, String(row.name_key)],
          );
          if (same && String(same.id) !== String(row.id)) {
            tagIdMap.set(String(row.id), String(same.id));
            perTable[table].skipped += 1;
            continue;
          }
        }
        if (rowExists(table, keys, row)) {
          perTable[table].skipped += 1;
          continue;
        }
        insertRow(db, table, row);
        perTable[table].inserted += 1;
      }
      }
      if (perTable[table].inserted > 0) clearLooseReferences(table, targetUserId);
    }
    db.run("COMMIT");
  } catch (error) {
    try {
      db.run("ROLLBACK");
    } catch (rollbackError) {
      console.error("[userDataBundle] rollback failed", rollbackError);
    }
    throw error;
  }

  // 圖片要等交易成功才還原：才知道所屬的交易是不是自己的，資料列失敗時也沒有圖片要收拾。
  for (const raw of tableRows(zip, ATTACHMENTS_TABLE)) {
    if (!isJsonObject(raw)) continue;
    const row: Row = { ...raw, user_id: targetUserId };
    const id = String(row.id || "");
    if (!id) continue;
    if (
      rowExists(ATTACHMENTS_TABLE, ["id"], row) ||
      keepOwnReferences(ATTACHMENTS_TABLE, [row], targetUserId).length === 0
    ) {
      perTable[ATTACHMENTS_TABLE].skipped += 1;
      continue;
    }
    try {
      const body = readPhoto(zip, id);
      if (!body) throw new Error("備份檔沒有這張圖片");
      // SAFETY: row was read from data/transaction_attachments.json and its
      // required fields are validated by restoreAttachmentFromBundle.
      await restoreAttachmentFromBundle(
        targetUserId,
        row as unknown as TransactionAttachmentRow,
        body,
      );
      perTable[ATTACHMENTS_TABLE].inserted += 1;
      attachmentsRestored += 1;
    } catch {
      attachmentsFailed += 1;
    }
  }

  saveDB();
  return { perTable, attachmentsRestored, attachmentsFailed };
}
