import { disableReportsWithoutEmail, ensureSharedLedgerOwnerProtection, getDB, queryOne, queryAll, readPostgresSnapshot } from "./db";
import { clearKeyringCache } from "./keyring";
import { ensureInvoiceSchema, INVOICE_TABLES } from "./invoiceSchema";
import { BackupStatementChecker } from "./postgresBackupSql";
import { isPostgresResultTooLarge } from "./postgresRuntime";
import { applyTableAccess, readTableAccess } from "./postgresTableAccess";

export type AnyRow = Record<string, unknown>;

const BACKUP_HEADER = "-- AssetPilot PostgreSQL backup";

function quoteIdent(identifier: string): string {
  return `"${identifier.replace(/"/g, '""')}"`;
}

function sqlLiteral(value: unknown): string {
  if (value === null || value === undefined) return "NULL";
  if (Buffer.isBuffer(value)) return `'\\x${value.toString("hex")}'`;
  if (value instanceof Uint8Array)
    return `'\\x${Buffer.from(value).toString("hex")}'`;
  if (typeof value === "number")
    return Number.isFinite(value) ? String(value) : "NULL";
  if (typeof value === "boolean") return value ? "TRUE" : "FALSE";
  if (typeof value === "object")
    return `'${JSON.stringify(value).replace(/'/g, "''")}'`;
  return `'${String(value).replace(/'/g, "''")}'`;
}

function pgColumnType(row: AnyRow): string {
  const dataType = String(row.data_type || "");
  const udtName = String(row.udt_name || "");
  const maxLength = row.character_maximum_length;
  const precision = row.numeric_precision;
  const scale = row.numeric_scale;

  if (dataType === "character varying" && maxLength)
    return `varchar(${maxLength})`;
  if (dataType === "character" && maxLength) return `char(${maxLength})`;
  if (
    dataType === "numeric" &&
    precision &&
    scale !== null &&
    scale !== undefined
  )
    return `numeric(${precision},${scale})`;
  if (dataType === "ARRAY") return `${udtName.replace(/^_/u, "")}[]`;
  return dataType || udtName || "text";
}

function createTableSql(
  table: string,
  columns: AnyRow[],
  primaryKeys: string[],
): string {
  const defs = columns.map((column) => {
    const parts = [
      quoteIdent(String(column.column_name)),
      pgColumnType(column),
      column.is_nullable === "NO" ? "NOT NULL" : "",
      column.column_default ? `DEFAULT ${column.column_default}` : "",
    ];
    return `  ${parts.filter(Boolean).join(" ")}`;
  });
  if (primaryKeys.length > 0) {
    defs.push(`  PRIMARY KEY (${primaryKeys.map(quoteIdent).join(", ")})`);
  }
  // SAFETY: table/column names come from information_schema and are quoted by
  // quoteIdent; constraint definitions come directly from PostgreSQL metadata.
  return `CREATE TABLE ${quoteIdent(table)} (\n${defs.join(",\n")}\n);`;
}

function createConstraintSql(
  table: string,
  name: string,
  definition: string,
): string {
  // SAFETY: table and constraint names are metadata identifiers and are quoted;
  // definition is returned by pg_get_constraintdef(), not user input.
  return `ALTER TABLE ${quoteIdent(table)} ADD CONSTRAINT ${quoteIdent(name)} ${definition};`;
}

export function isAssetPilotPostgresBackup(sql: string): boolean {
  return sql.trimStart().startsWith(BACKUP_HEADER);
}

// ── Restore-time SQL grammar allowlist ──────────────────────────────────────
// A predictable header comment alone does not stop an attacker from appending
// arbitrary SQL after it. Before executing an uploaded "backup", the file is
// split into statements and each one is parsed by lib/postgresBackupSql.ts,
// which accepts only the shapes createPostgresBackupSql() generates: literal
// row data, and definitions limited to built-in types and functions.
export const MAX_RESTORE_SQL_BYTES = 200 * 1024 * 1024;
const MAX_RESTORE_STATEMENTS = 500_000;

export class RestoreValidationError extends Error {}

export class RestoreLimitError extends RestoreValidationError {
  constructor(readonly limit: "bytes" | "statements") {
    super(limit === "bytes"
      ? `備份檔過大（上限 ${Math.round(MAX_RESTORE_SQL_BYTES / 1024 / 1024)}MB）`
      : `備份檔陳述式數量過多（上限 ${MAX_RESTORE_STATEMENTS}）`);
  }
}

