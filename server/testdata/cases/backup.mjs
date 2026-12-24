// 備份還原的 SQL 檢查、Restic 的備份條件與時段，以及部署設定檔的解析。
import { parseEnv } from 'node:util';
import { lib, save, series, int, pick, attempt } from '../cases-kit.mjs';

const { assertRestorableBackupSql, isAssetPilotPostgresBackup } = await lib('postgresBackup');
const header = '-- AssetPilot PostgreSQL backup\n';
const table = 'CREATE TABLE "a""b" (\n  "id" text NOT NULL,\n  "備註" character varying(20) DEFAULT \'x;y\'::character varying,\n  "n" numeric(10,2) DEFAULT 0.5,\n  PRIMARY KEY ("id")\n);\n';
const good = [
  'DROP TABLE IF EXISTS "accounts" CASCADE;', 'drop table if exists "a""b" cascade;', table, 'CREATE TABLE "t" ("v" text[], "at" timestamp with time zone DEFAULT now());',
  table + 'ALTER TABLE "a""b" ADD CONSTRAINT "c""1" CHECK (((id <> \'\'::text) AND (n = ANY (ARRAY[(1)::numeric, 2.5])))) NOT VALID;',
  'ALTER TABLE "a""b" ADD CONSTRAINT "f" FOREIGN KEY (id, "備註") REFERENCES public.t(a, b) ON UPDATE CASCADE ON DELETE SET NULL DEFERRABLE INITIALLY DEFERRED;',
  'ALTER TABLE "t" ADD CONSTRAINT "u" UNIQUE (id, "position");', table + 'CREATE UNIQUE INDEX i ON public."a""b" USING btree (id, lower(id) DESC) WHERE ((n IS NOT NULL) AND (id <> \'(\'::text));',
  'INSERT INTO "accounts" ("id", "n") VALUES (\'a\', 1);', 'INSERT INTO "accounts" ("id") VALUES (\'分號 ; 引號 \'\' $1 -- /* COMMIT; pg_sleep \');',
  'insert into "a""b" ("id") values (NULL);', "INSERT INTO \"t\" (\"v\") VALUES (') VALUES (');", "INSERT INTO \"t\" (\"v\") VALUES ('多行\n內容\\');",
  'INSERT INTO "t" ("a", "b", "c", "d", "e") VALUES (-5, 1.5, 1e+21, -1.5e-7, TRUE);', "INSERT INTO \"t\" (\"v\") VALUES ('\\x00ff');",
];
const bad = [
  'SELECT 1;', 'DROP TABLE "accounts" CASCADE;', 'DROP TABLE IF EXISTS accounts CASCADE;', 'DROP TABLE IF EXISTS "a" CASCADE, "b";',
  'CREATE TABLE accounts (id text);', 'CREATE TABLE "a" (id text) TABLESPACE x;', 'CREATE TABLE "a" (id text DEFAULT pg_read_file(\'x\'));',
  'CREATE INDEX i ON x (pg_sleep(1));', 'CREATE INDEX i ON x (CURRENT_SETTING(\'a\'));', 'CREATE INDEXi ON x (id);', 'ALTER TABLE "a" ADD CONSTRAINT "b" ;',
  'ALTER TABLE "a" OWNER TO x;', 'INSERT INTO "a" SELECT 1;', 'INSERT INTO "a" ("b") VALUES (1) RETURNING 1;', 'INSERT INTO "a" ("b") VALUES 1;', 'INSERT INTO a ("b") VALUES (1);',
  'INSERT INTO "a" ("b") VALUES (1), (2);', 'DO $$ BEGIN END $$;', 'COPY "a" FROM stdin;', 'CREATE FUNCTION f() RETURNS int;', 'COMMIT', 'BEGIN;', 'COMMIT;', 'ROLLBACK;', '/* x */', '/', '-', '$1', '\'未結束', '"', ';',
];
const noise = ['', '\n', '  ', '\t', '-- 註解 ; $ /* \' "\n', '--\n', ';', '\u3000', '\ufeff', '- -', '/ *'];
const frames = [
  (b) => header + 'BEGIN;\n' + b + '\nCOMMIT;\n', (b) => header + '-- created_at: 2026\nbegin;' + b + 'commit;', (b) => header + 'BEGIN;' + b, (b) => header + b + 'COMMIT;',
  (b) => header + 'BEGIN;COMMIT;' + b, (b) => header + 'BEGIN;' + b + 'COMMIT', (b) => header + 'BEGIN;' + b + 'COMMIT;-- 結尾', (b) => header + b, (b) => 'BEGIN;' + b + 'COMMIT;', (b) => '\ufeff \n' + header + 'BEGIN;' + b + 'COMMIT;',
];
save('backup-sql', [
  ...[...good, ...bad, ...noise].flatMap((one) => frames.map((frame) => frame(one))),
  ...series(3000, () => {
    const body = series(int(0, 6), () => pick([pick(good), pick(good), pick(good), pick(noise), pick(noise), int(0, 3) ? pick(good) : pick(bad)])).join(pick(['', '\n']));
    return (int(0, 4) ? frames[int(0, 1)] : pick(frames))(body);
  }),
].map((sql) => ({ sql, header: isAssetPilotPostgresBackup(sql), error: attempt(() => assertRestorableBackupSql(sql)).error ?? '' })));

const { parseResticBackupSettings, resticBackupWindow, RESTIC_BACKUP_INTERVALS } = await lib('resticBackupPolicy');
const odd = [undefined, null, true, false, 0, 1, 5, 6, 7, 8, 24, 25, 14, 3650, 3651, 10000, 10001, 8.5, -1, '6', '', [], {}, 1e21];
save('restic-settings', series(4000, () => {
  const input = { enabled: pick([true, false, true, false, pick(odd)]), intervalHours: pick([...RESTIC_BACKUP_INTERVALS, pick(odd)]), retentionDays: pick([int(1, 3650), pick(odd)]), minimumSnapshots: pick([int(8, 10000), pick(odd)]) };
  return { input, out: parseResticBackupSettings(input) };
}));
save('restic-window', series(4000, (i) => {
  const interval = pick(RESTIC_BACKUP_INTERVALS);
  const edge = resticBackupWindow(Date.UTC(2026, 11, 23) + int(-400, 400) * 86_400_000 + int(0, 86_399_999), interval);
  const now = pick([edge.current, edge.current - 1, edge.next, edge.next - 1, edge.current + int(0, 3_600_000)]);
  return { now, interval, ...resticBackupWindow(now, interval) };
}));

const keys = ['A', 'JWT_SECRET', 'export B', ' C ', 'D ', 'E.F', '', '中文', '#K', 'A'];
const values = ['', ' ', 'x', ' x ', 'a b', 'a#b', 'a # b', '#', '"q"', "'q'", '`q`', '"a\\nb"', "'a\\nb'", '"多\n行"', '"未結束', "'未結束", '"a" 後面', '"a" # b', 'a=b', '=', 'postgres://u:p%40@h/db?sslmode=require', '"a\'b"', 'a"b', '""', "''"];
save('dotenv', series(4000, () => {
  const text = series(int(0, 6), () => pick([
    pick(keys) + '=' + pick(values), pick(keys) + '=' + pick(values), pick(keys) + '=' + pick(values), '# 註解', '', '沒有等號', '   ', '\t',
  ]) + pick(['\n', '\n', '\n', '\r\n', '\n\n', ''])).join('');
  return { text, out: { ...parseEnv(text) } };
}));
