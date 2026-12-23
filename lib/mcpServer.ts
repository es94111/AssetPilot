// lib/mcpServer.ts — MCP Server 組裝：註冊唯讀查詢工具，一律以憑證所屬 userId 限定範圍
// 所有工具皆重用既有 lib/*Helpers.ts 計算邏輯，不重新實作財務規則（見 research.md 第 4 節）
import { z } from "zod";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { getDB, queryAll, queryOne, saveDB } from "./db";
import { writeOperationAudit } from "./auditHelpers";
import {
  getTransactionsSummary,
  getStockPortfolioStatus,
} from "./dashboardHelpers";
import { getStockRealizedPl } from "./stockHelpers";
import {
  createReadOnlyOAuthToolDescriptor,
  createWriteOAuthToolDescriptor,
  createUpdateOAuthToolDescriptor,
} from "./mcpOpenAiCompatibility";
import {
  normalizeCurrency,
  convertToTwd,
  normalizeDate,
  resolveOverseasFee,
} from "./accountHelpers";
import { todayInUserTz, isValidIsoDate, toIsoUtc } from "./userTime";
import { computeTwdAmount } from "./moneyDecimal";
import {
  insertIncomeExpenseTransaction,
  insertTransferPair,
} from "./transactionWriteCore";
import { budgetUsed } from "./budgetQuery";
import { emitTransactionEvent } from "./transactionWebhooks";
import { uid } from "./userDefaults";
import type { VerifyMcpTokenResult } from "./mcpAuth";
import { writeLedgerAudit } from "./ledgerContext";
import { listAuthorizedLedgers, resolveLedgerScope, withToolLedgerAudit, type LedgerScope } from "./ledgerScope";
import {
  TRANSACTION_NOTE_MAX_LENGTH,
  findTransactionEditBlock,
} from "./transactionEditRules";
import {
  collectPayableCards,
  computeRepaymentAllocation,
  executeRepayment,
  evaluateRepaymentSummary,
} from "./creditCardRepayment";

const MAX_PAGE_SIZE = 200;
const DEFAULT_PAGE_SIZE = 20;
const IDEMPOTENCY_TTL_MS = 24 * 60 * 60 * 1000;
// 過期的紀錄仍占用這個鍵，所以換成新的結果，否則會新增交易卻回傳過期的那一筆。還沒過期時不寫入。
const REPLACE_EXPIRED_KEY = `ON CONFLICT (credential_id, ledger_id, idempotency_key) DO UPDATE
             SET user_id = EXCLUDED.user_id, transaction_id = EXCLUDED.transaction_id, linked_transaction_id = EXCLUDED.linked_transaction_id,
                 response_json = EXCLUDED.response_json, created_at = EXCLUDED.created_at, expires_at = EXCLUDED.expires_at
             WHERE mcp_transaction_idempotency.expires_at <= EXCLUDED.created_at`;
const TRANSACTION_TYPE_LABELS: Record<string, string> = {
  income: "收入",
  expense: "支出",
  transfer: "轉帳",
};

interface PaginationInput {
  page?: number;
  pageSize?: number;
}

function resolvePagination({ page, pageSize }: PaginationInput): {
  page: number;
  pageSize: number;
  offset: number;
} {
  const p =
    Number.isFinite(page) && Number(page) >= 1 ? Math.floor(Number(page)) : 1;
  const ps =
    Number.isFinite(pageSize) && Number(pageSize) >= 1
      ? Math.floor(Number(pageSize))
      : DEFAULT_PAGE_SIZE;
  if (ps > MAX_PAGE_SIZE) {
    throw new Error(`pageSize 不可超過 ${MAX_PAGE_SIZE}`);
  }
  return { page: p, pageSize: ps, offset: (p - 1) * ps };
}

function toolResult(data: unknown) {
  return { content: [{ type: "text" as const, text: JSON.stringify(data) }] };
}

function parseStoredJson<T = Record<string, unknown>>(value: unknown): T {
  try {
    const parsed = JSON.parse(String(value));
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed))
      throw new Error("not an object");
    return parsed as T;
  } catch (error) {
    throw new Error(
      `已儲存的冪等回應無效：${error instanceof Error ? error.message : String(error)}`,
    );
  }
}

// 每次工具呼叫成功後寫入既有稽核紀錄（FR-005）；讀取類工具 metadata 僅含資料範圍摘要，
// 不含實際查得的金額或明細。action 預設 'mcp_query' 使既有唯讀工具呼叫端不需異動；
// create_transaction（003-mcp-write-no-delete）傳入 action='mcp_create_transaction' 與
// extraMetadata（transaction_id／transaction_summary），此時不需要 scope，可傳 undefined
// （JSON.stringify 會捨棄 undefined 鍵，metadata 內不會出現多餘的 scope 欄位）。
function withAudit<T>(
  credential: VerifyMcpTokenResult,
  scope: string | undefined,
  fn: () => T,
  action = "mcp_query",
  extraMetadata?: Record<string, unknown>,
  // 寫入的帳本與工具名稱。共用帳本另外留下帳本稽核，擁有者在帳本管理頁才看得到。
  written?: { scope: LedgerScope; tool: string },
): T {
  const result = fn();
  const shared = written?.scope.isShared ? written.scope : null;
  writeOperationAudit({
    userId: credential.userId,
    ledgerId: shared?.ledgerId,
    role: "user",
    action,
    result: "success",
    metadata: {
      scope,
      mcp_credential_id: credential.credentialId,
      mcp_credential_name: credential.name,
      ...extraMetadata,
    },
  });
  if (shared && written) {
    writeLedgerAudit({
      ledgerId: shared.ledgerId,
      actorUserId: credential.userId,
      actorEmail: String(queryOne("SELECT email FROM users WHERE id = ?", [credential.userId])?.email || ""),
      actorRole: shared.role,
      action: `MCP ${written.tool}`,
      resourceType: extraMetadata?.repayment_summary_id ? "credit_card_repayments" : "transactions",
      resourceId: String(extraMetadata?.transaction_id || extraMetadata?.repayment_summary_id || ""),
      result: "success",
    });
  }
  return result;
}

const paginationShape = {
  page: z.number().int().min(1).optional().describe("頁碼，從 1 起算，預設 1"),
  pageSize: z
    .number()
    .int()
    .min(1)
    .optional()
    .describe(`單頁筆數，預設 ${DEFAULT_PAGE_SIZE}，上限 ${MAX_PAGE_SIZE}`),
};

// 檔案內區域映射函式：list_transactions 與 update_transaction_note 共用同一形狀，讓 AI 端能直接
// 比對「更新前後其他欄位未變」（FR-015）。抽出範圍限於同一檔案內，輸出鍵、順序與數值逐字元不變
// （Principle V 第 3 款）；不 export 以限縮可見範圍。
function mapTransactionRowForMcp(r: Record<string, string | number | null>) {
  return {
    id: r.id,
    type: r.type,
    amount: Number(r.amount) || 0,
    currency: r.currency || "TWD",
    date: r.date,
    categoryId: r.category_id || null,
    categoryName: r.category_name || null,
    accountId: r.account_id || null,
    accountName: r.account_name || null,
    note: r.note || "",
  };
}

