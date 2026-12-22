// Use a fresh container per run. Do not inherit database URLs or credentials.
import { execFileSync, spawn } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { once } from 'node:events';
import { existsSync, mkdtempDisposableSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../../../', import.meta.url));
const mode = process.argv[2];
const modes = ['--smoke', '--plans', '--waits', '--worker-check', '--latency', '--soak',
  '--memory', '--heap', '--heap-no-opt', '--spaces', '--observe', '--observe-smoke'];
if (process.argv.length !== 3 || !modes.includes(mode)) throw new Error('Choose one of ' + modes.join(', '));
for (const file of ['.env', '.env.local', '.env.production', '.env.production.local']) {
  if (existsSync(join(root, file))) throw new Error('Use a clean worktree without environment files');
}
const workerOnly = mode === '--worker-check';
if (!workerOnly && !existsSync(join(root, 'build/BUILD_ID'))) throw new Error('Build Next.js first');
const image = 'postgres:17-alpine@sha256:f9cf3e1f0066f0eb0c48707d864f0ac5941e9ff454a072077d97a4d278d07d73';
const password = randomBytes(24).toString('hex');
const docker = (...args) => execFileSync('docker', args, {
  encoding: 'utf8', env: { ...process.env, POSTGRES_PASSWORD: password },
}).trim();
using temp = mkdtempDisposableSync(join(tmpdir(), 'bench-'));
let id;
try {
  id = docker('run', '--rm', '-d', '-e', 'POSTGRES_PASSWORD', '-e', 'POSTGRES_DB=assetpilot_bench_test',
    '-p', '127.0.0.1::5432', image);
  const port = /^127\.0\.0\.1:(\d+)$/.exec(docker('port', id, '5432/tcp'))?.[1];
  if (!port) throw new Error('Expected a loopback port');
  for (let i = 0; ; i++) {
    try {
      docker('exec', id, 'pg_isready', '-h', '127.0.0.1', '-U', 'postgres');
      break;
    } catch {
      if (i >= 30) throw new Error('PostgreSQL did not start');
      await delay(500);
    }
  }
  const child = spawn(process.execPath, ['--experimental-transform-types', '--import', './tests/setup/register.mjs',
    workerOnly ? 'server/testdata/benchmark/worker-check.mjs' : 'server/testdata/benchmark/run.mjs', mode], {
    ...(workerOnly ? { timeout: 90000 } : {}),
    cwd: root, stdio: ['ignore', 'inherit', 'inherit'],
    env: {
      PATH: process.env.PATH, HOME: temp.path, ENV_PATH: join(temp.path, '.env'),
      DATABASE_URL: 'postgresql://postgres:' + password + '@127.0.0.1:' + port + '/assetpilot_bench_test',
      NEXT_TELEMETRY_DISABLED: '1', ASSETPILOT_GO_JOBS: 'invoice-match,recurring,stock-recurring,stock-price,webhook,reports,restic,push,keyring,audit-prune',
    },
  });
  const [code] = await once(child, 'close');
  if (code !== 0) throw new Error('Local benchmark failed');
} finally {
  if (id) docker('stop', '--time', '5', id);
}
