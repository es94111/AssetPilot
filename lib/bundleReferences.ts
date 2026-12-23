// lib/bundleReferences.ts — 還原備份時，確認每一列只指向同一個擁有者的資料
//
// 備份檔是使用者上傳的，識別碼可以填別人的。目標可以是資料庫已經有的，或同一份備份剛寫入的。
// 規則必須和 server/internal/userdata/references.go 相同，兩邊要一起改。
import { getDB, queryAll } from "./db";

type Row = Record<string, unknown>;

/**
 * 目標不屬於這個帳本時的處理：
 * - null／empty：清成 NULL 或空字串
 * - required：一定要有目標，空白也略過整列
 * - keepDeleted：目標已經刪除時照原樣保留，屬於別人時略過整列
 */
type OnMissing = "null" | "empty" | "required" | "keepDeleted";
type Reference = [column: string, table: string, missing: OnMissing];

export const BUNDLE_REFERENCES: Record<string, Reference[]> = {
  categories: [["parent_id", "categories", "empty"]],
  accounts: [["linked_bank_id", "accounts", "empty"]],
  // 付款帳戶可能早就刪除，摘要另外存有當時的名稱。
  credit_card_repayment_summaries: [["from_account_id", "accounts", "keepDeleted"]],
  // 分類或帳戶刪除後，固定收支與定期定額到期時會停下，請使用者重新選擇。清空的話會照常入帳。
  recurring: [["category_id", "categories", "keepDeleted"], ["account_id", "accounts", "keepDeleted"]],
  transactions: [
    ["category_id", "categories", "null"],
    ["account_id", "accounts", "null"],
    ["transfer_to_account_id", "accounts", "empty"],
    ["source_recurring_id", "recurring", "empty"],
    ["repayment_summary_id", "credit_card_repayment_summaries", "empty"],
    ["linked_id", "transactions", "empty"],
  ],
  transaction_tag_links: [["transaction_id", "transactions", "required"], ["tag_id", "transaction_tags", "required"]],
  // 沒有分類代表總預算，不能把別的預算清成總預算。分類刪除後預算仍然保留，畫面顯示「—」。
  budgets: [["category_id", "categories", "keepDeleted"]],
  stocks: [["account_id", "accounts", "empty"]],
  stock_dividends: [["stock_id", "stocks", "required"], ["account_id", "accounts", "empty"]],
  stock_recurring: [["stock_id", "stocks", "required"], ["account_id", "accounts", "keepDeleted"]],
  stock_transactions: [
    ["stock_id", "stocks", "required"],
    ["account_id", "accounts", "empty"],
    ["linked_dividend_id", "stock_dividends", "empty"],
    ["recurring_plan_id", "stock_recurring", "empty"],
  ],
  transaction_attachments: [["transaction_id", "transactions", "required"]],
  invoice_imports: [["carrier_id", "invoice_carriers", "required"], ["transaction_id", "transactions", "empty"]],
};

/** 名稱以 _id 結尾、但不在上面的欄位，以及原因。 */
export const BUNDLE_OTHER_IDS: Record<string, string> = {
  "expense_invoices.transaction_id": "還原發票時另外確認是還沒有發票的台幣支出",
  "expense_invoices.seller_id": "店家的統一編號",
  "expense_invoice_items.invoice_id": "還原品項時另外確認",
  "expense_invoice_items.category_id": "還原品項時另外確認是支出分類",
};

/** 還原的順序，被指到的表在前面。 */
export const BUNDLE_RESTORE_ORDER = [
  "categories", "deleted_defaults", "accounts", "credit_card_repayment_summaries", "recurring", "transactions",
  "expense_invoices", "expense_invoice_items", "transaction_tags", "transaction_tag_links",
  "exchange_rates", "exchange_rate_settings", "budgets",
  "stocks", "stock_dividends", "stock_recurring", "stock_transactions", "stock_settings", "user_settings",
  "invoice_carriers", "invoice_imports",
];

/** 核對一批資料列指向的目標，清掉或略過不屬於自己的，回傳留下的列。在還原的交易裡呼叫。 */
export function keepOwnReferences(table: string, rows: Row[], ownerId: string): Row[] {
  let kept = rows;
  for (const [column, target, missing] of BUNDLE_REFERENCES[table] ?? []) {
    if (target === table) continue; // 整張表寫完後由 clearLooseReferences 處理
    const ids = [...new Set(kept.map((row) => row[column]).filter(Boolean).map(String))];
    const owners = new Map<string, string>();
    if (ids.length > 0) {
      // 表名來自上面固定的清單，不是備份檔的內容。
      for (const row of queryAll(`SELECT id, user_id FROM ${target} WHERE id IN (${ids.map(() => "?").join(",")})`, ids))
        owners.set(String(row.id), String(row.user_id));
    }
    kept = kept.filter((row) => {
      const id = row[column] ? String(row[column]) : "";
      const owner = owners.get(id);
      if (id ? owner === ownerId : missing !== "required") return true;
      if (missing === "keepDeleted") return owner === undefined;
      if (missing === "required") return false;
      row[column] = missing === "null" ? null : "";
      return true;
    });
  }
  return kept;
}

/**
 * 清掉剛寫入的資料列裡，指向同一張表、但目標不屬於自己的欄位。
 * 例如轉帳的兩筆交易互相指著對方，寫第一筆時第二筆還不在，所以整張表寫完才能判斷。
 * xmin 是寫入這一列的交易，只處理這次還原的資料，不更動原本就有的。
 */
export function clearLooseReferences(table: string, ownerId: string): void {
  for (const [column, target] of BUNDLE_REFERENCES[table] ?? []) {
    if (target !== table) continue;
    getDB().run(
      `UPDATE ${table} t SET ${column} = '' WHERE t.user_id = ? AND t.xmin = pg_current_xact_id()::xid AND t.${column} <> ''
         AND NOT EXISTS (SELECT 1 FROM ${table} o WHERE o.id = t.${column} AND o.user_id = t.user_id)`,
      [ownerId],
    );
  }
}
