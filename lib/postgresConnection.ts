// lib/postgresConnection.ts — PostgreSQL connection-string handling shared by
// the runtime worker, the restore lock and maintenance tools.
//
// AssetPilot only requires a PostgreSQL database, so Supabase works as an
// optional backend without any data-layer changes: it is simply a hosted
// Postgres. Two connection strings are involved when Supabase is used:
//
//   DATABASE_URL  runtime queries. Prefer the Supabase transaction pooler
//                 (port 6543): short, stateless queries scale well there.
//   DIRECT_URL    optional. Session/direct connection (port 5432) used by
//                 session-sensitive work — the database restore lock, the
//                 SQLite-to-Postgres import and key-rotation tools — which
//                 hold one connection across a whole transaction. When it is
//                 empty or unset, every consumer falls back to DATABASE_URL
//                 and behaviour is identical to a plain PostgreSQL setup.
//
// This module is pure (no I/O, no pg import) so it can be unit-tested and
// reused from both the main thread and maintenance tooling. The sync worker
// (lib/pgSyncWorker.cjs) receives the built config via workerData from
// lib/postgresRuntime.ts, so this file stays the single source of truth.

export interface ParsedPostgresUrl {
  /** Connection string with the Prisma-only `pgbouncer` parameter removed. */
  connectionString: string | undefined;
  isSupabase: boolean;
  isPooler: boolean;
  /** Supabase transaction pooler (port 6543 on a pooler host). */
  isTransactionPooler: boolean;
  /** Supabase session pooler (port 5432 on a pooler host). */
  isSessionPooler: boolean;
}

export interface PgConnectionConfig {
  connectionString: string | undefined;
  ssl?: { rejectUnauthorized: boolean };
  max?: number;
}

function stripPgbouncerParam(connectionString: string): string {
  // String surgery (not URL serialization) so every other part of the
  // string — credentials, ordering, encoding — is preserved verbatim.
  // `pgbouncer=true` is a hint for Prisma's driver adapter; node-postgres
  // would forward unknown query parameters to the server as runtime
  // parameters, which PostgreSQL rejects.
  const queryIndex = connectionString.indexOf("?");
  if (queryIndex === -1) return connectionString;
  const hashIndex = connectionString.indexOf("#", queryIndex);
  const query = connectionString.slice(
    queryIndex + 1,
    hashIndex === -1 ? undefined : hashIndex,
  );
  const kept = query
    .split("&")
    .filter((part) => part && !/^pgbouncer(?:=|$)/i.test(part));
  const base = connectionString.slice(0, queryIndex);
  const fragment = hashIndex === -1 ? "" : connectionString.slice(hashIndex);
  return kept.length > 0 ? `${base}?${kept.join("&")}${fragment}` : `${base}${fragment}`;
}

export function parsePostgresUrl(
  raw: string | undefined,
): ParsedPostgresUrl {
  const empty: ParsedPostgresUrl = {
    connectionString: undefined,
    isSupabase: false,
    isPooler: false,
    isTransactionPooler: false,
    isSessionPooler: false,
  };
  if (!raw || !raw.trim()) return empty;

  const connectionString = stripPgbouncerParam(raw);
  let url: URL;
  try {
    url = new URL(raw);
  } catch {
    // Unparseable input is passed through untouched; node-postgres will
    // surface the real connection error, as it did before this helper.
    return { ...empty, connectionString };
  }

  const host = url.hostname.toLowerCase();
  const isPooler = host.endsWith(".pooler.supabase.com");
  const isSupabase = isPooler || host.endsWith(".supabase.co");
  const port = url.port ? Number.parseInt(url.port, 10) : 5432;

  return {
    connectionString,
    isSupabase,
    isPooler,
    isTransactionPooler: isPooler && port === 6543,
    isSessionPooler: isPooler && port === 5432,
  };
}

function hasSslMode(connectionString: string): boolean {
  return /[?&]sslmode=/i.test(connectionString);
}

function parsePoolMax(value: string | undefined): number | undefined {
  if (!value) return undefined;
  const parsed = Number.parseInt(value, 10);
  return Number.isFinite(parsed) && parsed > 0 ? parsed : undefined;
}

/**
 * Build the node-postgres config for a connection string.
 *
 * - Supabase hosts always require TLS. When the string carries no
 *   `sslmode`, default to `ssl: { rejectUnauthorized: false }` (encryption
 *   on; Supabase poolers present a chain node-postgres cannot verify
 *   against the system CA bundle by default). An explicit `sslmode` in
 *   the string is respected and left to node-postgres.
 * - The transaction pooler multiplexes many clients onto few server
 *   connections, so the client pool is capped (default 10) unless
 *   DATABASE_POOL_MAX overrides it. Other connections keep the
 *   node-postgres defaults, matching previous behaviour.
 */
export function buildPgConnectionConfig(
  raw: string | undefined,
  env: Record<string, string | undefined> = process.env,
): PgConnectionConfig {
  const parsed = parsePostgresUrl(raw);
  const config: PgConnectionConfig = {
    connectionString: parsed.connectionString,
  };

  if (
    parsed.isSupabase &&
    parsed.connectionString &&
    !hasSslMode(parsed.connectionString)
  ) {
    config.ssl = { rejectUnauthorized: false };
  }

  const poolMax = parsePoolMax(env.DATABASE_POOL_MAX);
  if (poolMax !== undefined) {
    config.max = poolMax;
  } else if (parsed.isTransactionPooler) {
    config.max = 10;
  }

  return config;
}

/**
 * Connection string for session-sensitive work (restore lock, imports,
 * key rotation): DIRECT_URL when set, otherwise DATABASE_URL.
 */
export function resolveMaintenanceConnectionString(
  env: Record<string, string | undefined> = process.env,
): string | undefined {
  const direct = env.DIRECT_URL?.trim();
  return direct ? direct : env.DATABASE_URL;
}

export function buildPgMaintenanceConfig(
  env: Record<string, string | undefined> = process.env,
): PgConnectionConfig {
  return buildPgConnectionConfig(resolveMaintenanceConnectionString(env), env);
}
