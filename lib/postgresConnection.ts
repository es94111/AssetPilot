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
//                 session-sensitive work such as Restic, database restore,
//                 and key rotation. When it is
//                 empty or unset, every consumer falls back to DATABASE_URL
//                 and behaviour is identical to a plain PostgreSQL setup.
//
// This module is pure (no I/O or pg runtime import) so it can be unit-tested and
// reused from both the main thread and maintenance tooling. The sync worker
// (lib/pgSyncWorker.cjs) receives the built config via workerData from
// lib/postgresRuntime.ts, so this file stays the single source of truth.

import type { ConnectionOptions } from 'node:tls';
import type { Client } from 'pg';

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
  env: Record<string, string | undefined> = process.env,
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

  const options = Object.fromEntries(url.searchParams);
  const host = (options.host || url.hostname || env.PGHOST || '').toLowerCase().replace(/\.$/, '');
  const isPooler = host.endsWith(".pooler.supabase.com");
  const isSupabase = isPooler || host.endsWith(".supabase.co");
  const port = Number.parseInt(options.port || url.port || env.PGPORT || '5432', 10);

  return {
    connectionString,
    isSupabase,
    isPooler,
    isTransactionPooler: isPooler && port === 6543,
    isSessionPooler: isPooler && port === 5432,
  };
}

export function isSupabaseTransactionPooler(host: string, port: number): boolean {
  return port === 6543 && host.toLowerCase().replace(/\.$/, '').endsWith('.pooler.supabase.com');
}

function hasSslMode(connectionString: string): boolean {
  return /[?&]sslmode=/i.test(connectionString);
}

function withDefaultSslMode(connectionString: string): string {
  // Append libpq-style `sslmode=require` instead of disabling TLS
  // verification through a node-postgres ssl option in code: `require`
  // is the TLS mode Supabase documents for its poolers, and it keeps
  // certificate handling inside the driver's connection-string semantics.
  const separator = connectionString.includes("?") ? "&" : "?";
  const hashIndex = connectionString.indexOf("#");
  if (hashIndex === -1) return `${connectionString}${separator}sslmode=require`;
  return `${connectionString.slice(0, hashIndex)}${separator}sslmode=require${connectionString.slice(hashIndex)}`;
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
 *   `sslmode`, `sslmode=require` is appended to the connection string so
 *   node-postgres enables TLS with libpq `require` semantics. An explicit
 *   `sslmode` in the string is respected verbatim.
 * - The transaction pooler multiplexes many clients onto few server
 *   connections, so the client pool is capped (default 10) unless
 *   DATABASE_POOL_MAX overrides it. Other connections keep the
 *   node-postgres defaults, matching previous behaviour.
 */
export function buildPgConnectionConfig(
  raw: string | undefined,
  env: Record<string, string | undefined> = process.env,
): PgConnectionConfig {
  const parsed = parsePostgresUrl(raw, env);
  const config: PgConnectionConfig = {
    connectionString:
      parsed.isSupabase &&
      parsed.connectionString &&
      !hasSslMode(parsed.connectionString)
        ? withDefaultSslMode(parsed.connectionString)
        : parsed.connectionString,
  };

  const poolMax = parsePoolMax(env.DATABASE_POOL_MAX);
  if (poolMax !== undefined) {
    config.max = poolMax;
  } else if (parsed.isTransactionPooler) {
    config.max = 10;
  }

  return config;
}

/**
 * Connection string for session-sensitive work (Restic, database restore,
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

type PgDumpConnection = Pick<Client, 'host' | 'port' | 'user' | 'password' | 'database'> & {
  ssl: boolean | Pick<ConnectionOptions, 'rejectUnauthorized' | 'checkServerIdentity'>;
};

const pgDumpParameters = {
  sslrootcert: 'PGSSLROOTCERT', sslcert: 'PGSSLCERT', sslkey: 'PGSSLKEY',
  sslpassword: 'PGSSLPASSWORD', sslcrl: 'PGSSLCRL',
} as const;

function pgDumpSslMode(ssl: PgDumpConnection['ssl']) {
  if (!ssl) return 'disable';
  if (typeof ssl === 'object' && ssl.rejectUnauthorized === false) return 'require';
  // node-postgres only supplies its own identity check for libpq-compatible verify-ca.
  if (typeof ssl === 'object' && ssl.checkServerIdentity) return 'verify-ca';
  return 'verify-full';
}

function postgresConnectionOptions(connectionString: string) {
  // Unix-socket shorthand has no URL options. For URIs, node-postgres uses the last value.
  const query = connectionString.startsWith('/') ? -1 : connectionString.indexOf('?');
  return Object.fromEntries(new URLSearchParams(query < 0 ? '' : connectionString.slice(query + 1).split('#', 1)[0]));
}

export function postgresTlsFiles(connectionString: string | undefined) {
  if (!connectionString) return [];
  const { sslrootcert, sslcert, sslkey, sslcrl } = postgresConnectionOptions(connectionString);
  return [sslrootcert, sslcert, sslkey, sslcrl].filter(Boolean);
}

/** Run pg_dump with the connected client's database identity and TLS policy. */
export function buildPgDumpEnvironment(
  client: PgDumpConnection,
  connectionString: string,
  sourceEnv: Partial<NodeJS.ProcessEnv> = process.env,
): NodeJS.ProcessEnv {
  const parameters = postgresConnectionOptions(connectionString);
  const env: NodeJS.ProcessEnv = {
    NODE_ENV: sourceEnv.NODE_ENV ?? process.env.NODE_ENV,
    PATH: sourceEnv.PATH,
    HOME: sourceEnv.HOME,
    PGHOST: client.host,
    PGPORT: String(client.port),
    PGUSER: client.user,
    PGPASSWORD: client.password,
    PGDATABASE: client.database,
    PGCONNECT_TIMEOUT: '10',
    PGAPPNAME: 'assetpilot-restic',
    PGSSLMODE: pgDumpSslMode(client.ssl),
    PGSSLNEGOTIATION: parameters.sslnegotiation || sourceEnv.PGSSLNEGOTIATION,
  };
  for (const [parameter, variable] of Object.entries(pgDumpParameters)) {
    // node-postgres uses TLS files from the URL and ignores libpq-only file environment variables.
    env[variable] = parameters[parameter] || undefined;
  }
  return env;
}
