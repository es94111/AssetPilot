import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { DEFAULT_RESTIC_BACKUP_SETTINGS as defaults, parseResticBackupSettings, resticBackupWindow } from '../../lib/resticBackupPolicy';
import { getResticRepository, maintainResticRepository, recoverResticSnapshot, uploadResticSnapshot, type ResticRepository } from '../../lib/resticBackupRepository';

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
  const old = [20, 21, 22, 23, 24, 25, 26, 27, 28];
  for (const daysAgo of [...old, 2, 3]) {
    const timestamp = new Date(now - daysAgo * day).toISOString().slice(0, 19).replace('T', ' ');
    cli('backup', '--host', 'assetpilot', '--tag', 'assetpilot-verified', '--time', timestamp, '.');
  }
  cli('backup', '--host', 'assetpilot', '--tag', 'assetpilot-pending', '.');
  await maintainResticRepository(repo, defaults, true, signal);
  const verified = JSON.parse(cli('snapshots', '--json', '--tag', 'assetpilot-verified'));
  const ages = verified.map((snapshot: { time: string }) => Math.round((now - Date.parse(snapshot.time)) / day)).sort((a: number, b: number) => a - b);
  assert.deepEqual(ages, [0, 2, 3, 20, 21, 22, 23, 24]);
  assert.equal(JSON.parse(cli('snapshots', '--json', '--tag', 'assetpilot-pending')).length, 1);
  cli('check', '--read-data');
});
