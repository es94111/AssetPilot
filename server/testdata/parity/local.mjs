// Node 站用參考版本：先執行 node tools/node-reference.mjs --build。All data is synthetic and transient.
import { execFileSync, spawnSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { existsSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';
import { referenceDir } from '../reference.mjs';
import { coverage } from './coverage.mjs';
import { checkGroups, readRouted, summarize } from './go-station.mjs';
import { requestsFor, runsFor, scenarios, suites } from './scenarios.mjs';

const root = fileURLToPath(new URL('../../../', import.meta.url));
const reference = referenceDir();
const script = (name) => join(root, 'server/testdata', name);
const only = process.argv.slice(2).find((arg) => arg.startsWith('--only='))?.slice(7);
if (only !== undefined && (!process.argv.includes('--partial') || !suites.has(only))) {
  throw new Error('Select a known suite with --partial --only=' + [...suites.keys()].join('|'));
}
// --go=群組 讓右站改由 Go 接收請求，none 表示全部轉送，all 表示登記過的都由 Go 處理。
const go = process.argv.slice(2).find((arg) => arg.startsWith('--go='))?.slice(5);
if (go !== undefined) checkGroups(go);
const routed = [];
const missing = coverage(scenarios);
if (missing.length && !process.argv.includes('--partial')) {
  throw new Error(`Missing ${missing.length} cases. Run coverage.mjs for the list.`);
}
if (missing.length) console.warn(`Partial HTTP test only. ${missing.length} cases still missing.`);
for (const name of ['.env', '.env.local', '.env.production', '.env.production.local']) {
  if (existsSync(join(reference, name))) throw new Error('參考版本裡不能有 Next.js 的環境檔');
}
if (!existsSync(join(reference, 'build/BUILD_ID'))) throw new Error('參考版本還沒有建置，請執行 node tools/node-reference.mjs --build');

// TEST_POSTGRES=19 改用 PostgreSQL 19，TEST_SCHEMA=legacy 改用從早期版本升級上來的資料庫結構。
const image = process.env.TEST_POSTGRES === '19'
  ? 'postgres:19.0-alpine3.24@sha256:10a21b9b9a2c810d9624be139ccf1cb597b5a3c502f535185dacc46c321bbb61'
  : 'postgres:17-alpine@sha256:f9cf3e1f0066f0eb0c48707d864f0ac5941e9ff454a072077d97a4d278d07d73';
for (const name of only ? [only] : suites.keys()) {
  for (const [index, cases] of runsFor(name).entries()) {
    console.log('Comparing suite', name + (index ? '-initialized' : ''), requestsFor(cases).length, 'requests per station');
    if (!await runSuite(name, index)) process.exit(); // 中止後不再跑其他組
  }
}
if (go !== undefined) {
  const problem = summarize(go, routed);
  if (problem) {
    console.error(problem);
    process.exitCode = 1;
  }
}

function build(tmp, name, ...flags) {
  const { status } = spawnSync('go', ['build', ...flags, '-o', join(tmp, name), './cmd/' + name], {
    cwd: join(root, 'server'), stdio: 'inherit',
  });
  if (status !== 0) throw new Error('go build ./cmd/' + name + ' failed');
}

async function runSuite(name, index) {
  const tmp = mkdtempSync(join(tmpdir(), 'assetpilot-parity-'));
  const password = randomBytes(24).toString('hex');
  const docker = (...args) => execFileSync('docker', args, {
    encoding: 'utf8', env: { ...process.env, POSTGRES_PASSWORD: password },
  }).trim();
  let id;
  try {
    // Use a dedicated ephemeral database. Never connect to DATABASE_URL from the shell.
    build(tmp, 'parity');
    if (go !== undefined) build(tmp, 'assetpilot', '-tags', 'parity');
    id = docker('run', '-d', '--rm', '-p', '127.0.0.1::5432', '-e', 'POSTGRES_PASSWORD', image);
    const port = /^127\.0\.0\.1:(\d+)$/.exec(docker('port', id, '5432/tcp'))?.[1];
    if (!port) throw new Error('PostgreSQL must be bound to loopback only.');
    for (let i = 0; ; i++) {
      try {
        docker('exec', id, 'pg_isready', '-h', '127.0.0.1', '-U', 'postgres');
        break;
      } catch {
        if (i >= 30) throw new Error('PostgreSQL did not start');
        await delay(500);
      }
    }
    const flags = ['--experimental-transform-types', '--import', script('reference-hooks.mjs'), '--import', './tests/setup/register.mjs'];
    const env = {
      PATH: process.env.PATH, NEXT_TELEMETRY_DISABLED: '1', TEST_SCHEMA: process.env.TEST_SCHEMA ?? '',
      ASSETPILOT_GO_JOBS: 'invoice-match,recurring,stock-recurring,stock-price,webhook,reports,restic,push,keyring,audit-prune',
    };
    if (name === 'core') {
      // The Node-only reference needs a movable user clock. Keep it out of both
      // fixed-clock HTTP stations and never clone its records into either one.
      docker('exec', id, 'createdb', '-U', 'postgres', 'parity_recurring_test');
      const home = mkdtempSync(join(tmp, 'recurring-'));
      execFileSync(process.execPath, [...flags, script('parity/recurring.mjs')], {
        cwd: reference, stdio: 'inherit', timeout: 120_000,
        env: {
          ...env, HOME: home, ENV_PATH: join(home, '.env'),
          TEST_DATABASE_URL: `postgresql://postgres:${password}@127.0.0.1:${port}/parity_recurring_test`,
        },
      });
    }
    const child = spawnSync(process.execPath, [...flags, script('parity/twins.mjs')], {
      cwd: reference, stdio: 'inherit',
      env: {
        ...env, PARITY_SUITE: name, PARITY_RUN: String(index), HOME: tmp, ENV_PATH: join(tmp, '.env'),
        PARITY_PG_PORT: port, PARITY_PG_PASSWORD: password, ...(go === undefined ? {} : { PARITY_GO: go }),
      },
    });
    if (child.error) throw child.error;
    if (go !== undefined) routed.push(...readRouted(tmp));
    // Report differences for all suites. An infrastructure or HTTP failure stops immediately.
    if (child.status === 2) process.exitCode = 1;
    else if (child.status !== 0) {
      if (go === undefined) throw new Error('Local HTTP comparison failed');
      process.exitCode = 1; // 原因已經印出，不再接一段堆疊
      return false;
    }
    return true;
  } finally {
    try {
      if (id) docker('stop', '--time', '5', id);
    } finally {
      rmSync(tmp, { recursive: true, force: true });
    }
  }
}
