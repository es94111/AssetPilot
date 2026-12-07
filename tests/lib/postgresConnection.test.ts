// tests/lib/postgresConnection.test.ts — 純函式單元測試，不需要真實資料庫。
// 驗證 lib/postgresConnection.ts 對本機 PostgreSQL 與 Supabase 連線字串的
// 解析、TLS 預設、pool 上限與 DIRECT_URL 維護連線解析。
import assert from 'node:assert/strict';
import test from 'node:test';
import { Client } from 'pg';
import {
  buildPgConnectionConfig,
  buildPgDumpEnvironment,
  buildPgMaintenanceConfig,
  parsePostgresUrl,
  resolveMaintenanceConnectionString,
} from '../../lib/postgresConnection.ts';

const LOCAL_URL = 'postgres://assetpilot:assetpilot@localhost:5432/assetpilot';
const TX_POOLER_URL =
  'postgresql://postgres.abcdefghijklmnopqrst:secret@aws-0-ap-northeast-1.pooler.supabase.com:6543/postgres';
const SESSION_POOLER_URL =
  'postgresql://postgres.abcdefghijklmnopqrst:secret@aws-0-ap-northeast-1.pooler.supabase.com:5432/postgres';
const DIRECT_URL =
  'postgresql://postgres:secret@db.abcdefghijklmnopqrst.supabase.co:5432/postgres';

test('local PostgreSQL URL is untouched and gets no forced TLS or pool cap', () => {
  const parsed = parsePostgresUrl(LOCAL_URL);
  assert.equal(parsed.connectionString, LOCAL_URL);
  assert.equal(parsed.isSupabase, false);
  assert.equal(parsed.isPooler, false);

  const config = buildPgConnectionConfig(LOCAL_URL, {});
  assert.equal(config.connectionString, LOCAL_URL);
  assert.equal(config.max, undefined);
});

test('Supabase transaction pooler is detected, capped and given default TLS', () => {
  const parsed = parsePostgresUrl(TX_POOLER_URL);
  assert.equal(parsed.isSupabase, true);
  assert.equal(parsed.isPooler, true);
  assert.equal(parsed.isTransactionPooler, true);
  assert.equal(parsed.isSessionPooler, false);

  const config = buildPgConnectionConfig(TX_POOLER_URL, {});
  assert.equal(config.connectionString, `${TX_POOLER_URL}?sslmode=require`);
  assert.equal(config.max, 10);
});

test('Supabase session pooler and direct host are detected without a pool cap', () => {
  const session = parsePostgresUrl(SESSION_POOLER_URL);
  assert.equal(session.isSupabase, true);
  assert.equal(session.isSessionPooler, true);
  assert.equal(session.isTransactionPooler, false);
  assert.equal(buildPgConnectionConfig(SESSION_POOLER_URL, {}).max, undefined);
  assert.equal(
    buildPgConnectionConfig(SESSION_POOLER_URL, {}).connectionString,
    `${SESSION_POOLER_URL}?sslmode=require`,
  );
  assert.equal(
    buildPgConnectionConfig(DIRECT_URL, {}).connectionString,
    `${DIRECT_URL}?sslmode=require`,
  );

  const direct = parsePostgresUrl(DIRECT_URL);
  assert.equal(direct.isSupabase, true);
  assert.equal(direct.isPooler, false);

  const overridden = parsePostgresUrl(`${SESSION_POOLER_URL}?port=5432&port=6543`, {});
  assert.equal(overridden.isTransactionPooler, true);
  assert.equal(buildPgConnectionConfig(`${LOCAL_URL}?host=aws.pooler.supabase.com`, {}).connectionString,
    `${LOCAL_URL}?host=aws.pooler.supabase.com&sslmode=require`);
});

test('pgbouncer parameter is stripped and an explicit sslmode is respected', () => {
  const withHints = `${TX_POOLER_URL}?pgbouncer=true&sslmode=require`;
  const parsed = parsePostgresUrl(withHints);
  assert.equal(parsed.connectionString, `${TX_POOLER_URL}?sslmode=require`);

  // sslmode is already in the string, so the helper must not append a
  // second one; node-postgres applies the explicit mode as-is.
  const config = buildPgConnectionConfig(withHints, {});
  assert.equal(config.connectionString, `${TX_POOLER_URL}?sslmode=require`);
  assert.equal(config.max, 10);

  const onlyHint = parsePostgresUrl(`${TX_POOLER_URL}?pgbouncer=true`);
  assert.equal(onlyHint.connectionString, TX_POOLER_URL);
});

