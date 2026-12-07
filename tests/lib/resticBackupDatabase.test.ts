import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import dns from 'node:dns/promises';
import { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { Client } from 'pg';
import { DEFAULT_RESTIC_BACKUP_SETTINGS as defaults, resticBackupWindow } from '../../lib/resticBackupPolicy';

const fixtureUrl = process.env.ASSETPILOT_RESTIC_TEST_DATABASE_URL;
const restoreUrl = process.env.ASSETPILOT_RESTIC_TEST_RESTORE_URL;

test('Restic admin, scheduled backup, failure recovery and isolated PostgreSQL restore', {
  skip: (!fixtureUrl || !restoreUrl) && 'Requires two disposable PostgreSQL test databases',
}, async (t) => {
  assert.ok(fixtureUrl && restoreUrl && fixtureUrl !== restoreUrl);
  const fixture = new Client({ connectionString: fixtureUrl });
  const restored = new Client({ connectionString: restoreUrl });
  for (const client of [fixture, restored]) {
    await client.connect();
    t.after(() => client.end());
    const existing = await client.query("SELECT relname FROM pg_class WHERE relnamespace = 'public'::regnamespace LIMIT 1");
    assert.equal(existing.rowCount, 0, 'Use empty disposable test databases');
  }
  const root = mkdtempSync(path.join(os.tmpdir(), 'assetpilot-restic-integration-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const data = path.join(root, 'data');
  const photos = path.join(data, 'photos');
  mkdirSync(photos, { recursive: true });
  const remoteRepo = process.env.ASSETPILOT_RESTIC_TEST_REPOSITORY;
  if (remoteRepo) assert.match(remoteRepo, /^s3:https:\/\/s3\.[a-z0-9-]+\.(?:megas4\.com|s4\.mega\.io)\/assetpilot-restic\/compatibility-db-[a-f0-9-]+$/);
  const repository = {
    url: remoteRepo || path.join(root, 'repo'),
    password: process.env.ASSETPILOT_RESTIC_TEST_REPOSITORY_PASSWORD || 'synthetic-restic-only-secret',
    region: process.env.ASSETPILOT_RESTIC_TEST_REGION || '',
    accessKey: process.env.ASSETPILOT_RESTIC_TEST_ACCESS_KEY_ID || '',
    secretKey: process.env.ASSETPILOT_RESTIC_TEST_SECRET_ACCESS_KEY || '',
  };
  Object.assign(process.env, {
    DATABASE_URL: fixtureUrl, DIRECT_URL: fixtureUrl, APP_URL: 'https://restic-tests.example',
    ENV_PATH: path.join(data, '.env'), TRANSACTION_PHOTO_LOCAL_DIR: photos,
    JWT_SECRET: 'fixture-only-restic-session-signing-secret', PHOTO_MASTER_KEY: Buffer.alloc(32, 42).toString('base64'),
    APPLE_PRIVATE_KEY: 'synthetic-apple-key-only-from-environment',
    TRANSACTION_PHOTO_S3_ENDPOINT: 'https://photo-backup.example.test',
    TRANSACTION_PHOTO_S3_BUCKET: 'photos-fixture', TRANSACTION_PHOTO_S3_REGION: 'us-east-1',
    TRANSACTION_PHOTO_S3_ACCESS_KEY_ID: 'synthetic-photo-key', TRANSACTION_PHOTO_S3_SECRET_ACCESS_KEY: 'synthetic-photo-secret',
    ASSETPILOT_RESTIC_ENDPOINT: 'https://s3.eu-amsterdam-1.megas4.com', ASSETPILOT_RESTIC_REGION: 'us-east-2',
    ASSETPILOT_RESTIC_BUCKET: 'restic-fixture', ASSETPILOT_RESTIC_ACCESS_KEY_ID: 'fixture-id',
    ASSETPILOT_RESTIC_SECRET_ACCESS_KEY: 'fixture-secret', ASSETPILOT_RESTIC_PASSWORD: repository.password,
  });
  const { GET, PUT, POST } = await import('../../app/api/database/restic/route');
  const photoEncryption = await import('../../app/api/admin/transaction-photos/encrypt/route');
  const photoCompression = await import('../../app/api/admin/transaction-photos/compress/route');
  const { DATABASE_RESTORE_LOCK } = await import('../../lib/databaseBackups');
  const { initDB, getDB, queryOne } = await import('../../lib/db');
  const { createLoginSession } = await import('../../lib/sessionHelpers');
  const { encryptPhoto, decryptPhoto } = await import('../../lib/photoCrypto');
  const { getResticBackupStatus, runResticBackupTick } = await import('../../lib/resticBackupScheduler');
  await initDB();
  const db = getDB();
  t.after(() => db.close());

  function cli(...args: string[]) {
    const result = spawnSync('restic', ['-o','s3.bucket-lookup=path', ...args], { env: {
      ...process.env, RESTIC_CACHE_DIR: path.join(root, 'cache'), RESTIC_REPOSITORY: repository.url,
      RESTIC_PASSWORD: repository.password, AWS_DEFAULT_REGION: repository.region,
      AWS_ACCESS_KEY_ID: repository.accessKey, AWS_SECRET_ACCESS_KEY: repository.secretKey,
    }, encoding: 'utf8' });
    assert.equal(result.status, 0, remoteRepo ? `Restic command ${args[0]} failed` : result.stderr);
    return result.stdout;
  }
  cli('init');
  const { NextRequest } = await import('next/server');
  function token(id: string, admin: boolean, role: string) {
    db.run("INSERT INTO users (id, email, password_hash, display_name, is_admin, admin_role) VALUES (?, ?, '', 'Restic Test', ?, ?)",
      [id, `${id}@example.test`, admin ? 1 : 0, role]);
    return createLoginSession(id, 0, {}).token;
  }
  const owner = token('restic-owner', true, 'super');
  const viewer = token('restic-viewer', true, 'readonly');
  const member = token('restic-member', false, 'super');
  db.run(`INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id)
    VALUES ('personal:restic-owner', 'Fixture ledger', 'restic-owner', 'restic-owner')`);
  db.run(`INSERT INTO transactions (id, user_id, type, amount, currency, date)
    VALUES ('fixture-tx', 'restic-owner', 'expense', 197, 'TWD', '2026-01-01')`);
  function request(method: string, auth = owner, body?: object) {
    return new NextRequest(`${process.env.APP_URL}/api/database/restic`, { method, headers: {
      cookie: auth ? `authToken=${auth}` : '', origin: process.env.APP_URL!, 'Content-Type': 'application/json',
    }, body: body ? JSON.stringify(body) : undefined });
  }

  for (const [auth, status] of [['', 401], [viewer, 403], [member, 403]] as const) {
    assert.equal((await GET(request('GET', auth))).status, status);
    assert.equal((await PUT(request('PUT', auth, defaults))).status, status);
    assert.equal((await POST(request('POST', auth))).status, status);
  }
  await fixture.query('SELECT pg_advisory_lock(hashtextextended($1, 0))', [DATABASE_RESTORE_LOCK]);
  try {
    assert.equal((await photoEncryption.POST(request('POST'))).status, 409);
    assert.equal((await photoCompression.POST(request('POST'))).status, 409);
  } finally {
    await fixture.query('SELECT pg_advisory_unlock(hashtextextended($1, 0))', [DATABASE_RESTORE_LOCK]);
  }
  assert.equal((await PUT(request('PUT', owner, { ...defaults, minimumSnapshots: 7 }))).status, 400);
  assert.equal((await PUT(request('PUT', owner, { ...defaults, enabled: true }))).status, 200);
  const content = Buffer.from('synthetic encrypted photograph');
  const ciphertext = encryptPhoto('restic-owner', content);
  writeFileSync(path.join(photos, 'photo.enc'), ciphertext);
  t.mock.method(dns, 'lookup', async () => [{ address: '203.0.114.21', family: 4 }]);
  t.mock.method(globalThis, 'fetch', async (url: string, options: RequestInit) => {
    assert.equal(url, 'https://photo-backup.example.test/photos-fixture/receipt.enc');
    assert.equal(options.method, 'GET');
    return new Response(new Uint8Array(ciphertext), { headers: { 'Content-Type': 'image/jpeg' } });
  });
  const makeAttachment = (id: string, file: string) => db.run(`INSERT INTO transaction_attachments
    (id, user_id, transaction_id, storage, local_path, filename, mime_type, byte_size, created_at) VALUES (?, 'restic-owner', 'fixture-tx', 'local', ?, 'receipt.jpg', 'image/jpeg', ?, ?)`,
  [id, file, content.length, Date.now()]);
  makeAttachment('photo-test', 'photo.enc');
  db.run(`INSERT INTO transaction_attachments
    (id, user_id, transaction_id, storage, object_key, bucket, endpoint, filename, mime_type, byte_size, created_at)
    VALUES ('s3-test', 'restic-owner', 'fixture-tx', 's3', 'receipt.enc', 'photos-fixture', 'https://photo-backup.example.test', 'receipt.jpg', 'image/jpeg', ?, ?)`,
  [content.length, Date.now()]);
  writeFileSync(path.join(data, 'fixture-note'), 'fixture data volume');

  assert.equal((await POST(request('POST'))).status, 202);
  assert.equal((await POST(request('POST'))).status, 409);
  const next = resticBackupWindow(Date.now(), 6).next;
  await Promise.all([runResticBackupTick(repository, next), runResticBackupTick(repository, next)]);
  const first = getResticBackupStatus().lastSuccess;
  assert.ok(first?.snapshotId);
  assert.equal(JSON.parse(cli('snapshots', '--json', '--tag', 'assetpilot-verified')).length, 1);
  // A restart after several missed slots creates only the newest due job.
  const later = next + 48 * 3_600_000;
  await runResticBackupTick(repository, later);
  await runResticBackupTick(repository, later);
  assert.equal(queryOne("SELECT COUNT(*) AS total FROM restic_backup_runs WHERE source = 'scheduled'")?.total?.toString(), '1');
  const latest = getResticBackupStatus().lastSuccess;
  assert.ok(latest?.snapshotId && latest.snapshotId !== first.snapshotId);

  // Simulate a missing repository and then an unexpected missing source attachment.
  assert.equal((await POST(request('POST'))).status, 202);
  await runResticBackupTick({ ...repository, url: path.join(root, 'unavailable') });
  assert.equal(getResticBackupStatus().lastRun?.status, 'failed');
  assert.equal(getResticBackupStatus().lastSuccess?.snapshotId, latest.snapshotId);
  makeAttachment('historical-gap', 'missing.enc');
  assert.equal((await POST(request('POST'))).status, 202);
  await runResticBackupTick(repository);
  assert.equal(getResticBackupStatus().lastRun?.errorCode, 'attachment_missing');
  assert.equal(getResticBackupStatus().lastSuccess?.snapshotId, latest.snapshotId);
  process.env.ASSETPILOT_RESTIC_KNOWN_GAPS = JSON.stringify({ 'historical-gap': 'missing_file' });
  assert.equal((await POST(request('POST'))).status, 202);
  await runResticBackupTick(repository);
  const final = getResticBackupStatus().lastSuccess;
  assert.ok(final?.snapshotId);
  assert.equal(final.knownGaps, 1);

  const recovery = path.join(root, 'restore');
  const [snapshot] = JSON.parse(cli('snapshots', '--json', final.snapshotId));
  cli('restore', final.snapshotId, '--target', recovery, '--verify');
  const bundle = path.join(recovery, snapshot.paths[0]);
  const manifest = JSON.parse(readFileSync(path.join(bundle, 'manifest.json'), 'utf8'));
  const dump = path.join(bundle, 'database.dump');
  assert.equal(createHash('sha256').update(readFileSync(dump)).digest('hex'), manifest.database.sha256);
  const photo = manifest.attachments.find((item: { id: string }) => item.id === 'photo-test');
  const s3Photo = manifest.attachments.find((item: { id: string }) => item.id === 's3-test');
  assert.equal(s3Photo.bucket, 'photos-fixture');
  assert.equal(s3Photo.objectKey, 'receipt.enc');
  assert.deepEqual(readFileSync(path.join(bundle, s3Photo.file)), ciphertext);
  assert.deepEqual(decryptPhoto('restic-owner', readFileSync(path.join(bundle, photo.file))), content);
  assert.equal(readFileSync(path.join(bundle, 'data', 'fixture-note'), 'utf8'), 'fixture data volume');
  const deploymentJson = readFileSync(path.join(bundle, 'deployment.json'), 'utf8');
  assert.equal(deploymentJson.includes(repository.password), false);
  const { runtimeEnvironment } = JSON.parse(deploymentJson);
  assert.equal(runtimeEnvironment.APPLE_PRIVATE_KEY, 'synthetic-apple-key-only-from-environment');
  const contents = spawnSync('pg_restore', ['--list', dump], { encoding: 'utf8' });
  assert.equal(contents.status, 0, contents.stderr);
  const restoreList = path.join(root, 'restore.list');
  writeFileSync(restoreList, contents.stdout.split('\n').filter(line => !/^\d+; \d+ \d+ SCHEMA - public(?: |$)/.test(line)).join('\n'));
  const restore = spawnSync('pg_restore', ['--no-owner', '--no-privileges', '--exit-on-error', '--single-transaction', '--use-list', restoreList, '--dbname', restoreUrl, dump], { encoding: 'utf8' });
  assert.equal(restore.status, 0, restore.stderr);
  const ledger = await restored.query(`SELECT l.name, t.amount::text AS amount, t.currency, COUNT(a.id)::int AS attachments
    FROM financial_ledgers l JOIN transactions t ON t.user_id = l.data_owner_id
    JOIN transaction_attachments a ON a.transaction_id = t.id
    GROUP BY l.name, t.amount, t.currency`);
  assert.deepEqual(ledger.rows, [{ name: 'Fixture ledger', amount: '197', currency: 'TWD', attachments: 3 }]);
  const decryptScript = path.join(root, 'decrypt-restored-photo.mjs');
  writeFileSync(decryptScript, `
    import assert from 'node:assert/strict';
    import { readFileSync } from 'node:fs';
    import { initDB, getDB } from ${JSON.stringify(new URL('../../lib/db.ts', import.meta.url).href)};
    import { decryptPhoto } from ${JSON.stringify(new URL('../../lib/photoCrypto.ts', import.meta.url).href)};
    await initDB();
    try {
      for (const photo of process.argv.slice(2)) {
        assert.equal(decryptPhoto('restic-owner', readFileSync(photo)).toString(), 'synthetic encrypted photograph');
      }
    } finally { await getDB().close(); }
  `);
  const isolatedPhoto = spawnSync(process.execPath, [
    '--experimental-transform-types', '--import', './tests/setup/register.mjs',
    decryptScript, path.join(bundle, photo.file), path.join(bundle, s3Photo.file),
  ], { encoding: 'utf8', timeout: 30_000, env: {
    NODE_ENV: 'test', PATH: process.env.PATH, ...runtimeEnvironment,
    DATABASE_URL: restoreUrl, DIRECT_URL: restoreUrl, ENV_PATH: path.join(bundle, 'data', '.env'),
  } });
  assert.equal(isolatedPhoto.status, 0, isolatedPhoto.stderr || isolatedPhoto.error?.message || String(isolatedPhoto.signal));
  cli('check', '--read-data');
});
