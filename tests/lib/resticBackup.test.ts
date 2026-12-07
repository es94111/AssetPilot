import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { once } from 'node:events';
import { existsSync, mkdtempSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { setTimeout as delay } from 'node:timers/promises';
import { DEFAULT_RESTIC_BACKUP_SETTINGS as defaults, parseResticBackupSettings, resticBackupWindow } from '../../lib/resticBackupPolicy';
import { applyResticRetention, getResticRepository, pruneResticRepository, recoverResticSnapshot, uploadResticSnapshot, type ResticRepository, type ResticRunRecord } from '../../lib/resticBackupRepository';

test('Restic settings enforce the minimum and schedule on Taipei boundaries', () => {
  assert.deepEqual(parseResticBackupSettings(defaults), defaults);
  for (const invalid of [{ minimumSnapshots: 7 }, { intervalHours: 5 }, { retentionDays: 0 }, { enabled: 1 }]) {
    assert.equal(parseResticBackupSettings({ ...defaults, ...invalid }), null);
  }
  const atMidnight = Date.parse('2026-12-07T16:00:00Z');
  assert.deepEqual(resticBackupWindow(atMidnight, 6), { current: atMidnight, next: atMidnight + 6 * 3_600_000 });
  assert.equal(resticBackupWindow(atMidnight - 1, 6).next, atMidnight);
});

test('Restic only uses a dedicated MEGA S4 bucket and runtime credentials', () => {
  const env = {
    NODE_ENV: 'test' as const,
    ASSETPILOT_RESTIC_ENDPOINT: 'https://s3.eu-amsterdam-1.megas4.com',
    ASSETPILOT_RESTIC_BUCKET: 'assetpilot-restic',
    ASSETPILOT_RESTIC_REGION: 'us-east-2',
    ASSETPILOT_RESTIC_PASSWORD: 'fixture-password',
    ASSETPILOT_RESTIC_ACCESS_KEY_ID: 'fixture-access',
    ASSETPILOT_RESTIC_SECRET_ACCESS_KEY: 'fixture-secret',
  };
  assert.equal(getResticRepository(env)?.url, 's3:https://s3.eu-amsterdam-1.megas4.com/assetpilot-restic/assetpilot');
  assert.equal(getResticRepository({ ...env, TRANSACTION_PHOTO_S3_BUCKET: 'assetpilot-restic' }), null);
  assert.equal(getResticRepository({ ...env, ASSETPILOT_RESTIC_ENDPOINT: 'https://s3.eu-amsterdam-1.megas4.com.other.example' }), null);
});

test('real Restic verifies and restores snapshots, and retains 14 days plus a minimum of eight', {
  skip: spawnSync('restic', ['version']).status !== 0 && 'Restic CLI is required for the repository test',
}, async (t) => {
  const root = mkdtempSync(path.join(os.tmpdir(), 'assetpilot-restic-test-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const repo: ResticRepository = { url: path.join(root, 'repo'), password: 'fixture-only-password', accessKey: '', secretKey: '', region: '' };
  const payload = path.join(root, 'payload');
  mkdirSync(payload);
  const signal = new AbortController().signal;
  function cli(...args: string[]) {
    const output = spawnSync('restic', args, { cwd: payload, encoding: 'utf8', env: { ...process.env, RESTIC_CACHE_DIR: path.join(root, 'cache'), RESTIC_REPOSITORY: repo.url, RESTIC_PASSWORD: repo.password } });
    assert.equal(output.status, 0, output.stderr);
    return output.stdout;
  }
  cli('init');
  const fixture = 'private fixture 3b61cef50e164e22';
  const manifest = JSON.stringify({ runId: 'real-test', knownGaps: 0 });
  writeFileSync(path.join(payload, 'manifest.json'), manifest);
  writeFileSync(path.join(payload, 'fixture'), fixture);
  const result = await uploadResticSnapshot(repo, 'real-test', payload, manifest, signal);
  assert.deepEqual(await recoverResticSnapshot(repo, 'real-test', signal), result);
  assert.equal(await recoverResticSnapshot(repo, 'unknown', signal), null);
  const restored = path.join(root, 'restore');
  const live = JSON.parse(cli('snapshots', '--json'))[0];
  cli('restore', result.id, '--target', restored, '--verify');
  assert.equal(readFileSync(path.join(restored, live.paths[0], 'fixture'), 'utf8'), fixture);

  const day = 86_400_000;
  const now = Date.now();
  const time = (daysAgo: number) => new Date(now - daysAgo * day).toISOString().slice(0, 19).replace('T', ' ');
  const old = [20, 21, 22, 23, 24, 25, 26, 27, 28];
  for (const daysAgo of [...old, 2, 3]) {
    cli('backup', '--host', 'assetpilot', '--tag', `assetpilot-verified,assetpilot-run-age-${daysAgo}`, '--time', time(daysAgo), '.');
  }
  cli('backup', '--host', 'assetpilot', '--tag', 'assetpilot-pending', '.');
  // The subprocess wrote its tag but the application could not confirm it.
  cli('backup', '--host', 'assetpilot', '--tag', 'assetpilot-verified,assetpilot-run-lost-response', '.');
  // A restored database has no record of this otherwise identical orphan.
  cli('backup', '--host', 'assetpilot', '--tag', 'assetpilot-verified,assetpilot-run-no-history', '--time', time(1), '.');
  const records = new Map<string, ResticRunRecord>([['real-test', { status: 'success', snapshotId: result.id }],
    ['lost-response', { status: 'failed', snapshotId: null }]]);
  for (const snapshot of JSON.parse(cli('snapshots', '--json', '--tag', 'assetpilot-verified'))) {
    const tag = snapshot.tags.find((value: string) => value.startsWith('assetpilot-run-age-'));
    if (tag) records.set(tag.slice('assetpilot-run-'.length), { status: 'success', snapshotId: snapshot.id });
  }
  // Kill a real lock holder and shorten the client's wait in this disposable repository.
  const originalPath = process.env.PATH;
  assert.ok(originalPath);
  const resticPath = originalPath.split(path.delimiter).map(directory => path.resolve(directory, 'restic')).find(existsSync);
  assert.ok(resticPath);
  const bin = path.join(root, 'bin');
  mkdirSync(bin);
  writeFileSync(path.join(bin, 'restic'), `#!${process.execPath}
const { spawnSync } = require('node:child_process');
const args = process.argv.slice(2);
const retries = args.indexOf('--retry-lock');
if (retries !== -1) args[retries + 1] = '4s';
process.exitCode = spawnSync(${JSON.stringify(resticPath)}, args, { stdio: 'inherit' }).status ?? 1;
`, { mode: 0o700 });
  const locker = spawn('restic', ['backup', '--stdin', '--host', 'lock-fixture'], {
    env: { ...process.env, RESTIC_CACHE_DIR: path.join(root, 'cache'), RESTIC_REPOSITORY: repo.url, RESTIC_PASSWORD: repo.password },
    stdio: ['pipe', 'ignore', 'ignore'],
  });
  const released = once(locker, 'exit');
  let maintenance: Promise<void> | undefined;
  process.env.PATH = `${bin}${path.delimiter}${originalPath}`;
  try {
    try {
      const deadline = Date.now() + 10_000;
      while (readdirSync(path.join(repo.url, 'locks')).length === 0) {
        assert.ok(Date.now() < deadline, 'Restic did not acquire a lock in time');
        await delay(20);
      }
      maintenance = applyResticRetention(repo, defaults, signal, ids => {
        assert.ok(ids.includes('lost-response'));
        assert.ok(ids.includes('no-history'));
        return records;
      });
      await Promise.race([maintenance.then(() => assert.fail('Maintenance did not wait for the lock')), delay(2_000)]);
    } finally {
      locker.kill('SIGKILL');
      const [, stoppedBy] = await released;
      assert.equal(stoppedBy, 'SIGKILL');
    }
    await maintenance;
  } finally {
    process.env.PATH = originalPath;
  }
  await pruneResticRepository(repo, defaults.retentionDays, signal);
  const verified = JSON.parse(cli('snapshots', '--json', '--tag', 'assetpilot-verified'));
  const ages = verified.map((snapshot: { time: string }) => Math.round((now - Date.parse(snapshot.time)) / day)).sort((a: number, b: number) => a - b);
  assert.deepEqual(ages, [0, 1, 2, 3, 20, 21, 22, 23, 24]);
  assert.equal(JSON.parse(cli('snapshots', '--json', '--tag', 'assetpilot-pending')).length, 2);
  cli('check', '--read-data');
});