export class RestoreTransactionError extends Error {
  constructor(readonly rolledBack: boolean, cause: unknown) {
    super("PostgreSQL restore transaction failed", { cause });
  }
}

// Reads top-level (`;`-terminated) statements while respecting
// single-quoted string literals and double-quoted identifiers, and dropping
// line comments. Dollar-quoting and block comments are not part of the
// generated grammar, so encountering either is treated as invalid input.
function* readTopLevelStatements(sql: string) {
  let start = 0;
  let current = "";
  let i = 0;
  const n = sql.length;
  while (i < n) {
    const ch = sql[i];
    if (ch === "'" || ch === '"') {
      const quote = ch;
      let j = i + 1;
      while (j < n) {
        if (sql[j] === quote) {
          if (sql[j + 1] === quote) {
            j += 2;
            continue;
          }
          j += 1;
          break;
        }
        j += 1;
      }
      current += sql.slice(i, j);
      i = j;
      continue;
    }
    if (ch === "-" && sql[i + 1] === "-") {
      let j = i;
      // PostgreSQL also ends a comment at a carriage return.
      while (j < n && sql[j] !== "\n" && sql[j] !== "\r") j += 1;
      i = j;
      continue;
    }
    if (ch === "/" && sql[i + 1] === "*") {
      throw new RestoreValidationError("備份檔包含不支援的區塊註解");
    }
    if (ch === "$") {
      throw new RestoreValidationError("備份檔包含不支援的字元序列（$）");
    }
    if (ch === ";") {
      yield { text: current, start, end: i + 1 };
      current = "";
      start = i + 1;
      i += 1;
      continue;
    }
    current += ch;
    i += 1;
  }
  if (current.trim()) throw new RestoreValidationError("備份檔包含未結束的 SQL 陳述式");
}

function readRestorableTransaction(sql: string) {
  if (Buffer.byteLength(sql, "utf8") > MAX_RESTORE_SQL_BYTES) {
    throw new RestoreLimitError("bytes");
  }

  let bodyStart: number | undefined;
  let bodyEnd: number | undefined;
  let count = 0;
  const checker = new BackupStatementChecker();
  for (const statement of readTopLevelStatements(sql)) {
    count += 1;
    if (count > MAX_RESTORE_STATEMENTS) {
      throw new RestoreLimitError("statements");
    }
    const stmt = statement.text.trim();
    if (!stmt) continue;

    if (bodyEnd !== undefined) {
      throw new RestoreValidationError("備份檔必須使用單一 SQL 交易");
    }
    if (bodyStart === undefined) {
      if (!/^BEGIN$/i.test(stmt)) {
        throw new RestoreValidationError("備份檔缺少完整的 SQL 交易");
      }
      bodyStart = statement.end;
      continue;
    }
    if (/^COMMIT$/i.test(stmt)) {
      bodyEnd = statement.start;
      continue;
    }

    if (!checker.accepts(stmt)) {
      throw new RestoreValidationError("備份檔包含不符合預期格式的 SQL 陳述式，已拒絕還原");
    }
  }
  if (bodyStart === undefined || bodyEnd === undefined) {
    throw new RestoreValidationError("備份檔缺少完整的 SQL 交易");
  }
  return { body: sql.slice(bodyStart, bodyEnd), createdTables: checker.createdTables };
}

export function assertRestorableBackupSql(sql: string): void {
  readRestorableTransaction(sql);
}

export interface PostgresBackupOptions {
  // Return null to omit the row from the dump.
  transformRow?: (table: string, row: AnyRow) => AnyRow | null;
  limitToRestorableSize?: boolean;
}

function listPostgresBackupTables(): string[] {
  return queryAll(`
    SELECT table_name
    FROM information_schema.tables
    WHERE table_schema = 'public'
      AND table_type = 'BASE TABLE'
      AND table_name NOT LIKE 'pg_%'
      AND table_name NOT LIKE 'assetpilot_migration_%'
    ORDER BY table_name
  `).map((row) => String(row.table_name));
}

