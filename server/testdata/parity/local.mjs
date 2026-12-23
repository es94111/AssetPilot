// Run from a clean checkout after npm run build. All data is synthetic and transient.
import { execFileSync, spawnSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { existsSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { setTimeout as delay } from 'node:timers/promises';
import { coverage } from './coverage.mjs';
import { requestsFor, runsFor, scenarios, suites } from './scenarios.mjs';

const root = fileURLToPath(new URL('../../../', import.meta.url));
const only = process.argv.slice(2).find((arg) => arg.startsWith('--only='))?.slice(7);
if (only !== undefined && (!process.argv.includes('--partial') || !suites.has(only))) {
  throw new Error('Select a known suite with --partial --only=' + [...suites.keys()].join('|'));
}
const missing = coverage(scenarios);
if (missing.length && !process.argv.includes('--partial')) {
  throw new Error(`Missing ${missing.length} cases. Run coverage.mjs for the list.`);
}
if (missing.length) console.warn(`Partial HTTP test only. ${missing.length} cases still missing.`);
for (const name of ['.env', '.env.local', '.env.production', '.env.production.local']) {
  if (existsSync(join(root, name))) throw new Error('Use a separate checkout without Next.js environment files.');
}
if (!existsSync(join(root, 'build/BUILD_ID'))) throw new Error('Run npm run build first.');

const image = 'postgres:17-alpine@sha256:f9cf3e1f0066f0eb0c48707d864f0ac5941e9ff454a072077d97a4d278d07d73';
for (const name of only ? [only] : suites.keys()) {
  for (const [index, cases] of runsFor(name).entries()) {
    console.log('Comparing suite', name + (index ? '-initialized' : ''), requestsFor(cases).length, 'requests per station');
    await runSuite(name, index);
  }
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
    execFileSync('go', ['build', '-o', join(tmp, 'parity'), './cmd/parity'], { cwd: join(root, 'server') });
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
    const flags = ['--experimental-transform-types', '--import', './tests/setup/register.mjs'];
    const env = {
      PATH: process.env.PATH, NEXT_TELEMETRY_DISABLED: '1',
      ASSETPILOT_GO_JOBS: 'invoice-match,recurring,stock-recurring,stock-price,webhook,reports,restic,push,keyring,audit-prune',
    };
    if (name === 'core') {
      // The Node-only reference needs a movable user clock. Keep it out of both
      // fixed-clock HTTP stations and never clone its records into either one.
      docker('exec', id, 'createdb', '-U', 'postgres', 'parity_recurring_test');
      const home = mkdtempSync(join(tmp, 'recurring-'));
      execFileSync(process.execPath, [...flags, 'server/testdata/parity/recurring.mjs'], {
        cwd: root, stdio: 'inherit', timeout: 120_000,
        env: {
          ...env, HOME: home, ENV_PATH: join(home, '.env'),
          TEST_DATABASE_URL: `postgresql://postgres:${password}@127.0.0.1:${port}/parity_recurring_test`,
        },
      });
    }
    const child = spawnSync(process.execPath, [...flags, 'server/testdata/parity/twins.mjs'], {
      cwd: root, stdio: 'inherit',
      env: {
        ...env, PARITY_SUITE: name, PARITY_RUN: String(index), HOME: tmp, ENV_PATH: join(tmp, '.env'),
        PARITY_PG_PORT: port, PARITY_PG_PASSWORD: password,
      },
    });
    if (child.error) throw child.error;
    // Report differences for all suites. An infrastructure or HTTP failure stops immediately.
    if (child.status === 2) process.exitCode = 1;
    else if (child.status !== 0) throw new Error('Local HTTP comparison failed');
  } finally {
    try {
      if (id) docker('stop', '--time', '5', id);
    } finally {
      rmSync(tmp, { recursive: true, force: true });
    }
  }
}
