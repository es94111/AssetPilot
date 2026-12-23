import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { Client } from 'pg';
import { assertRestorableBackupSql } from '../../lib/postgresBackup';

const backup = (...statements: string[]) => `-- AssetPilot PostgreSQL backup\nBEGIN;\n${statements.join('\n')}\nCOMMIT;\n`;
const carrier = 'CREATE TABLE "carrier" ("note" text);';
const value = (text: string) => `${carrier}\nINSERT INTO "carrier" ("note") VALUES (${text});`;
const add = (definition: string) => `${carrier}\nALTER TABLE "carrier" ADD CONSTRAINT "c" ${definition};`;

test('statements written by the exporter are accepted', () => {
  const table = `CREATE TABLE "a""b" (
  "id" text NOT NULL,
  "備註" character varying(20) DEFAULT 'x;y'::character varying,
  "n" numeric(10,2) DEFAULT 0.5,
  "at" timestamp with time zone DEFAULT now(),
  "tags" text[] DEFAULT '{}'::text[],
  PRIMARY KEY ("id")
);`;
  assert.doesNotThrow(() => assertRestorableBackupSql(backup(
    'DROP TABLE IF EXISTS "a""b" CASCADE;',
    table,
    `INSERT INTO "a""b" ("id", "備註", "n", "at", "tags") VALUES ('分號 ; 引號 '' $1 -- /* \\', NULL, -1.5e-7, TRUE, 1e+21);`,
    `ALTER TABLE "a""b" ADD CONSTRAINT "c1" CHECK (((id <> ''::text) AND ((n)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text])))) NOT VALID;`,
    'ALTER TABLE "a""b" ADD CONSTRAINT "c2" UNIQUE (id, "備註");',
    'ALTER TABLE "a""b" ADD CONSTRAINT "c3" FOREIGN KEY (id) REFERENCES users(id) ON DELETE SET NULL DEFERRABLE INITIALLY DEFERRED;',
    `CREATE UNIQUE INDEX i ON public."a""b" USING btree (id, lower(id) DESC) WHERE ((n IS NOT NULL) AND (id = ANY (ARRAY['('::text])));`,
    'CREATE INDEX j ON public."a""b" USING btree ((1));',
  )));
});

test('a backup cannot carry other commands', () => {
  const rejected: Record<string, string> = {
    'escape string hiding statements': value(`E'\\'');CREATE FUNCTION x() RETURNS int LANGUAGE sql AS 'SELECT 48';--'`),
    'escape string hiding a commit': value(`E'\\'');DROP TABLE users;COMMIT;SELECT 1/0;--'`),
    'detached escape prefix': value(`E '\\'');SELECT 1;--'`),
    'bit string': value(`B'1'`),
    'unicode string': value(`U&'\\0061'`),
    'dollar quoting': value('$$a$$'),
    'adjacent strings': value("'a'\n'b'"),
    cast: value("'a'::text"),
    'function in a row': value("pg_read_file('PG_VERSION')"),
    'subquery in a row': value("(SELECT string_agg(usename, ',') FROM pg_user)"),
    'two rows': value('1), (2'),
    'create table as': 'CREATE TABLE "carrier" ("note") AS (SELECT version());',
    inherits: 'CREATE TABLE "carrier" ("note" text) INHERITS (users);',
    'default calling a function': `CREATE TABLE "carrier" ("note" text DEFAULT pg_read_file('PG_VERSION'));`,
    'qualified function': 'CREATE TABLE "carrier" ("note" text DEFAULT evil.now());',
    'escaped function name': add('CHECK (U&"pg\\005fread\\005ffile"("note") IS NOT NULL)'),
    'check calling a function': add(`CHECK (query_to_xml('select 1', true, false, '') IS NOT NULL)`),
    'second alter action': add('CHECK (true), ALTER COLUMN "note" TYPE text USING version()'),
    'check with a query': add('CHECK ((SELECT true))'),
    'index calling a function': `${carrier}\nCREATE INDEX i ON public.carrier USING btree ((pg_read_file(note)));`,
    'comment ended by a carriage return': `${carrier}\n-- note\rDROP TABLE users;`,
    copy: `COPY "users" FROM PROGRAM 'id';`,
    setting: 'SET standard_conforming_strings = off;',
  };
  for (const [name, statement] of Object.entries(rejected)) {
    assert.throws(() => assertRestorableBackupSql(backup(statement)), /已拒絕還原|不支援的/, name);
  }
});

