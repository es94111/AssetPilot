// 準備或清除比較量測的環境：node server/testdata/benchmark/prepare.mjs up|down|go
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { admin, buildGo, copyDatabase, databaseURL, docker, down, root, save, state, up } from './lab.mjs';

const action = process.argv[2];
assert.ok(['up', 'down', 'go'].includes(action), '用法：prepare.mjs up|down|go');
if (action === 'down') { down(); process.exit(); }
if (action === 'go') { buildGo(); process.exit(); }
for (const name of ['.env', '.env.local', '.env.production', '.env.production.local']) assert.ok(!existsSync(join(root, name)), '不能有環境檔');
assert.ok(existsSync(join(root, 'build/BUILD_ID')), '先執行 npm run build');
await up();
buildGo();
const home = mkdtempSync(join(state, 'bench-'));
const port = /:(\d+)$/.exec(docker('port', 'ap49-pg', '5432/tcp').split('\n')[0])[1];
const child = (script, database) => execFileSync(process.execPath, ['--experimental-transform-types', '--import', './tests/setup/register.mjs',
  'server/testdata/benchmark/' + script], { cwd: root, stdio: 'inherit', env: {
  PATH: process.env.PATH, HOME: home, ENV_PATH: join(home, '.env'), DATABASE_URL: databaseURL(database, '127.0.0.1:' + port),
  ASSETPILOT_GO_JOBS: 'invoice-match,recurring,stock-recurring,stock-price,webhook,reports,restic,push,keyring,audit-prune' } });
child('base-fixture.mjs', 'assetpilot_bench_test');
const client = await admin('assetpilot_bench_test');
await client.query('VACUUM ANALYZE');
await client.end();
await copyDatabase('bench_core', 'assetpilot_bench_test');
await copyDatabase('bench_heavy', 'assetpilot_bench_test');
child('heavy-fixture.mjs', 'bench_heavy');
const base = JSON.parse(readFileSync(join(home, 'base.json'), 'utf8'));
save({ envFile: join(home, '.env'), base, heavy: JSON.parse(readFileSync(join(home, 'heavy.json'), 'utf8')) });
console.log(JSON.stringify({ event: 'prepared', fixture: base.fixture, total: base.total, november: base.november }));