test('DATABASE_POOL_MAX overrides the transaction pooler default', () => {
  assert.equal(
    buildPgConnectionConfig(TX_POOLER_URL, { DATABASE_POOL_MAX: '25' }).max,
    25,
  );
  assert.equal(
    buildPgConnectionConfig(LOCAL_URL, { DATABASE_POOL_MAX: '3' }).max,
    3,
  );
  // Invalid values are ignored instead of breaking startup.
  assert.equal(
    buildPgConnectionConfig(TX_POOLER_URL, { DATABASE_POOL_MAX: 'abc' }).max,
    10,
  );
  assert.equal(
    buildPgConnectionConfig(LOCAL_URL, { DATABASE_POOL_MAX: '0' }).max,
    undefined,
  );
});

test('maintenance connections prefer DIRECT_URL and fall back to DATABASE_URL', () => {
  const env = { DATABASE_URL: TX_POOLER_URL, DIRECT_URL: SESSION_POOLER_URL };
  assert.equal(resolveMaintenanceConnectionString(env), SESSION_POOLER_URL);
  assert.equal(buildPgMaintenanceConfig(env).connectionString, `${SESSION_POOLER_URL}?sslmode=require`);
  // A session connection must not inherit the transaction pooler cap logic
  // tied to port 6543; it keeps node-postgres defaults.
  assert.equal(buildPgMaintenanceConfig(env).max, undefined);
  assert.equal(
    buildPgMaintenanceConfig(env).connectionString,
    `${SESSION_POOLER_URL}?sslmode=require`,
  );

  assert.equal(
    resolveMaintenanceConnectionString({ DATABASE_URL: LOCAL_URL, DIRECT_URL: '' }),
    LOCAL_URL,
  );
  assert.equal(
    resolveMaintenanceConnectionString({ DATABASE_URL: LOCAL_URL }),
    LOCAL_URL,
  );
  assert.equal(resolveMaintenanceConnectionString({}), undefined);
});

test('empty and unparseable inputs pass through without throwing', () => {
  assert.equal(parsePostgresUrl(undefined).connectionString, undefined);
  assert.equal(parsePostgresUrl('').connectionString, undefined);
  assert.equal(parsePostgresUrl('   ').connectionString, undefined);

  const weird = parsePostgresUrl('not a url at all');
  assert.equal(weird.connectionString, 'not a url at all');
  assert.equal(weird.isSupabase, false);
  assert.equal(buildPgConnectionConfig(undefined, {}).connectionString, undefined);
});

test('pg_dump uses the same destination and TLS checks as its maintenance client', () => {
  const config = buildPgMaintenanceConfig({ DIRECT_URL: SESSION_POOLER_URL });
  assert.ok(config.connectionString);
  const client = new Client(config);
  const snapshot = buildPgDumpEnvironment(client, config.connectionString, {
    PGSSLROOTCERT: '/unused-libpq-ca.pem', NODE_EXTRA_CA_CERTS: '/extra-node-ca.pem',
  });
  assert.equal(snapshot.PGHOST, client.host);
  assert.equal(snapshot.PGUSER, client.user);
  assert.equal(snapshot.PGDATABASE, client.database);
  assert.equal(snapshot.PGSSLMODE, 'verify-full');
  assert.equal(snapshot.PGSSLROOTCERT, undefined);
  assert.equal(snapshot.SSL_CERT_FILE, undefined);

  const libpqUrl = `${SESSION_POOLER_URL}?sslmode=require&uselibpqcompat=true`;
  const libpq = new Client({ connectionString: libpqUrl });
  assert.equal(buildPgDumpEnvironment(libpq, libpqUrl, {}).PGSSLMODE, 'require');
  const plain = `${LOCAL_URL}?sslmode=disable`;
  assert.equal(buildPgDumpEnvironment(new Client({ connectionString: plain }), plain, {}).PGSSLMODE, 'disable');

  const negotiation = `${SESSION_POOLER_URL}?sslmode=require&sslnegotiation=direct&sslnegotiation=postgres`;
  assert.equal(buildPgDumpEnvironment(new Client({ connectionString: negotiation }), negotiation, {}).PGSSLNEGOTIATION, 'postgres');

  const socket = '/var/run/postgresql assetpilot';
  const socketDump = buildPgDumpEnvironment(new Client(socket), socket, {});
  assert.equal(socketDump.PGHOST, '/var/run/postgresql');
  assert.equal(socketDump.PGDATABASE, 'assetpilot');
});