function* readBackupRows(selectSql: string) {
  const db = getDB();
  const cursor = "assetpilot_backup_rows";
  db.runPostgresSql(`DECLARE "${cursor}" SCROLL CURSOR FOR ${selectSql}`);
  let batchSize = 128;
  let position = 0;
  for (;;) {
    let rows: AnyRow[];
    try {
      rows = queryAll(`FETCH FORWARD ${batchSize} FROM "${cursor}"`);
    } catch (error) {
      if (!isPostgresResultTooLarge(error) || batchSize === 1) throw error;
      // PostgreSQL fetched the oversized batch successfully, so rewind to the last emitted row.
      db.runPostgresSql(`MOVE ABSOLUTE ${position} FROM "${cursor}"`);
      batchSize = Math.floor(batchSize / 2);
      continue;
    }
    yield* rows;
    position += rows.length;
    if (rows.length < batchSize) break;
  }
  db.runPostgresSql(`CLOSE "${cursor}"`);
}

export function createPostgresBackupSnapshot(options: PostgresBackupOptions = {}) {
  return readPostgresSnapshot(() => {
    const tables = listPostgresBackupTables();
    return { sql: buildPostgresBackupSql(tables, options), tables };
  });
}

export function createPostgresBackupSql(options: PostgresBackupOptions = {}): string {
  return createPostgresBackupSnapshot(options).sql;
}

function buildPostgresBackupSql(tables: string[], options: PostgresBackupOptions): string {
  const lines: string[] = [];
  let bytes = 0;
  let lineCount = 0;
  let statements = 0;
  function append(line: string, isStatement = false, target = lines) {
    if (options.limitToRestorableSize) {
      bytes += Buffer.byteLength(line, "utf8") + (lineCount > 0 ? 1 : 0);
      if (bytes > MAX_RESTORE_SQL_BYTES) throw new RestoreLimitError("bytes");
      lineCount += 1;
      if (isStatement) {
        statements += 1;
        if (statements > MAX_RESTORE_STATEMENTS) throw new RestoreLimitError("statements");
      }
    }
    target.push(line);
  }

  append(BACKUP_HEADER);
  append(`-- created_at: ${new Date().toISOString()}`);
  append("BEGIN;", true);
  append("");

  for (const table of [...tables].reverse()) {
    append(`DROP TABLE IF EXISTS ${quoteIdent(table)} CASCADE;`, true);
  }
  append("");

  const deferredConstraints: string[] = [];
  const deferredIndexes: string[] = [];

  for (const table of tables) {
    const columns = queryAll(
      `
      SELECT column_name, data_type, udt_name, character_maximum_length, numeric_precision, numeric_scale,
             is_nullable, column_default, ordinal_position
      FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = ?
      ORDER BY ordinal_position
    `,
      [table],
    ) as AnyRow[];

    const primaryKeys = queryAll(
      `
      SELECT kcu.column_name
      FROM information_schema.table_constraints tc
      JOIN information_schema.key_column_usage kcu
        ON tc.constraint_name = kcu.constraint_name
       AND tc.table_schema = kcu.table_schema
       AND tc.table_name = kcu.table_name
      WHERE tc.table_schema = 'public'
        AND tc.table_name = ?
        AND tc.constraint_type = 'PRIMARY KEY'
      ORDER BY kcu.ordinal_position
    `,
      [table],
    ).map((row) => String(row.column_name));

    const constraints = queryAll(
      `
      SELECT conname, pg_get_constraintdef(c.oid) AS definition
      FROM pg_constraint c
      WHERE c.conrelid = to_regclass(?)
        AND c.contype NOT IN ('p', 't')
      ORDER BY conname
    `,
      [`public.${table}`],
    ) as AnyRow[];
    constraints.forEach((constraint) => {
      append(createConstraintSql(
        table,
        String(constraint.conname),
        String(constraint.definition),
      ), true, deferredConstraints);
    });

    const indexes = queryAll(
      `
      SELECT indexrelid::regclass::text AS index_name, pg_get_indexdef(indexrelid) AS index_definition
      FROM pg_index
      WHERE indrelid = to_regclass(?)
        AND NOT indisprimary
        AND NOT EXISTS (
          SELECT 1 FROM pg_constraint c WHERE c.conindid = pg_index.indexrelid
        )
      ORDER BY indexrelid::regclass::text
    `,
      [`public.${table}`],
    ) as AnyRow[];
    indexes.forEach((index) => {
      const definition = String(index.index_definition).replace(/;\s*$/u, "");
      append(`${definition};`, true, deferredIndexes);
    });

    append(createTableSql(table, columns, primaryKeys), true);

    const columnNames = columns.map((column) => String(column.column_name));
    // Keep NUMERIC values as decimal text while exporting; the worker's API
    // compatibility parser converts ordinary NUMERIC reads to Number, which
    // would otherwise round values larger than JavaScript's safe integer range.
    const selectColumns = columns.map((column) => {
      const name = quoteIdent(String(column.column_name));
      return String(column.data_type) === "numeric"
        ? `${name}::text AS ${name}`
        : name;
    });
    // SAFETY: every projection/table identifier is read from information_schema
    // and quoted; no user-provided SQL reaches this statement.
    const rows = readBackupRows(
      `SELECT ${selectColumns.join(", ")} FROM ${quoteIdent(table)}`,
    );
    for (const original of rows) {
      const row = options.transformRow ? options.transformRow(table, original) : original;
      if (!row) continue;
      const values = columnNames.map((column) => sqlLiteral(row[column]));
      append(
        `INSERT INTO ${quoteIdent(table)} (${columnNames.map(quoteIdent).join(", ")}) VALUES (${values.join(", ")});`,
        true,
      );
    }
    append("");
  }

  // Add UNIQUE/CHECK/FOREIGN KEY constraints only after every table and row
  // exists; this keeps arbitrary table ordering valid during restore.
  append("-- constraints");
  for (const constraint of deferredConstraints) lines.push(constraint);
  append("-- indexes");
  for (const index of deferredIndexes) lines.push(index);
  append("");
  append("COMMIT;", true);
  append("");
  return lines.join("\n");
}