export function buildMcpServer(credential: VerifyMcpTokenResult): McpServer {
  const { userId } = credential;
  const server = new McpServer({ name: "assetpilot-mcp", version: "1.0.0" });

  /**
   * 解析工具呼叫要作用的帳本（issue #281）。
   *
   * 未指定 ledgerId 時沿用憑證所有人的個人帳本——既有行為不變；指定時每次呼叫
   * 都重新查詢成員角色，因此離開／被移除後立即失去存取權，且 viewer 不得寫入。
   * 憑證本身永遠屬於個人，不會因選取共享帳本而共享給其他成員。
   */
  function scopeFor(
    ledgerId: string | undefined,
    write = false,
  ): LedgerScope {
    const resolved = resolveLedgerScope({ userId, ledgerId, write });
    if (!resolved.ok) {
      throw new Error(
        resolved.reason === "read-only"
          ? "此帳本為唯讀，你的角色為檢視者，無法新增或修改資料"
          : "找不到帳本或沒有存取權",
      );
    }
    return resolved;
  }

  // 寫入失敗或被拒絕也要留下帳本稽核，擁有者才看得到誰一直在嘗試。
  const audited =
    <Args, Result>(tool: string, resourceType: string, handler: (args: Args) => Promise<Result>) =>
    (args: Args): Promise<Result> =>
      withToolLedgerAudit(tool, resourceType, () => handler(args));

  const ledgerIdShape = {
    ledgerId: z
      .string()
      .optional()
      .describe(
        "帳本 id；省略時使用你的個人帳本。可用 list_ledgers 取得可存取的帳本清單",
      ),
  };

  server.registerTool(
    "list_ledgers",
    {
      ...createReadOnlyOAuthToolDescriptor(
        "查詢可存取帳本",
        "正在查詢帳本…",
        "帳本清單已載入",
      ),
      description:
        "列出你目前仍是成員的帳本（個人帳本與已接受邀請的共享帳本），含你在各帳本的角色；其他工具可用回傳的 ledgerId 明確指定要操作的帳本。",
      inputSchema: {},
    },
    async () =>
      withAudit(credential, "ledgers_list", () =>
        toolResult({
          items: listAuthorizedLedgers(userId).map((ledger) => ({
            ledgerId: ledger.ledgerId,
            name: ledger.name,
            role: ledger.role,
            isShared: ledger.isShared,
            readOnly: ledger.role === "viewer",
          })),
        }),
      ),
  );

  server.registerTool(
    "list_transactions",
    {
      ...createReadOnlyOAuthToolDescriptor(
        "查詢交易明細",
        "正在查詢交易…",
        "交易明細已載入",
      ),
      description: "查詢一般收支交易明細（分頁），對應既有交易列表頁",
      inputSchema: {
        dateFrom: z.string().optional(),
        dateTo: z.string().optional(),
        type: z
          .enum(["income", "expense", "transfer_in", "transfer_out"])
          .optional(),
        categoryId: z.string().optional(),
        accountId: z.string().optional(),
        keyword: z.string().optional(),
        excludeTransfer: z.boolean().optional(),
        ...ledgerIdShape,
        ...paginationShape,
      },
    },
    async ({
      dateFrom,
      dateTo,
      type,
      categoryId,
      accountId,
      keyword,
      excludeTransfer,
      ledgerId,
      page,
      pageSize,
    }) => {
      const {
        page: p,
        pageSize: ps,
        offset,
      } = resolvePagination({ page, pageSize });
      const scope = scopeFor(ledgerId);
      let where = "t.user_id = ?";
      const params: Array<string | number | null> = [scope.dataOwnerId];
      if (dateFrom) {
        where += " AND t.date >= ?";
        params.push(dateFrom);
      }
      if (dateTo) {
        where += " AND t.date <= ?";
        params.push(dateTo);
      }
      if (type) {
        where += " AND t.type = ?";
        params.push(type);
      }
      if (excludeTransfer) {
        where += " AND t.type NOT IN ('transfer_in', 'transfer_out')";
      }
      if (categoryId) {
        where += " AND t.category_id = ?";
        params.push(categoryId);
      }
      if (accountId) {
        where += " AND t.account_id = ?";
        params.push(accountId);
      }
      if (keyword) {
        where += " AND LOWER(t.note) LIKE LOWER(?)";
        params.push(`%${keyword}%`);
      }

      return withAudit(credential, "transactions_list", () => {
        const total =
          Number(
            queryOne(
              `SELECT COUNT(*) AS cnt FROM transactions t WHERE ${where}`,
              params,
            )?.cnt,
          ) || 0;
        const rows = queryAll(
          `SELECT t.*, c.name AS category_name, a.name AS account_name
           FROM transactions t
           LEFT JOIN categories c ON c.id = t.category_id AND c.user_id = t.user_id
           LEFT JOIN accounts a ON a.id = t.account_id AND a.user_id = t.user_id
           WHERE ${where} ORDER BY t.date DESC, t.created_at DESC, t.id DESC LIMIT ${ps} OFFSET ${offset}`,
          params,
        );
        const items = rows.map(mapTransactionRowForMcp);
        return toolResult({
          items,
          total,
          page: p,
          pageSize: ps,
          totalPages: Math.ceil(total / ps),
        });
      });
    },
  );

  server.registerTool(
    "get_transactions_summary",
    {
      ...createReadOnlyOAuthToolDescriptor(
        "彙整收支",
        "正在彙整收支…",
        "收支彙總已完成",
      ),
      description:
        "查詢指定期間的收支彙總（依分類彙總、每日/每月彙總、總計），不受筆數上限",
      inputSchema: {
        type: z.enum(["income", "expense"]).optional(),
        from: z.string().optional(),
        to: z.string().optional(),
        ...ledgerIdShape,
      },
    },
    async ({ type, from, to, ledgerId }) => {
      const scope = scopeFor(ledgerId);
      return withAudit(credential, "reports_summary", () =>
        toolResult(getTransactionsSummary(scope.dataOwnerId, { type, from, to })),
      );
    },
  );

  server.registerTool(
    "list_accounts",
    {
      ...createReadOnlyOAuthToolDescriptor(
        "查詢帳戶",
        "正在查詢帳戶…",
        "帳戶清單已載入",
      ),
      description: "查詢帳戶清單（含餘額、幣別）",
      inputSchema: { ...ledgerIdShape, ...paginationShape },
    },
    async ({ ledgerId, page, pageSize }) => {
      const scope = scopeFor(ledgerId);
      const {
        page: p,
        pageSize: ps,
        offset,
      } = resolvePagination({ page, pageSize });
      return withAudit(credential, "accounts_list", () => {
        const total =
          Number(
            queryOne("SELECT COUNT(*) AS cnt FROM accounts WHERE user_id = ?", [
              scope.dataOwnerId,
            ])?.cnt,
          ) || 0;
        const rows = queryAll(
          "SELECT * FROM accounts WHERE user_id = ? ORDER BY created_at, id LIMIT ? OFFSET ?",
          [scope.dataOwnerId, ps, offset],
        );
        const items = rows.map((r) => ({
          id: r.id,
          name: r.name,
          category: r.category || null,
          accountType: r.account_type || null,
          currency: r.currency || "TWD",
          initialBalance: Number(r.initial_balance) || 0,
          excludeFromTotal: r.exclude_from_total === 1,
        }));
        return toolResult({
          items,
          total,
          page: p,
          pageSize: ps,
          totalPages: Math.ceil(total / ps),
        });
      });
    },
  );

  server.registerTool(
    "list_categories",
    {
      ...createReadOnlyOAuthToolDescriptor(
        "查詢收支分類",
        "正在查詢分類…",
        "分類清單已載入",
      ),
      description: "查詢收支分類清單（含階層 parentId）",
      inputSchema: { ...ledgerIdShape, ...paginationShape },
    },
    async ({ ledgerId, page, pageSize }) => {
      const scope = scopeFor(ledgerId);
      const {
        page: p,
        pageSize: ps,
        offset,
      } = resolvePagination({ page, pageSize });
      return withAudit(credential, "categories_list", () => {
        const total =
          Number(
            queryOne(
              "SELECT COUNT(*) AS cnt FROM categories WHERE user_id = ?",
              [scope.dataOwnerId],
            )?.cnt,
          ) || 0;
        const rows = queryAll(
          "SELECT id, name, type, color, parent_id FROM categories WHERE user_id = ? ORDER BY sort_order, id LIMIT ? OFFSET ?",
          [scope.dataOwnerId, ps, offset],
        );
        const items = rows.map((r) => ({
          id: r.id,
          name: r.name,
          type: r.type,
          color: r.color,
          parentId: r.parent_id || null,
        }));
        return toolResult({
          items,
          total,
          page: p,
          pageSize: ps,
          totalPages: Math.ceil(total / ps),
        });
      });
    },
  );

  server.registerTool(
    "list_budgets",
    {
      ...createReadOnlyOAuthToolDescriptor(
        "查詢預算",
        "正在查詢預算…",
        "預算資料已載入",
      ),
      description: "查詢預算設定與期間內執行狀況",
      inputSchema: {
        yearMonth: z.string().optional(),
        ...ledgerIdShape,
        ...paginationShape,
      },
    },
    async ({ yearMonth, ledgerId, page, pageSize }) => {
      const scope = scopeFor(ledgerId);
      const {
        page: p,
        pageSize: ps,
        offset,
      } = resolvePagination({ page, pageSize });
      return withAudit(credential, "budgets_list", () => {
        let where = "user_id = ?";
        const params: Array<string | number | null> = [scope.dataOwnerId];
        if (yearMonth) {
          where += " AND year_month = ?";
          params.push(yearMonth);
        }
        const total =
          Number(
            queryOne(
              `SELECT COUNT(*) AS cnt FROM budgets WHERE ${where}`,
              params,
            )?.cnt,
          ) || 0;
        const rows = queryAll(
          `SELECT * FROM budgets WHERE ${where} ORDER BY year_month DESC, id LIMIT ? OFFSET ?`,
          [...params, ps, offset],
        );
        const items = rows.map((b) => ({
          id: b.id,
          categoryId: b.category_id || null,
          yearMonth: b.year_month,
          amount: Number(b.amount) || 0,
          used: budgetUsed(scope.dataOwnerId, String(b.year_month), b.category_id as string | null),
        }));
        return toolResult({
          items,
          total,
          page: p,
          pageSize: ps,
          totalPages: Math.ceil(total / ps),
        });
      });
    },
  );

  server.registerTool(
    "list_recurring",
    {
      ...createReadOnlyOAuthToolDescriptor(
        "查詢固定收支",
        "正在查詢固定收支…",
        "固定收支已載入",
      ),
      description: "查詢固定收支排程清單",
      inputSchema: { ...ledgerIdShape, ...paginationShape },
    },
    async ({ ledgerId, page, pageSize }) => {
      const scope = scopeFor(ledgerId);
      const {
        page: p,
        pageSize: ps,
        offset,
      } = resolvePagination({ page, pageSize });
      return withAudit(credential, "recurring_list", () => {
        const total =
          Number(
            queryOne(
              "SELECT COUNT(*) AS cnt FROM recurring WHERE user_id = ?",
              [scope.dataOwnerId],
            )?.cnt,
          ) || 0;
        const rows = queryAll(
          "SELECT * FROM recurring WHERE user_id = ? ORDER BY start_date DESC, id LIMIT ? OFFSET ?",
          [scope.dataOwnerId, ps, offset],
        );
        const items = rows.map((r) => ({
          id: r.id,
          type: r.type,
          amount: Number(r.amount) || 0,
          currency: r.currency || "TWD",
          categoryId: r.category_id || null,
          accountId: r.account_id || null,
          frequency: r.frequency,
          startDate: r.start_date,
          note: r.note || "",
          isActive: r.is_active === 1,
        }));
        return toolResult({
          items,
          total,
          page: p,
          pageSize: ps,
          totalPages: Math.ceil(total / ps),
        });
      });
    },
  );

  server.registerTool(
    "list_stock_holdings",
    {
      ...createReadOnlyOAuthToolDescriptor(
        "查詢股票持股",
        "正在查詢股票持股…",
        "股票持股已載入",
      ),
      description: "查詢目前股票持股（股數/均價/現價/未實現損益/幣別）",
      inputSchema: { ...ledgerIdShape },
    },
    async ({ ledgerId }) => {
      const scope = scopeFor(ledgerId);
      return withAudit(credential, "stock_holdings", () => {
        const status = getStockPortfolioStatus(scope.dataOwnerId);
        return toolResult({
          holdings: status.holdings,
          marketValue: status.marketValue,
          health: status.health,
        });
      });
    },
  );

  server.registerTool(
    "list_stock_transactions",
    {
      ...createReadOnlyOAuthToolDescriptor(
        "查詢股票交易",
        "正在查詢股票交易…",
        "股票交易已載入",
      ),
      description: "查詢股票買賣交易明細（分頁）",
      inputSchema: {
        stockId: z.string().optional(),
        dateFrom: z.string().optional(),
        dateTo: z.string().optional(),
        type: z.enum(["buy", "sell"]).optional(),
        ...ledgerIdShape,
        ...paginationShape,
      },
    },
    async ({ stockId, dateFrom, dateTo, type, ledgerId, page, pageSize }) => {
      const scope = scopeFor(ledgerId);
      const {
        page: p,
        pageSize: ps,
        offset,
      } = resolvePagination({ page, pageSize });
      let where = "st.user_id = ?";
      const params: Array<string | number | null> = [scope.dataOwnerId];
      if (stockId) {
        where += " AND st.stock_id = ?";
        params.push(stockId);
      }
      if (dateFrom) {
        where += " AND st.date >= ?";
        params.push(dateFrom);
      }
      if (dateTo) {
        where += " AND st.date <= ?";
        params.push(dateTo);
      }
      if (type) {
        where += " AND st.type = ?";
        params.push(type);
      }

      return withAudit(credential, "stock_transactions_list", () => {
        const total =
          Number(
            queryOne(
              `SELECT COUNT(*) AS cnt FROM stock_transactions st WHERE ${where}`,
              params,
            )?.cnt,
          ) || 0;
        const rows = queryAll(
          `SELECT st.*, s.symbol, s.market, s.currency, s.name AS stock_name
           FROM stock_transactions st LEFT JOIN stocks s ON st.stock_id = s.id AND s.user_id = st.user_id
           WHERE ${where} ORDER BY st.date DESC, st.created_at DESC, st.id DESC LIMIT ? OFFSET ?`,
          [...params, ps, offset],
        );
        const items = rows.map((r) => ({
          id: r.id,
          stockId: r.stock_id,
          market: r.market || "TW",
          currency: r.currency || "TWD",
          symbol: r.symbol || "",
          name: r.stock_name || "",
          type: r.type,
          shares: Number(r.shares) || 0,
          price: Number(r.price) || 0,
          fee: Number(r.fee) || 0,
          tax: Number(r.tax) || 0,
          dayTrade: Number(r.day_trade) === 1,
          date: r.date,
          note: r.note || "",
        }));
        return toolResult({
          items,
          total,
          page: p,
          pageSize: ps,
          totalPages: Math.ceil(total / ps),
        });
      });
    },
  );

  server.registerTool(
    "list_stock_dividends",
    {
      ...createReadOnlyOAuthToolDescriptor(
        "查詢股票股利",
        "正在查詢股票股利…",
        "股票股利已載入",
      ),
      description: "查詢股利發放紀錄（分頁）",
      inputSchema: {
        stockId: z.string().optional(),
        dateFrom: z.string().optional(),
        dateTo: z.string().optional(),
        ...ledgerIdShape,
        ...paginationShape,
      },
    },
    async ({ stockId, dateFrom, dateTo, ledgerId, page, pageSize }) => {
      const scope = scopeFor(ledgerId);
      const {
        page: p,
        pageSize: ps,
        offset,
      } = resolvePagination({ page, pageSize });
      let where = "sd.user_id = ?";
      const params: Array<string | number | null> = [scope.dataOwnerId];
      if (stockId) {
        where += " AND sd.stock_id = ?";
        params.push(stockId);
      }
      if (dateFrom) {
        where += " AND sd.date >= ?";
        params.push(dateFrom);
      }
      if (dateTo) {
        where += " AND sd.date <= ?";
        params.push(dateTo);
      }

      return withAudit(credential, "stock_dividends_list", () => {
        const total =
          Number(
            queryOne(
              `SELECT COUNT(*) AS cnt FROM stock_dividends sd WHERE ${where}`,
              params,
            )?.cnt,
          ) || 0;
        const rows = queryAll(
          `SELECT sd.*, s.symbol, s.market, s.currency, s.name AS stock_name
           FROM stock_dividends sd LEFT JOIN stocks s ON sd.stock_id = s.id AND s.user_id = sd.user_id
           WHERE ${where} ORDER BY sd.date DESC, sd.created_at DESC, sd.id DESC LIMIT ? OFFSET ?`,
          [...params, ps, offset],
        );
        const items = rows.map((r) => ({
          id: r.id,
          stockId: r.stock_id,
          market: r.market || "TW",
          currency: r.currency || "TWD",
          symbol: r.symbol || "",
          name: r.stock_name || "",
          date: r.date,
          cashDividend: Number(r.cash_dividend) || 0,
          stockDividendShares: Number(r.stock_dividend_shares) || 0,
          reinvest: Number(r.reinvest) === 1,
          reinvestShares: Number(r.reinvest_shares) || 0,
          reinvestPrice: Number(r.reinvest_price) || 0,
          note: r.note || "",
        }));
        return toolResult({
          items,
          total,
          page: p,
          pageSize: ps,
          totalPages: Math.ceil(total / ps),
        });
      });
    },
  );

  server.registerTool(
    "list_stock_recurring",
    {
      ...createReadOnlyOAuthToolDescriptor(
        "查詢股票定期定額",
        "正在查詢定期定額…",
        "定期定額已載入",
      ),
      description: "查詢股票定期定額排程清單",
      inputSchema: { ...ledgerIdShape, ...paginationShape },
    },
    async ({ ledgerId, page, pageSize }) => {
      const scope = scopeFor(ledgerId);
      const {
        page: p,
        pageSize: ps,
        offset,
      } = resolvePagination({ page, pageSize });
      return withAudit(credential, "stock_recurring_list", () => {
        const total =
          Number(
            queryOne(
              "SELECT COUNT(*) AS cnt FROM stock_recurring WHERE user_id = ?",
              [scope.dataOwnerId],
            )?.cnt,
          ) || 0;
        const rows = queryAll(
          `SELECT sr.*, s.symbol, s.market, s.currency, s.name AS stock_name
           FROM stock_recurring sr LEFT JOIN stocks s ON sr.stock_id = s.id AND s.user_id = sr.user_id
           WHERE sr.user_id = ? ORDER BY sr.start_date DESC, sr.id LIMIT ? OFFSET ?`,
          [scope.dataOwnerId, ps, offset],
        );
        const items = rows.map((r) => ({
          id: r.id,
          stockId: r.stock_id,
          market: r.market || "TW",
          currency: r.currency || "TWD",
          symbol: r.symbol || "",
          name: r.stock_name || "",
          amount: Number(r.amount) || 0,
          frequency: r.frequency,
          startDate: r.start_date,
          isActive: r.is_active === 1,
          note: r.note || "",
        }));
        return toolResult({
          items,
          total,
          page: p,
          pageSize: ps,
          totalPages: Math.ceil(total / ps),
        });
      });
    },
  );

  server.registerTool(
    "get_stock_realized_pl",
    {
      ...createReadOnlyOAuthToolDescriptor(
        "查詢股票已實現損益",
        "正在計算已實現損益…",
        "已實現損益已載入",
      ),
      description: "查詢已實現損益（逐筆明細分頁，彙總總計不受限）",
      inputSchema: {
        dateFrom: z.string().optional(),
        dateTo: z.string().optional(),
        stockId: z.string().optional(),
        ...ledgerIdShape,
        ...paginationShape,
      },
    },
    async ({ dateFrom, dateTo, stockId, ledgerId, page, pageSize }) => {
      const scope = scopeFor(ledgerId);
      return withAudit(credential, "stock_realized_pl", () => {
        const {
          page: p,
          pageSize: ps,
          offset,
        } = resolvePagination({ page, pageSize });
        const result = getStockRealizedPl(scope.dataOwnerId, {
          dateFrom,
          dateTo,
          stockId,
        });
        const total = result.entries.length;
        const items = result.entries.slice(offset, offset + ps);
        return toolResult({
          items,
          total,
          page: p,
          pageSize: ps,
          totalPages: Math.ceil(total / ps),
          summary: result.summary,
        });
      });
    },
  );

  // get_credit_card_repayment_preview：在送出還款前試算分配（007-mcp-credit-card-repayment，US2）。
  // 無條件註冊——唯讀工具，不受 allowCreate 影響（FR-009，Clarification）。
  // 驗證規則與錯誤訊息逐字重用 create_credit_card_repayment（FR-010：計算規則一致）；差別僅在於不呼叫
  // executeRepayment()，本工具在協定層面不存在任何觸及資料庫寫入路徑的程式碼分支。
  server.registerTool(
    "get_credit_card_repayment_preview",
    {
      ...createReadOnlyOAuthToolDescriptor(
        "信用卡還款分配試算",
        "正在試算還款分配…",
        "試算結果已完成",
      ),
      description:
        "在送出信用卡還款前，依指定付款帳戶與總金額試算各卡的分配結果與還款後預估餘額；本工具不建立任何紀錄。",
      inputSchema: {
        fromAccountId: z
          .string()
          .describe("付款帳戶 id（須為本人所有，且不可為信用卡帳戶）"),
        totalAmount: z
          .union([z.number(), z.string()])
          .describe("欲試算的總金額，須為大於 0 的整數（以付款帳戶幣別計）"),
        ...ledgerIdShape,
      },
    },
    async ({ fromAccountId, totalAmount, ledgerId }) => {
      const scope = scopeFor(ledgerId);
      // 第 1 步：totalAmount 為大於 0 的整數（V1，與 create_credit_card_repayment 逐字相同）
      const numTotal = Number(totalAmount);
      if (!Number.isInteger(numTotal) || numTotal <= 0) {
        throw new Error("還款總金額須為大於 0 的整數");
      }

      // 第 2 步：讀取付款帳戶（V2）
      const fromAccount = queryOne(
        "SELECT id, currency, account_type, name FROM accounts WHERE id = ? AND user_id = ?",
        [fromAccountId, scope.dataOwnerId],
      );
      if (!fromAccount) throw new Error("付款帳戶不存在");

      // 第 3 步：付款帳戶不可為信用卡（V3）
      if ((fromAccount.account_type as string | null) === "信用卡") {
        throw new Error("付款帳戶不可為信用卡");
      }

      const fromCurrency = normalizeCurrency(
        fromAccount.currency as string | null,
      );

      // 第 4 步：collectPayableCards 查詢當下即時取得（V4）
      const cards = collectPayableCards(scope.dataOwnerId, fromAccountId, fromCurrency);
      if (cards.length === 0) {
        throw new Error("此付款帳戶目前沒有可還款的信用卡");
      }

      // 第 5 步：V5
      if (numTotal < cards.length) {
        throw new Error(
          `金額過小，至少需 ${cards.length} 才能讓每張卡都分配到`,
        );
      }

      // 第 6 步：計算分配（唯讀——computeRepaymentAllocation 只呼叫匯率查詢，不寫入任何資料，FR-009）
      const details = computeRepaymentAllocation(
        scope.dataOwnerId,
        fromCurrency,
        numTotal,
        cards,
      );
      const totalDebt = cards.reduce((sum, c) => sum + c.debt, 0);
      const isOverpay = numTotal > totalDebt;
      const overpayAmount = isOverpay ? numTotal - totalDebt : 0;
      const allocations = details.map((d) => ({
        cardId: d.card.id,
        cardName: d.card.name,
        cardCurrency: d.card.currency,
        amount: d.transferAmount,
        amountInCardCurrency: d.inOriginal,
        balanceAfter: d.balanceAfter,
      }));

      // 第 7 步：稽核紀錄（唯讀，action 沿用預設 'mcp_query'，scope = 'credit_card_repayment_preview'）
      return withAudit(credential, "credit_card_repayment_preview", () =>
        toolResult({
          fromAccountId,
          currency: fromCurrency,
          totalAmount: numTotal,
          totalDebt,
          cardCount: cards.length,
          isOverpay,
          overpayAmount,
          allocations,
        }),
      );
    },
  );

  // list_credit_card_repayments：查詢過去已建立的還款紀錄（007-mcp-credit-card-repayment，US3）。
  // 無條件註冊——唯讀工具，不受 allowCreate 影響（FR-011，Clarification）。對頁面內每一列呼叫
  // evaluateRepaymentSummary()（與既有單筆端點同一份陳舊判定，FR-012）。
  server.registerTool(
    "list_credit_card_repayments",
    {
      ...createReadOnlyOAuthToolDescriptor(
        "查詢信用卡還款紀錄",
        "正在查詢還款紀錄…",
        "還款紀錄已載入",
      ),
      description:
        "查詢過去已建立的信用卡總金額還款紀錄（分頁、可依日期篩選），包含每筆的付款帳戶、日期、總金額與各卡實際分配明細；若該筆還款事後被刪除或修改，會明確標示「已與現況不符」。",
      inputSchema: {
        dateFrom: z
          .string()
          .optional()
          .describe("起始日期 YYYY-MM-DD（含當日），依還款日期篩選"),
        dateTo: z
          .string()
          .optional()
          .describe("結束日期 YYYY-MM-DD（含當日），依還款日期篩選"),
        ...ledgerIdShape,
        ...paginationShape,
      },
    },
    async ({ dateFrom, dateTo, ledgerId, page, pageSize }) => {
      const scope = scopeFor(ledgerId);
      return withAudit(credential, "credit_card_repayments_list", () => {
        const {
          page: p,
          pageSize: ps,
          offset,
        } = resolvePagination({ page, pageSize });
        // 組查詢條件：WHERE user_id = ?（必要）＋ dateFrom／dateTo
        let where = "user_id = ?";
        const params: Array<string | number | null> = [scope.dataOwnerId];
        if (dateFrom) {
          where += " AND date >= ?";
          params.push(dateFrom);
        }
        if (dateTo) {
          where += " AND date <= ?";
          params.push(dateTo);
        }

        const totalRow = queryOne(
          `SELECT COUNT(*) AS cnt FROM credit_card_repayment_summaries WHERE ${where}`,
          params,
        );
        const total = Number(totalRow?.cnt ?? 0);

        const rows = queryAll(
          `SELECT id, date, from_account_id, from_account_name, from_currency, total_amount, input_mode, allocations, created_at
         FROM credit_card_repayment_summaries WHERE ${where}
         ORDER BY date DESC, created_at DESC, id DESC LIMIT ? OFFSET ?`,
          [...params, ps, offset],
        );

        // 對每一列呼叫 evaluateRepaymentSummary() 取得各卡 status 與整體 stale（FR-011、FR-012）
        const items = rows.map((row) => {
          const { allocations, stale } = evaluateRepaymentSummary(scope.dataOwnerId, {
            date: String(row.date),
            from_account_id: String(row.from_account_id),
            allocations: String(row.allocations ?? ""),
          });
          return {
            id: row.id,
            date: row.date,
            fromAccount: {
              id: row.from_account_id,
              name: row.from_account_name,
              currency: row.from_currency,
            },
            totalAmount: Number(row.total_amount),
            inputMode: row.input_mode,
            createdAt: toIsoUtc(row.created_at),
            stale,
            allocations,
          };
        });

        return toolResult({
          items,
          total,
          page: p,
          pageSize: ps,
          totalPages: Math.ceil(total / ps),
        });
      });
    },
  );

  // create_transaction 與 create_credit_card_repayment 皆僅在憑證已開啟「允許新增資料」時才註冊；
  // 未開啟的連線的 tools/list 結果裡不存在這兩個工具（FR-003，見 research.md 第 1 節）。兩者綁同一個
  // allowCreate 旗標、同進同出。update_transaction_note 則在「允許更新備註」開啟時另行獨立註冊——
  // 三個 if 各自獨立判斷、不巢狀、不串接，使各種寫入權限彼此獨立。刪除／修改其他欄位的工具則永遠
  // 不存在於任何程式碼路徑，不因權限而有例外——不在本檔任何地方出現。
  if (credential.allowCreate === true) {
    server.registerTool(
      "create_transaction",
      {
        ...createWriteOAuthToolDescriptor(
          "新增交易",
          "正在新增交易…",
          "交易已新增",
        ),
        description:
          "新增一筆一般交易紀錄（收入、支出或轉帳），視同使用者本人手動建立；僅能新增，無法修改或刪除既有資料。",
        inputSchema: {
          type: z
            .string()
            .optional()
            .describe(
              "交易類型：'income'（收入）｜'expense'（支出）｜'transfer'（轉帳）",
            ),
          amount: z
            .union([z.number(), z.string()])
            .optional()
            .describe("交易金額，必須大於 0（以 currency 欄位所指定的幣別計）"),
          currency: z
            .string()
            .optional()
            .describe("ISO 4217 幣別碼，預設 'TWD'"),
          fxRate: z
            .number()
            .optional()
            .describe("手動指定匯率；未提供時自動查匯率；type=transfer 時忽略"),
          date: z
            .string()
            .optional()
            .describe("交易日期 YYYY-MM-DD；未提供時為使用者所屬時區的今天"),
          categoryId: z
            .string()
            .optional()
            .describe(
              "分類 id，要用子分類，不能用父分類（僅 income/expense 有意義；找不到本人所屬分類時視為未分類，不拒絕建立）",
            ),
          accountId: z
            .string()
            .optional()
            .describe(
              "帳戶 id（income/expense 用；使用者僅一個帳戶時可省略，自動代入）",
            ),
          fromAccountId: z
            .string()
            .optional()
            .describe("轉出帳戶 id（type=transfer 時必填，須為本人所有）"),
          toAccountId: z
            .string()
            .optional()
            .describe(
              "轉入帳戶 id（type=transfer 時必填，須為本人所有，不可與 fromAccountId 相同）",
            ),
          note: z
            .string()
            .optional()
            .describe("備註全文；會存入交易本身，但不會寫入稽核日誌"),
          idempotencyKey: z
            .string()
            .optional()
            .describe(
              "冪等鍵；同一憑證在同一帳本 24 小時內以相同值重複呼叫，回傳先前建立結果，不重複建立",
            ),
          ...ledgerIdShape,
        },
      },
      audited("create_transaction", "transactions", async ({
        type,
        amount,
        currency,
        fxRate,
        date: rawDate,
        categoryId,
        accountId,
        fromAccountId,
        toAccountId,
        note,
        idempotencyKey,
        ledgerId,
      }) => {
        // 授權先於冪等快取：離開或被移除後不得再讀回共享帳本的既有回應。
        const scope = scopeFor(ledgerId, true);
        if (idempotencyKey) {
          const cached = queryOne(
            "SELECT response_json FROM mcp_transaction_idempotency WHERE credential_id = ? AND idempotency_key = ? AND ledger_id = ? AND expires_at > ?",
            [credential.credentialId, idempotencyKey, scope.ledgerId, Date.now()],
          );
          if (cached) {
            return toolResult(parseStoredJson(cached.response_json));
          }
        }

        if (type !== "income" && type !== "expense" && type !== "transfer") {
          throw new Error("交易類型無效");
        }
        const numAmount = Number(amount);
        if (!Number.isFinite(numAmount) || numAmount <= 0) {
          throw new Error("金額必須大於 0");
        }
        let date: string;
        if (rawDate == null || String(rawDate).trim() === "") {
          date = todayInUserTz(scope.timezone);
        } else {
          date = normalizeDate(rawDate);
        }
        if (!date || !isValidIsoDate(date)) {
          throw new Error("日期格式無效");
        }

        let response: Record<string, unknown> = {};
        let transactionIdForAudit = "";
        let linkedTransactionIdForAudit = "";
        let summary = "";

        if (type === "transfer") {
          if (!fromAccountId || !toAccountId) throw new Error("缺少帳戶資訊");
          if (fromAccountId === toAccountId)
            throw new Error("轉出與轉入帳戶不可相同");
          const fromAccount = queryOne(
            "SELECT id, currency FROM accounts WHERE id = ? AND user_id = ?",
            [fromAccountId, scope.dataOwnerId],
          );
          const toAccount = queryOne(
            "SELECT id, currency FROM accounts WHERE id = ? AND user_id = ?",
            [toAccountId, scope.dataOwnerId],
          );
          if (!fromAccount || !toAccount) throw new Error("帳戶不存在或無權限");
          const fromCurrency = normalizeCurrency(
            fromAccount.currency as string | null,
          );
          const toCurrency = normalizeCurrency(
            toAccount.currency as string | null,
          );
          if (fromCurrency !== toCurrency) {
            throw new Error(
              "CrossCurrencyTransfer：跨幣別請分開記一筆支出＋一筆收入",
            );
          }

          const converted = convertToTwd(numAmount, fromCurrency, null, scope.dataOwnerId);
          const pair = insertTransferPair({
            userId: scope.dataOwnerId,
            fromAccountId,
            toAccountId,
            fromCurrency,
            toCurrency,
            twdAmount: converted.twdAmount,
            originalAmount: converted.originalAmount,
            fxRate: converted.fxRate,
            date,
            note: note || "轉帳",
            aiCreated: true,
          });
          response = {
            transferOut: pair.transferOut,
            transferIn: pair.transferIn,
          };
          transactionIdForAudit = pair.transferOut.id;
          linkedTransactionIdForAudit = pair.transferIn.id;
          summary = `轉帳 ${converted.originalAmount} 元`;
        } else {
          const accounts = queryAll(
            "SELECT id, category, account_type, is_active FROM accounts WHERE user_id = ?",
            [scope.dataOwnerId],
          );
          let resolvedAccountId: string;
          if (accountId) {
            if (!accounts.some((a) => String(a.id) === accountId))
              throw new Error("帳戶不存在或無權限");
            resolvedAccountId = accountId;
          } else if (accounts.length === 1) {
            resolvedAccountId = String(accounts[0].id);
          } else if (accounts.length === 0) {
            throw new Error("帳戶不存在或無權限");
          } else {
            throw new Error("使用者名下有多個帳戶，請指定 accountId");
          }
          const selectedAccount = accounts.find((a) => String(a.id) === resolvedAccountId);
          const isCreditCard = selectedAccount?.category === "credit_card" || selectedAccount?.account_type === "信用卡";
          if (type === "expense" && isCreditCard && selectedAccount?.is_active === 0) {
            throw new Error("此信用卡已停用，無法新增刷卡消費");
          }

          let resolvedCategoryId: string | null = null;
          if (categoryId) {
            const owned = queryOne(
              "SELECT id, parent_id FROM categories WHERE id = ? AND user_id = ?",
              [categoryId, scope.dataOwnerId],
            );
            // 網頁與公開 API 都不接受父分類，之後在網頁編輯會存不了。
            if (owned && !owned.parent_id) {
              throw new Error("交易必須指派至子分類，不能直接掛在父分類底下");
            }
            resolvedCategoryId = owned ? categoryId : null;
          }

          const converted = convertToTwd(
            numAmount,
            currency || "TWD",
            fxRate,
            scope.dataOwnerId,
          );
          const fxFee = resolveOverseasFee({
            userId: scope.dataOwnerId,
            accountId: resolvedAccountId,
            currency: converted.currency,
            twdBase: converted.twdAmount,
            clientFxFee: undefined,
          });
          const twdAmountInt = computeTwdAmount(
            Math.round(converted.originalAmount * 100) / 100,
            converted.fxRate,
            0,
          );

          const created = insertIncomeExpenseTransaction({
            userId: scope.dataOwnerId,
            type,
            twdAmount: twdAmountInt,
            currency: converted.currency,
            originalAmount: converted.originalAmount,
            fxRate: converted.fxRate,
            fxFee,
            date,
            categoryId: resolvedCategoryId,
            accountId: resolvedAccountId,
            note: note || "",
            excludeFromStats: false,
            aiCreated: true,
          });
          response = {
            id: created.id,
            type,
            amount: converted.originalAmount,
            currency: converted.currency,
            date,
            categoryId: resolvedCategoryId,
            accountId: resolvedAccountId,
            note: note || "",
            createdAt: toIsoUtc(created.updatedAt),
          };
          transactionIdForAudit = created.id;
          summary = `${TRANSACTION_TYPE_LABELS[type]} ${converted.originalAmount} 元`;
          emitTransactionEvent(scope.dataOwnerId, "transaction.created", {
            id: created.id,
            type,
            amount: twdAmountInt,
            currency: converted.currency,
            date,
            account_id: resolvedAccountId,
            category_id: resolvedCategoryId,
            note: note || "",
          });
        }

        if (idempotencyKey) {
          const idemNow = Date.now();
          getDB().run(
            `INSERT INTO mcp_transaction_idempotency
             (id, credential_id, ledger_id, user_id, idempotency_key, transaction_id, linked_transaction_id, response_json, created_at, expires_at)
             VALUES (?,?,?,?,?,?,?,?,?,?)
             ${REPLACE_EXPIRED_KEY}`,
            [
              uid(),
              credential.credentialId,
              scope.ledgerId,
              scope.dataOwnerId,
              idempotencyKey,
              transactionIdForAudit,
              linkedTransactionIdForAudit,
              JSON.stringify(response),
              idemNow,
              idemNow + IDEMPOTENCY_TTL_MS,
            ],
          );
          saveDB();
          // 極端併發：兩個相同 key 的請求同時通過命中檢查，衝突後改讀已存在列，確保回應與稽核不重複建立。
          const stored = queryOne(
            "SELECT response_json FROM mcp_transaction_idempotency WHERE credential_id = ? AND idempotency_key = ? AND ledger_id = ?",
            [credential.credentialId, idempotencyKey, scope.ledgerId],
          );
          if (stored) response = parseStoredJson(stored.response_json);
        }

        return withAudit(
          credential,
          undefined,
          () => toolResult(response),
          "mcp_create_transaction",
          {
            transaction_id: transactionIdForAudit,
            transaction_summary: summary,
          },
          { scope, tool: "create_transaction" },
        );
      }),
    );

    // create_credit_card_repayment：以一個總金額代使用者送出信用卡還款（007-mcp-credit-card-repayment）。
    // 驗證規則與錯誤訊息逐字重用既有 POST /api/accounts/credit-card-repayment 路由（research.md 第 4 節）；
    // 計算與寫入呼叫 lib/creditCardRepayment.ts 的共用函式，與既有路由同一份實作（FR-002、FR-010）。
    // 不在此 handler 內另寫權限判斷——此 registerTool() 呼叫本身就在 `if (allowCreate === true)` 區塊內，
    // 結構性保證未授權連線看不到此工具（FR-003）。
    server.registerTool(
      "create_credit_card_repayment",
      {
        ...createWriteOAuthToolDescriptor(
          "信用卡總金額還款",
          "正在送出信用卡還款…",
          "信用卡還款已完成",
        ),
        description:
          "以一個總金額代使用者送出信用卡還款，視同使用者本人在網頁版或行動 App 操作；系統會依各卡目前欠款自動等比例分配，無需逐張提供金額。",
        inputSchema: {
          fromAccountId: z
            .string()
            .describe(
              "付款帳戶 id（須為本人所有，且不可為信用卡帳戶，可由 list_accounts 取得）",
            ),
          totalAmount: z
            .union([z.number(), z.string()])
            .describe("本次還款總金額，須為大於 0 的整數（以付款帳戶幣別計）"),
          date: z
            .string()
            .optional()
            .describe("還款日期 YYYY-MM-DD；未提供時為使用者所屬時區的今天"),
          idempotencyKey: z
            .string()
            .optional()
            .describe(
              "冪等鍵；同一憑證在同一帳本 24 小時內以相同值重複呼叫，回傳先前建立結果，不重複建立",
            ),
          ...ledgerIdShape,
        },
      },
      audited("create_credit_card_repayment", "credit_card_repayments", async ({
        fromAccountId,
        totalAmount,
        date: rawDate,
        idempotencyKey,
        ledgerId,
      }) => {
        // 授權先於冪等快取：離開或被移除後不得再讀回共享帳本的既有回應。
        const scope = scopeFor(ledgerId, true);
        // 第 1 步：冪等鍵命中檢查（比照既有 create_transaction，FR-008）
        if (idempotencyKey) {
          const cached = queryOne(
            "SELECT response_json FROM mcp_transaction_idempotency WHERE credential_id = ? AND idempotency_key = ? AND ledger_id = ? AND expires_at > ?",
            [credential.credentialId, idempotencyKey, scope.ledgerId, Date.now()],
          );
          if (cached) {
            return toolResult(parseStoredJson(cached.response_json));
          }
        }

        // 第 2 步：totalAmount 為大於 0 的整數（V1，訊息逐字元重用既有路由）
        const numTotal = Number(totalAmount);
        if (!Number.isInteger(numTotal) || numTotal <= 0) {
          throw new Error("還款總金額須為大於 0 的整數");
        }

        // 第 3 步：讀取付款帳戶（V2）
        const fromAccount = queryOne(
          "SELECT id, currency, account_type, name FROM accounts WHERE id = ? AND user_id = ?",
          [fromAccountId, scope.dataOwnerId],
        );
        if (!fromAccount) throw new Error("付款帳戶不存在");

        // 第 4 步：付款帳戶不可為信用卡（V3）
        if ((fromAccount.account_type as string | null) === "信用卡") {
          throw new Error("付款帳戶不可為信用卡");
        }

        // 第 5 步：日期解析（比照既有 create_transaction；共享帳本以帳本時區為準，個人帳本仍為使用者時區）
        let date: string;
        if (rawDate == null || String(rawDate).trim() === "") {
          date = todayInUserTz(scope.timezone);
        } else {
          date = normalizeDate(rawDate);
        }
        if (!isValidIsoDate(date)) throw new Error("日期格式無效");

        const fromCurrency = normalizeCurrency(
          fromAccount.currency as string | null,
        );

        // 第 6 步：collectPayableCards 送出當下重新取得（FR-010），V4
        const cards = collectPayableCards(scope.dataOwnerId, fromAccountId, fromCurrency);
        if (cards.length === 0) {
          throw new Error("此付款帳戶目前沒有可還款的信用卡");
        }

        // 第 7 步：V5
        if (numTotal < cards.length) {
          throw new Error(
            `金額過小，至少需 ${cards.length} 才能讓每張卡都分配到`,
          );
        }

        // 第 8-9 步：計算分配 → 原子寫入（aiCreated: true，FR-007）。
        // 不額外包 try/catch——任一步驟拋出的例外直接讓 MCP SDK 轉為 isError: true，
        // 比照既有 create_transaction 的既有手法（不像 HTTP 路由需要固定訊息殼）。
        const details = computeRepaymentAllocation(
          scope.dataOwnerId,
          fromCurrency,
          numTotal,
          cards,
        );
        const { summaryId, allocations } = executeRepayment({
          userId: scope.dataOwnerId,
          fromAccountId,
          fromAccountName: fromAccount.name as string,
          fromCurrency,
          date,
          totalAmount: numTotal,
          inputMode: "total",
          details,
          aiCreated: true,
        });

        // 第 10 步：寫入冪等鍵（transaction_id 存 summaryId、linked_transaction_id 存空字串，research.md 第 6 節）
        let response = {
          ok: true,
          summaryId,
          date,
          fromAccountId,
          currency: fromCurrency,
          totalAmount: numTotal,
          allocations,
        };
        if (idempotencyKey) {
          const idemNow = Date.now();
          getDB().run(
            `INSERT INTO mcp_transaction_idempotency
             (id, credential_id, ledger_id, user_id, idempotency_key, transaction_id, linked_transaction_id, response_json, created_at, expires_at)
             VALUES (?,?,?,?,?,?,?,?,?,?)
             ${REPLACE_EXPIRED_KEY}`,
            [
              uid(),
              credential.credentialId,
              scope.ledgerId,
              scope.dataOwnerId,
              idempotencyKey,
              summaryId,
              "",
              JSON.stringify(response),
              idemNow,
              idemNow + IDEMPOTENCY_TTL_MS,
            ],
          );
          saveDB();
          // 極端併發：兩個相同 key 的請求同時通過命中檢查，衝突後改讀已存在列，確保回應不重複建立。
          const stored = queryOne(
            "SELECT response_json FROM mcp_transaction_idempotency WHERE credential_id = ? AND idempotency_key = ? AND ledger_id = ?",
            [credential.credentialId, idempotencyKey, scope.ledgerId],
          );
          if (stored)
            response = parseStoredJson<typeof response>(stored.response_json);
        }

        // 第 11 步：稽核紀錄（僅成功時，FR-013）——metadata 僅含摘要 id 與一句總額摘要，不含逐卡明細
        return withAudit(
          credential,
          undefined,
          () => toolResult(response),
          "mcp_create_credit_card_repayment",
          {
            repayment_summary_id: summaryId,
            transaction_summary: `信用卡還款 ${numTotal} 元`,
          },
          { scope, tool: "create_credit_card_repayment" },
        );
      }),
    );
  }

  // update_transaction_note 僅在憑證已開啟「允許更新備註」時才註冊；與上面的 create_transaction
  // 各自獨立判斷，不巢狀、不串接（FR-005 權限獨立性）。
  if (credential.allowUpdateNote === true) {
    server.registerTool(
      "update_transaction_note",
      {
        ...createUpdateOAuthToolDescriptor(
          "更新交易備註",
          "正在更新備註…",
          "備註已更新",
        ),
        description:
          "更新一筆既有交易紀錄的備註文字，視同使用者本人手動編輯備註；僅能修改備註，無法變更日期、類型、分類、金額、帳戶，也無法刪除任何資料。",
        // 不得改用 .strict()：zod 物件預設剝除未宣告鍵，正是 FR-002／User Story 3 情境 2 要求的
        // 「夾帶其他欄位不失敗也不生效」行為。不提供陣列／批次參數（FR-001）、idempotencyKey
        // （research.md 第 8 節）或 expectedUpdatedAt（research.md 第 5 節）。
        inputSchema: {
          transactionId: z
            .string()
            .describe(
              "要更新備註的交易 id（須為本人名下既有交易，可由 list_transactions 取得）",
            ),
          note: z
            .string()
            .describe("新的備註全文；空字串代表清空備註；長度上限 200 字"),
          ...ledgerIdShape,
        },
      },
      audited("update_transaction_note", "transactions", async ({ transactionId, note, ledgerId }) => {
        // 處理順序第 1-3 步：前置檢查，順序不可調換，任一失敗皆不變更任何資料、不寫入稽核。
        // 先解析帳本授權，viewer 一律不得寫入（issue #281）。
        const scope = scopeFor(ledgerId, true);
        if (String(note).length > TRANSACTION_NOTE_MAX_LENGTH) {
          throw new Error(`備註長度不可超過 ${TRANSACTION_NOTE_MAX_LENGTH} 字`);
        }
        // 欄位清單須逐一列舉、禁止省略號；須涵蓋 findTransactionEditBlock() 讀取的所有欄位。
        const row = queryOne(
          "SELECT id, is_fx_fee FROM transactions WHERE id = ? AND user_id = ?",
          [transactionId, scope.dataOwnerId],
        );
        if (!row) {
          throw new Error("交易不存在或無權限");
        }
        const editBlock = findTransactionEditBlock({
          is_fx_fee: row.is_fx_fee as number | null,
        });
        if (editBlock) {
          throw new Error(editBlock.message);
        }

        // 處理順序第 4 步：單一 SQL 陳述式同時寫入新備註、快照（pre_ai_note = note 於同一陳述式內
        // 取得異動前的舊值）與旗標，嚴禁讀改寫（FR-002、並行編輯保證；005 FR-003/FR-007）。
        getDB().run(
          "UPDATE transactions SET note = ?, pre_ai_note = note, note_ai_modified = 1, updated_at = ? WHERE id = ? AND user_id = ?",
          [note, Date.now(), transactionId, scope.dataOwnerId],
        );
        saveDB();

        // 處理順序第 5 步：重新查詢該列以組出回應（FR-015），比照 list_transactions 的查詢形狀。
        const updated = queryOne(
          `SELECT t.*, c.name AS category_name, a.name AS account_name
           FROM transactions t
           LEFT JOIN categories c ON c.id = t.category_id AND c.user_id = t.user_id
           LEFT JOIN accounts a ON a.id = t.account_id AND a.user_id = t.user_id
           WHERE t.id = ? AND t.user_id = ?`,
          [transactionId, scope.dataOwnerId],
        );
        const transaction = mapTransactionRowForMcp(
          updated as Record<string, string | number | null>,
        );
        const response = { ok: true, transaction };
        emitTransactionEvent(scope.dataOwnerId, "transaction.updated", {
          ...transaction,
          account_id: transaction.accountId,
          category_id: transaction.categoryId,
        });

        // 處理順序第 6 步：寫入稽核（僅成功時，FR-012）。metadata 只放 transaction_id——刻意不加
        // transaction_summary（本功能不變更金額，違反 FR-012 保守揭露原則），更絕對不得放備註內容。
        return withAudit(
          credential,
          undefined,
          () => toolResult(response),
          "mcp_update_transaction_note",
          { transaction_id: transactionId },
          { scope, tool: "update_transaction_note" },
        );
      }),
    );
  }

  return server;
}
