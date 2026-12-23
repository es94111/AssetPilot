import { nodeRunsJob } from "./goJobs";
import { NextResponse, type NextRequest } from "next/server";
import { getDB, queryOne, saveDB } from "./db";
import { isLedgerDataPath, resolveLedgerAccess, type LedgerRole } from "./ledgerPolicy";
import { processRecurringForUser } from "./recurringHelpers";
import { uid } from "./userDefaults";
import { todayInUserTz } from "./userTime";

type LedgerLookup = Record<string, string | number | null>;

const READ_ONLY_METHODS = new Set(["GET", "HEAD", "OPTIONS"]);
const recurringChecks = new Map<string, string>();
const stockRecurringChecks = new Map<string, string>();
type StockRecurringResult = { generated: number; skipped: number; postponed: number };
type StockRecurringRun = { duePlanIds: Set<string>; promise: Promise<StockRecurringResult> };
const stockRecurringInflight = new Map<string, StockRecurringRun>();
const auditContexts = new WeakMap<object, {
  ledgerId: string;
  actorUserId: string;
  actorEmail: string;
  role: LedgerRole;
}>();

export function withLedgerWriteAudit<Args extends unknown[]>(
  handler: (request: NextRequest, ...args: Args) => Promise<NextResponse>,
): (request: NextRequest, ...args: Args) => Promise<NextResponse> {
  return async (request, ...args) => {
    try {
      const response = await handler(request, ...args);
      const context = auditContexts.get(request);
      if (context) {
        auditRequest(request, context.ledgerId, context.actorUserId, context.actorEmail,
          context.role, response.status < 400 ? "success" : "failed");
      }
      return response;
    } catch (error) {
      const context = auditContexts.get(request);
      if (context) {
        auditRequest(request, context.ledgerId, context.actorUserId, context.actorEmail,
          context.role, "failed");
      }
      throw error;
    }
  };
}

function requestPath(request: any): string {
  if (typeof request?.nextUrl?.pathname === "string") return request.nextUrl.pathname;
  try {
    return new URL(String(request?.url || ""), "http://localhost").pathname;
  } catch {
    return "";
  }
}

export function isLedgerDataApiRequest(request: any): boolean {
  return isLedgerDataPath(requestPath(request));
}

export function ensurePersonalLedger(userId: string): string {
  const ledgerId = `personal:${userId}`;
  const now = Date.now();
  getDB().run(
    `INSERT INTO financial_ledgers
     (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at)
     SELECT ?, 'Personal ledger', id, id, 0, ?, ?
       FROM users WHERE id = ? FOR KEY SHARE
     ON CONFLICT (id) DO NOTHING`,
    [ledgerId, now, now, userId],
  );
  getDB().run(
    `WITH active_user AS MATERIALIZED (SELECT id FROM users WHERE id = ? FOR KEY SHARE)
     INSERT INTO ledger_members (ledger_id, user_id, role, joined_at)
     SELECT ledger.id, active_user.id, 'owner', ?
       FROM active_user
       JOIN financial_ledgers ledger ON ledger.owner_user_id = active_user.id
       WHERE ledger.id = ? AND ledger.is_shared = 0 FOR KEY SHARE OF ledger
     ON CONFLICT (ledger_id, user_id) DO NOTHING`,
    [userId, now, ledgerId],
  );
  return ledgerId;
}