export function restorePostgresBackupSql(sql: string, options: {
  beforeApply?: (createdTables: string[]) => void;
  dropIntroducedTables?: string[];
} = {}): void {
  if (!isAssetPilotPostgresBackup(sql)) {
    throw new RestoreValidationError("檔案不是 AssetPilot PostgreSQL SQL 備份");
  }
  const { body, createdTables } = readRestorableTransaction(sql);
  options.beforeApply?.(createdTables);
  const recreated = new Set(createdTables);
  const restoresBookkeeping = ['users', 'transactions', 'categories', 'user_settings']
    .every((table) => recreated.has(table));
  // An older full backup must not retain newer invoice rows from the database being replaced.
  const introducedTables = new Set(options.dropIntroducedTables);
  if (restoresBookkeeping) {
    for (const table of INVOICE_TABLES) {
      if (!recreated.has(table)) introducedTables.add(table);
    }
  }
  const db = getDB();
  let started = false;
  let committing = false;
  try {
    db.run("BEGIN");
    started = true;
    // With this off, a backslash escapes a quote and the text that was checked
    // is not the text PostgreSQL would run.
    db.run("SET LOCAL standard_conforming_strings = on");
    const access = readTableAccess();
    for (const table of introducedTables) {
      db.runPostgresSql(`DROP TABLE IF EXISTS "public".${quoteIdent(table)} CASCADE`);
    }
    if (body.trim()) db.runPostgresSql(body);
    const emailColumn = queryOne(
      "SELECT 1 FROM information_schema.columns WHERE table_schema = current_schema() AND table_name = 'report_schedules' AND column_name = 'notify_email'",
    );
    if (emailColumn) disableReportsWithoutEmail(db);
    const ledgerProtectionMissing = queryOne(`
      SELECT 1
      WHERE to_regclass('users') IS NOT NULL AND to_regclass('financial_ledgers') IS NOT NULL
        AND NOT EXISTS (
          SELECT 1 FROM pg_trigger WHERE tgrelid = to_regclass('users') AND tgname = 'protect_shared_ledger_owner'
        )
    `);
    if (ledgerProtectionMissing) ensureSharedLedgerOwnerProtection(db);
    if (restoresBookkeeping) ensureInvoiceSchema(db);
    applyTableAccess(access);
    committing = true;
    db.run("COMMIT");
  } catch (error) {
    let rolledBack = !started;
    if (started) {
      try {
        db.run("ROLLBACK");
        rolledBack = !committing;
      } catch { /* the transaction result may be unknown */ }
    }
    throw new RestoreTransactionError(rolledBack, error);
  }
  clearKeyringCache();
}
