import { executionAsyncId } from "node:async_hooks";
import { randomUUID } from "node:crypto";
import { buildPgConnectionConfig } from "./postgresConnection";

type DbValue = string | number | null | Uint8Array;
type DbRow = Record<string, string | number | null>;
type RuntimeWorker = import("worker_threads").Worker;

interface PgQueryResult {
  rows: DbRow[];
  fields: string[];
  rowCount: number;
}

interface PgWorkerPayload {
  ok: boolean;
  result?: PgQueryResult;
  error?: string;
  code?: string;
}

interface StatementLike {
  bind(params?: DbValue[]): void;
  step(): boolean;
  getAsObject(): DbRow;
  free(): void;
}

const RESULT_BUFFER_BYTES = Number(
  process.env.POSTGRES_SYNC_RESULT_BUFFER_BYTES || 64 * 1024 * 1024,
);
let resultBuffer: SharedArrayBuffer | null = null;

let worker: RuntimeWorker | null = null;
let lastRowsModified = 0;

function getWorker(): RuntimeWorker {
  if (!worker) {
    // SAFETY: the supported Node.js runtime exposes getBuiltinModule; this
    // structural cast avoids importing worker_threads into the Next bundle.
    const workerThreads = (
      process as unknown as {
        getBuiltinModule?: (name: string) => typeof import("worker_threads");
      }
    ).getBuiltinModule?.("worker_threads");
    if (!workerThreads)
      throw new Error("worker_threads module is not available");
    // The pool config is built here (not inside the worker) so that
    // lib/postgresConnection.ts stays the single source of truth for
    // Supabase detection, TLS defaults and pool sizing; the worker only
    // receives the plain, cloneable result via workerData.
    worker = new workerThreads.Worker(`${process.cwd()}/lib/pgSyncWorker.cjs`, {
      workerData: {
        pgPoolConfig: buildPgConnectionConfig(process.env.DATABASE_URL),
      },
    });
    // Every query waits for the worker synchronously (Atomics.wait), so the
    // worker never has to keep the process alive by itself. Without unref, a
    // fire-and-forget query after close() (request maintenance) respawns the
    // worker and scripts or test files never exit.
    worker.unref();
  }
  return worker;
}

function pgTypeofExpression(sql: string): string {
  return sql.replace(/typeof\s*\(\s*([^)]+?)\s*\)/gi, "pg_typeof($1)::text");
}

function translatePlaceholders(
  sql: string,
  params: DbValue[],
): { sql: string; params: DbValue[] } {
  let out = "";
  const outParams: DbValue[] = [];
  let paramIndex = 0;
  let inSingle = false;
  let inDouble = false;

  for (let i = 0; i < sql.length; i += 1) {
    const char = sql[i];
    const next = sql[i + 1];

    if (char === "'" && !inDouble) {
      out += char;
      if (inSingle && next === "'") {
        out += next;
        i += 1;
      } else {
        inSingle = !inSingle;
      }
      continue;
    }
    if (char === '"' && !inSingle) {
      out += char;
      inDouble = !inDouble;
      continue;
    }
    if (char !== "?" || inSingle || inDouble) {
      out += char;
      continue;
    }

    const value = params[paramIndex++];
    const before = out;
    let j = before.length - 1;
    while (j >= 0 && /\s/u.test(before[j])) j -= 1;
    const opEnd = j + 1;
    while (j >= 0 && /[A-Za-z]/u.test(before[j])) j -= 1;
    const op = before.slice(j + 1, opEnd).toUpperCase();

    if (op === "IS") {
      out = before.slice(0, j + 1).replace(/\s+$/u, "");
      if (value === null || value === undefined) {
        out += " IS NULL";
      } else {
        out += ` = $${outParams.length + 1}`;
        outParams.push(value);
      }
    } else {
      out += `$${outParams.length + 1}`;
      outParams.push(value);
    }
  }

  return { sql: out, params: outParams };
}

// PostgreSQL 的 INTEGER 只有 32 位元（上限 ~21 億）。
// 本專案多數 *_at 欄位儲存 Unix 毫秒時間戳（Constitution 原則 IV），會超出 int4 範圍，
// 因此在建表／改表 DDL 時將 INTEGER 一律改用 BIGINT。
function translateDdlTypes(sql: string): string {
  const head = sql.slice(0, 12).toUpperCase();
  if (head.startsWith("CREATE TABLE") || head.startsWith("ALTER TABLE")) {
    return sql.replace(/\bINTEGER\b/gi, "BIGINT");
  }
  return sql;
}

function translateSql(
  sql: string,
  params: DbValue[] = [],
): { sql: string; params: DbValue[] } {
  let next = sql.trim();
  next = translateDdlTypes(next);
  next = pgTypeofExpression(next);
  return translatePlaceholders(next, params);
}

const RESULT_TOO_LARGE_CODE = "POSTGRES_RESULT_TOO_LARGE";

class PostgresResultTooLargeError extends Error {
  readonly code = RESULT_TOO_LARGE_CODE;
}

export function isPostgresResultTooLarge(error: unknown): boolean {
  return error instanceof Error && "code" in error && error.code === RESULT_TOO_LARGE_CODE;
}