const serverUrl = process.env.TEST_DATABASE_URL;
test('restores in PostgreSQL keep access rules and fix the string setting', {
  skip: !serverUrl && 'Requires TEST_DATABASE_URL for a disposable PostgreSQL server',
}, async (t) => {
  const suffix = randomBytes(6).toString('hex');
  const [database, anon, reader] = [`ap_node_${suffix}_test`, `ap_anon_${suffix}`, `ap_reader_${suffix}`];
  const server = new Client({ connectionString: serverUrl });
  await server.connect();
  await server.query(`CREATE DATABASE ${database}`);
  const url = new URL(serverUrl!);
  url.pathname = `/${database}`;
  process.env.DATABASE_URL = url.href;
  // Generated secrets must not land in the checkout.
  process.env.ENV_PATH = path.join(mkdtempSync(path.join(tmpdir(), 'assetpilot-postgres-backup-')), '.env');
  process.env.JWT_SECRET = 'fixture-only-postgres-backup-secret';
  process.env.API_TOKEN_ENCRYPTION_KEY = '0'.repeat(64);
  const { initDB, getDB, queryAll, queryOne } = await import('../../lib/db');
  const { createPostgresBackupSql, restorePostgresBackupSql } = await import('../../lib/postgresBackup');
  await initDB();
  const db = getDB();
  t.after(async () => {
    await db.close();
    await server.query(`DROP DATABASE ${database} WITH (FORCE)`);
    await server.query(`DROP ROLE ${anon}, ${reader}`);
    await server.end();
  });

  for (const statement of [
    `CREATE ROLE ${anon}`, `CREATE ROLE ${reader}`,
    `GRANT SELECT ON categories TO ${anon}`,
    'ALTER TABLE users ENABLE ROW LEVEL SECURITY',
    'ALTER TABLE accounts ENABLE ROW LEVEL SECURITY', 'ALTER TABLE accounts FORCE ROW LEVEL SECURITY',
    `CREATE POLICY "own accounts" ON accounts AS RESTRICTIVE FOR UPDATE TO ${reader}, ${anon} USING (user_id = current_user) WITH CHECK (EXISTS (SELECT 1 FROM users u WHERE u.id = accounts.user_id))`,
    'CREATE POLICY everyone ON users FOR SELECT USING (is_active = 1)',
    `GRANT SELECT (id, name) ON accounts TO ${reader}`, `GRANT UPDATE ON transactions TO ${reader} WITH GRANT OPTION`,
    // New tables are public by default, like Supabase's anon role.
    `ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO PUBLIC, ${anon}`,
  ]) db.runPostgresSql(statement);
  const rules = () => queryAll(`
    SELECT c.relname::text AS name, c.relrowsecurity::int AS rls, c.relforcerowsecurity::int AS force,
      (SELECT string_agg(concat_ws(':', a.grantee, a.privilege_type, a.is_grantable), ',' ORDER BY a.grantee, a.privilege_type)
       FROM aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) a) AS grants,
      (SELECT string_agg(t.attname || t.attacl::text, ',' ORDER BY t.attnum) FROM pg_attribute t WHERE t.attrelid = c.oid) AS columns,
      (SELECT string_agg(concat_ws(':', p.polname, p.polcmd, p.polpermissive, p.polroles::text, pg_get_expr(p.polqual, p.polrelid), pg_get_expr(p.polwithcheck, p.polrelid)), ',' ORDER BY p.polname)
       FROM pg_policy p WHERE p.polrelid = c.oid) AS policies
    FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' ORDER BY 1`);

  await t.test('grants, row level security and policies survive a full restore', () => {
    const before = rules();
    restorePostgresBackupSql(createPostgresBackupSql());
    assert.deepEqual(rules(), before);
    const readable = (table: string) => queryOne('SELECT has_table_privilege(?, ?, \'SELECT\')::int AS yes', [anon, `public.${table}`])?.yes;
    assert.deepEqual([readable('users'), readable('transactions'), readable('categories')], [0, 0, 1]);
  });

  await t.test('backslashes mean the same in the check and in PostgreSQL', async () => {
    await server.query(`ALTER DATABASE ${database} SET standard_conforming_strings = off`);
    await db.close();
    db.runPostgresSql('CREATE TABLE untouched (id text)');
    assert.equal(queryOne('SHOW standard_conforming_strings')?.standard_conforming_strings, 'off');
    restorePostgresBackupSql(backup('CREATE TABLE "carrier" ("a" text, "b" text);',
      String.raw`INSERT INTO "carrier" ("a", "b") VALUES ('\', ');DROP TABLE untouched;--');`));
    assert.deepEqual(queryOne('SELECT a, b FROM carrier'), { a: '\\', b: ');DROP TABLE untouched;--' });
    assert.ok(queryOne("SELECT 1 AS found FROM pg_class WHERE relname = 'untouched'"));
  });
});