export function writeLedgerAudit(input: {
  ledgerId: string;
  actorUserId: string;
  actorEmail?: string;
  actorRole: LedgerRole;
  action: string;
  resourceType?: string;
  resourceId?: string;
  result: string;
  ipAddress?: string;
  userAgent?: string;
  metadata?: Record<string, unknown>;
}): void {
  getDB().run(
    `INSERT INTO ledger_audit_log
     (id, ledger_id, actor_user_id, actor_email, actor_role, action, resource_type, resource_id,
      result, ip_address, user_agent, metadata, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      uid(),
      input.ledgerId,
      input.actorUserId,
      input.actorEmail || "",
      input.actorRole,
      input.action,
      input.resourceType || "",
      input.resourceId || "",
      input.result,
      input.ipAddress || "",
      input.userAgent || "",
      JSON.stringify(input.metadata || {}),
      Date.now(),
    ],
  );
  saveDB();
}

function auditRequest(
  request: any,
  ledgerId: string,
  actorUserId: string,
  actorEmail: string,
  role: LedgerRole,
  result: string,
): void {
  const path = requestPath(request);
  const segments = path.split("/").filter(Boolean);
  writeLedgerAudit({
    ledgerId,
    actorUserId,
    actorEmail,
    actorRole: role,
    action: `${String(request?.method || "POST").toUpperCase()} ${path}`,
    resourceType: segments[1] || "",
    resourceId: segments[2] || "",
    result,
    ipAddress: String(request?.headers?.get?.("x-forwarded-for") || "")
      .split(",")[0]
      .trim(),
    userAgent: request?.headers?.get?.("user-agent") || "",
  });
}

export function processDueRecurringForLedger(
  dataOwnerId: string,
  timezone: string,
  context: { ledgerId: string; actorUserId: string; actorEmail: string; role: LedgerRole },
): void {
  if (!nodeRunsJob("recurring")) return;
  const today = todayInUserTz(timezone || "Asia/Taipei");
  const version = queryOne(
    "SELECT COALESCE(MAX(updated_at), 0) AS updated_at FROM recurring WHERE user_id = ?",
    [dataOwnerId],
  );
  const cacheKey = `${today}:${version?.updated_at || 0}`;
  if (recurringChecks.get(dataOwnerId) === cacheKey) return;
  const db = getDB();
  db.run('BEGIN');
  try {
    queryOne('SELECT id FROM financial_ledgers WHERE id = ? FOR UPDATE', [context.ledgerId]);
    const member = queryOne('SELECT role FROM ledger_members WHERE ledger_id = ? AND user_id = ?', [context.ledgerId, context.actorUserId]);
    if (member?.role === 'owner' || member?.role === 'editor') {
      const generated = processRecurringForUser(dataOwnerId, { userTimezone: timezone, maxSync: Infinity });
      if (generated > 0) {
        writeLedgerAudit({
          ledgerId: context.ledgerId,
          actorUserId: context.actorUserId,
          actorEmail: context.actorEmail,
          actorRole: member.role,
          action: 'recurring.generated',
          resourceType: 'transactions',
          result: 'success',
          metadata: { generated },
        });
      }
    }
    db.run('COMMIT');
    recurringChecks.set(dataOwnerId, cacheKey);
  } catch (error) {
    db.run('ROLLBACK');
    recurringChecks.delete(dataOwnerId);
    console.error("[ledger] Failed to process shared-ledger recurring transactions", error);
  }
}

/** 計畫停住時每小時都會再試，和上一筆失敗相同而且計畫沒有變動時不重複記錄。 */
function isRepeatedStockRecurringFailure(ledgerId: string, dataOwnerId: string, metadata: Record<string, unknown>): boolean {
  const last = queryOne(
    `SELECT result, metadata, created_at FROM ledger_audit_log
      WHERE ledger_id = ? AND action = 'stock_recurring.generated' ORDER BY created_at DESC, id DESC LIMIT 1`,
    [ledgerId],
  );
  if (last?.result !== "failed") return false;
  const changed = queryOne("SELECT COALESCE(MAX(updated_at), 0) AS at FROM stock_recurring WHERE user_id = ?", [dataOwnerId]);
  if (Number(changed?.at) > Number(last.created_at)) return false;
  let before: Record<string, unknown> = {};
  try {
    before = JSON.parse(String(last.metadata));
  } catch {
    return false;
  }
  return ["generated", "skipped", "postponed", "error"].every((key) => before[key] === metadata[key]);
}

function startStockRecurringRun(
  dataOwnerId: string,
  timezone: string,
  context: { ledgerId: string; actorUserId: string; actorEmail: string; role: LedgerRole },
): StockRecurringRun {
  const ledgerTimezone = timezone || "Asia/Taipei";
  const today = todayInUserTz(ledgerTimezone);
  const { ledgerId } = context;
  const run = { duePlanIds: new Set<string>(), promise: Promise.resolve({ generated: 0, skipped: 0, postponed: 0 }) };
  const operation = import("./stockRecurringHelpers")
    .then(({ getDueStockRecurringPlanIds, processStockRecurringForUser }) => {
      run.duePlanIds = new Set(getDueStockRecurringPlanIds(dataOwnerId, ledgerTimezone));
      return processStockRecurringForUser(dataOwnerId, { userTimezone: ledgerTimezone });
    })
    .then((result) => {
      const counts = { generated: result.generated, skipped: result.skipped, postponed: result.postponed };
      if (result.generated > 0
        || ((result.skipped > 0 || result.postponed > 0) && !isRepeatedStockRecurringFailure(ledgerId, dataOwnerId, counts))) {
        writeLedgerAudit({
          ledgerId,
          actorUserId: context.actorUserId,
          actorEmail: context.actorEmail,
          actorRole: context.role,
          action: "stock_recurring.generated",
          resourceType: "stock_transactions",
          result: result.generated > 0 ? "success" : "failed",
          metadata: { ...counts, timezone: ledgerTimezone, asOfDate: today },
        });
      }
      return result;
    })
    .catch((error) => {
      stockRecurringChecks.delete(ledgerId);
      const message = String(error?.message || error).slice(0, 200);
      try {
        if (!isRepeatedStockRecurringFailure(ledgerId, dataOwnerId, { error: message })) writeLedgerAudit({
          ledgerId,
          actorUserId: context.actorUserId,
          actorEmail: context.actorEmail,
          actorRole: context.role,
          action: "stock_recurring.generated",
          resourceType: "stock_transactions",
          result: "failed",
          metadata: { timezone: ledgerTimezone, asOfDate: today, error: message },
        });
      } catch (auditError) {
        console.error("[ledger] Failed to audit shared-ledger stock recurring failure", auditError);
      }
      throw error;
    })
    .finally(() => {
      if (stockRecurringInflight.get(ledgerId) === run) stockRecurringInflight.delete(ledgerId);
    });
  run.promise = operation;
  stockRecurringInflight.set(ledgerId, run);
  return run;
}

export async function processStockRecurringForLedger(
  dataOwnerId: string,
  timezone: string,
  context: { ledgerId: string; actorUserId: string; actorEmail: string; role: LedgerRole },
): Promise<StockRecurringResult> {
  const ledgerTimezone = timezone || "Asia/Taipei";
  const totals: StockRecurringResult = { generated: 0, skipped: 0, postponed: 0 };
  while (true) {
    const run = stockRecurringInflight.get(context.ledgerId)
      || startStockRecurringRun(dataOwnerId, ledgerTimezone, context);
    const result = await run.promise;
    totals.generated += result.generated;
    totals.skipped += result.skipped;
    totals.postponed += result.postponed;

    const { getDueStockRecurringPlanIds } = await import("./stockRecurringHelpers");
    const newlyDue = getDueStockRecurringPlanIds(dataOwnerId, ledgerTimezone)
      .some((planId) => !run.duePlanIds.has(planId));
    if (!newlyDue) return totals;
  }
}

function processDueStockRecurringForLedger(
  dataOwnerId: string,
  timezone: string,
  context: { ledgerId: string; actorUserId: string; actorEmail: string; role: LedgerRole },
): void {
  if (!nodeRunsJob("stock-recurring")) return;
  const ledgerTimezone = timezone || "Asia/Taipei";
  const today = todayInUserTz(ledgerTimezone);
  const version = queryOne(
    `SELECT COUNT(*) AS cnt,
            COALESCE(MAX(COALESCE(updated_at, created_at, 0)), 0) AS updated_at,
            COALESCE(MAX(COALESCE(last_generated, '')), '') AS last_generated
     FROM stock_recurring WHERE user_id = ?`,
    [dataOwnerId],
  );
  const ledgerId = context.ledgerId;
  // 收盤價要等到下午才公布，所以每小時再看一次。查不到股價時也一樣，免得每個請求都留下一筆失敗的稽核。
  const hour = new Date().getUTCHours();
  const cacheKey = `${ledgerTimezone}:${today}:${hour}:${version?.cnt || 0}:${version?.updated_at || 0}:${version?.last_generated || ""}`;
  if (stockRecurringChecks.get(ledgerId) === cacheKey) return;

  stockRecurringChecks.set(ledgerId, cacheKey);
  void processStockRecurringForLedger(dataOwnerId, ledgerTimezone, context).catch((error) => {
    stockRecurringChecks.delete(ledgerId);
    console.error("[ledger] Failed to process shared-ledger stock recurring investments", error);
  });
}

export function lookupMemberLedger(actorUserId: string, ledgerId: string): LedgerLookup | null {
  return queryOne(
    `SELECT l.id, l.data_owner_id, l.is_shared, l.timezone, m.role
     FROM financial_ledgers l
     JOIN ledger_members m ON m.ledger_id = l.id AND m.user_id = ?
     WHERE l.id = ?`,
    [actorUserId, ledgerId],
  ) as LedgerLookup | null;
}

export function ledgerTimezoneForUser(ledger: LedgerLookup | null, userTimezone: string): string {
  return Number(ledger?.is_shared) === 1 ? String(ledger?.timezone || 'Asia/Taipei') : userTimezone;
}

export function applyLedgerContext<T extends { userId: string; userTimezone: string }>(
  request: any,
  auth: T,
  options: { skipAutomaticProcessing?: boolean } = {},
): (T & {
  actorUserId: string;
  ledgerId: string;
  ledgerRole: LedgerRole;
  isSharedLedger: boolean;
}) | NextResponse {
  const actorUserId = auth.userId;
  const actorEmail = String((auth as { email?: unknown }).email || "");
  const headerLedgerId = String(request?.headers?.get?.("x-ledger-id") || "").trim();
  const url = new URL(String(request?.url || ""), "http://localhost");
  const queryLedgerId = (url.searchParams.get("ledgerId") || "").trim();
  if (headerLedgerId && queryLedgerId && headerLedgerId !== queryLedgerId) {
    return NextResponse.json({ error: "帳本識別碼不一致" }, { status: 400 });
  }
  const ledgerId = headerLedgerId || queryLedgerId || ensurePersonalLedger(actorUserId);
  const ledger = lookupMemberLedger(actorUserId, ledgerId);

  const decision = resolveLedgerAccess({
    role: ledger?.role,
    method: request?.method || "GET",
    memberFound: !!ledger,
  });
  if (!decision.allowed) {
    if (ledger && decision.reason === "read-only") {
      auditRequest(request, ledgerId, actorUserId, actorEmail, "viewer", "denied_read_only");
      return NextResponse.json(
        { error: "此帳本為唯讀，無法修改資料" },
        { status: 403 },
      );
    }
    return NextResponse.json(
      { error: "找不到帳本或沒有存取權" },
      { status: 404 },
    );
  }

  const method = String(request?.method || "GET").toUpperCase();
  if (!READ_ONLY_METHODS.has(method)) {
    auditContexts.set(request, { ledgerId, actorUserId, actorEmail, role: decision.role });
  }

  const dataOwnerId = String(ledger?.data_owner_id || "");
  if (!options.skipAutomaticProcessing && dataOwnerId && dataOwnerId !== actorUserId && decision.role !== "viewer") {
    const timezone = String(ledger?.timezone || "Asia/Taipei");
    const context = { ledgerId, actorUserId, actorEmail, role: decision.role };
    processDueRecurringForLedger(dataOwnerId, timezone, context);
    if (
      Number(ledger?.is_shared) === 1 &&
      !(String(request?.method || "GET").toUpperCase() === "POST" && requestPath(request) === "/api/stock-recurring/process")
    ) {
      processDueStockRecurringForLedger(dataOwnerId, timezone, context);
    }
  }
  return {
    ...auth,
    userId: dataOwnerId,
    userTimezone: ledgerTimezoneForUser(ledger, auth.userTimezone),
    actorUserId,
    ledgerId,
    ledgerRole: decision.role,
    isSharedLedger: Number(ledger?.is_shared) === 1,
  };
}