function runPg(
  sql: string,
  params: DbValue[] = [],
  transactionId: string | null = null,
): PgQueryResult {
  // One buffer for the whole process: every call blocks until the worker has
  // answered (Atomics.wait without a timeout), so only one query is ever in
  // flight. Adding a timeout here would need a fresh buffer per call again, or
  // a late answer could land in the next query's result. A fresh 64 MiB buffer per
  // query left gigabytes of shared memory waiting for GC, until fork() for a
  // child process failed with ENOMEM.
  const shared = (resultBuffer ??= new SharedArrayBuffer(8 + RESULT_BUFFER_BYTES));
  const state = new Int32Array(shared, 0, 2);
  const bytes = new Uint8Array(shared, 8);
  Atomics.store(state, 0, 0);
  Atomics.store(state, 1, 0);
  getWorker().postMessage({ sql, params, transactionId, shared });
  // The worker stores its answer before it notifies. If the previous call saw
  // that answer without sleeping, the notification can still arrive now, so
  // waking up does not mean this query has been answered.
  while (Atomics.load(state, 0) === 0) Atomics.wait(state, 0, 0);
  const length = Atomics.load(state, 1);
  const json = Buffer.from(bytes.subarray(0, length)).toString("utf8");
  let decoded: unknown;
  try {
    decoded = JSON.parse(json);
  } catch {
    throw new Error("PostgreSQL worker returned malformed JSON");
  }
  if (
    !decoded ||
    typeof decoded !== "object" ||
    typeof (decoded as { ok?: unknown }).ok !== "boolean"
  ) {
    throw new Error("PostgreSQL worker returned an invalid payload");
  }
  // SAFETY: the shape guard above verifies the discriminant; result/error are
  // optional fields represented by the PgWorkerPayload interface.
  const payload = decoded as PgWorkerPayload;
  if (!payload.ok) {
    const message = payload.error || "PostgreSQL query failed";
    if (payload.code === RESULT_TOO_LARGE_CODE) {
      throw new PostgresResultTooLargeError(message);
    }
    throw new Error(message);
  }
  return payload.result || { rows: [], fields: [], rowCount: 0 };
}

class PostgresStatement implements StatementLike {
  private rows: DbRow[] = [];
  private index = -1;
  private current: DbRow | null = null;

  constructor(
    private readonly sql: string,
    private readonly getTransactionId: () => string | null,
  ) {}

  bind(params: DbValue[] = []): void {
    const query = translateSql(this.sql, params);
    const result = runPg(query.sql, query.params, this.getTransactionId());
    this.rows = result.rows;
    this.index = -1;
    this.current = null;
  }

  step(): boolean {
    this.index += 1;
    this.current = this.rows[this.index] || null;
    return !!this.current;
  }

  getAsObject(): DbRow {
    return this.current || {};
  }

  free(): void {
    this.rows = [];
    this.current = null;
  }
}

function transactionCommand(
  sql: string,
): "BEGIN" | "COMMIT" | "ROLLBACK" | null {
  const upper = sql
    .trim()
    .replace(/;+\s*$/u, "")
    .toUpperCase();
  return upper === "BEGIN" || upper === "COMMIT" || upper === "ROLLBACK"
    ? upper
    : null;
}

export class PostgresCompatDatabase {
  private transactionId: string | null = null;
  private transactionOwnerAsyncId: number | null = null;

  private transactionIdForQuery(sql: string): string | null {
    const command = transactionCommand(sql);
    const currentAsyncId = executionAsyncId();

    if (command === "BEGIN") {
      if (this.transactionId) {
        throw new Error("Nested PostgreSQL transactions are not supported");
      }
      this.transactionId = randomUUID();
      this.transactionOwnerAsyncId = currentAsyncId;
      return this.transactionId;
    }

    if (!this.transactionId) return null;
    if (this.transactionOwnerAsyncId !== currentAsyncId) {
      throw new Error(
        "PostgreSQL transaction cannot cross an async boundary; complete it before awaiting",
      );
    }
    return this.transactionId;
  }

  prepare(sql: string): StatementLike {
    return new PostgresStatement(sql, () => this.transactionIdForQuery(sql));
  }

  /** Run native PostgreSQL statements without changing literals in a backup. */
  runPostgresSql(sql: string): void {
    const result = runPg(sql, [], this.transactionIdForQuery(sql));
    lastRowsModified = result.rowCount;
  }

  run(sql: string, params: DbValue[] = []): void {
    const command = transactionCommand(sql);
    const transactionId = this.transactionIdForQuery(sql);
    try {
      const query = translateSql(sql, params);
      const result = runPg(query.sql, query.params, transactionId);
      lastRowsModified = result.rowCount;
    } catch (error) {
      if (command === "BEGIN") {
        this.transactionId = null;
        this.transactionOwnerAsyncId = null;
      }
      throw error;
    } finally {
      if (command === "COMMIT" || command === "ROLLBACK") {
        this.transactionId = null;
        this.transactionOwnerAsyncId = null;
      }
    }
  }

  exec(
    sql: string,
  ): Array<{
    columns: string[];
    values: Array<Array<string | number | null>>;
  }> {
    const query = translateSql(sql, []);
    const result = runPg(
      query.sql,
      query.params,
      this.transactionIdForQuery(sql),
    );
    lastRowsModified = result.rowCount;
    if (result.fields.length === 0) return [];
    return [
      {
        columns: result.fields,
        values: result.rows.map((row) =>
          result.fields.map((field) => row[field] ?? null),
        ),
      },
    ];
  }

  getRowsModified(): number {
    return lastRowsModified;
  }

  async close(): Promise<void> {
    if (this.transactionId) {
      try {
        runPg("ROLLBACK", [], this.transactionId);
      } catch (error) {
        console.error("[postgres] rollback during close failed", error);
      }
      this.transactionId = null;
      this.transactionOwnerAsyncId = null;
    }
    const currentWorker = worker;
    worker = null;
    await currentWorker?.terminate();
  }
}
