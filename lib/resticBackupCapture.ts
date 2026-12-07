import { execFile } from 'node:child_process';
import { createHash } from 'node:crypto';
import { createReadStream } from 'node:fs';
import { cp, lstat, mkdir, readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { parseEnv, promisify } from 'node:util';
import type { Client } from 'pg';
import { decryptPhoto } from './photoCrypto';
import { ResticBackupError } from './resticBackupRepository';
import { S3ObjectReadError } from './s3Storage';
import { readStoredTransactionAttachment, type TransactionAttachmentRow } from './transactionAttachments';

const run = promisify(execFile);
const privateFile = { mode: 0o600 };
const deploymentPrefixes = [
  'APP_', 'APPLE_', 'JWT_', 'KEYRING_', 'OPENBAO_', 'VAPID_', 'PHOTO_MASTER_KEY',
  'TRANSACTION_PHOTO_', 'MEGA_S4_', 'S3_', 'GOOGLE_', 'CLOUDFLARE_TURNSTILE_',
  'PLAY_INTEGRITY_', 'RECEIPT_OCR_', 'SMTP_', 'RESEND_', 'EMAIL_', 'POSTGRES_', 'DATABASE_', 'PGSSL',
];
const deploymentFields = new Set([
  'API_TOKEN_ENCRYPTION_KEY', 'RECOVERY_CODE_LEGACY_PEPPER', 'NOTIFICATION_AI_SETTINGS_KEY',
  'DIRECT_URL', 'ENV_PATH', 'SSL_PATH', 'SSL_CERT_FILE', 'NODE_EXTRA_CA_CERTS',
  'ALLOWED_ORIGINS', 'ADMIN_EMAIL', 'ADMIN_IP_ALLOWLIST', 'TRUST_PROXY', 'SESSION_IDLE_TIMEOUT_DAYS',
  'EXCHANGE_RATE_API_KEY', 'IPINFO_TOKEN', 'TWSE_MAX_CONCURRENCY', 'PORT', 'LOG_LEVEL',
]);

function applicationEnvironment(env: NodeJS.Dict<string>) {
  return Object.fromEntries(Object.entries(env).filter(([name]) =>
    deploymentFields.has(name) || deploymentPrefixes.some(prefix => name.startsWith(prefix))));
}
const pgParameters: Record<string, string> = {
  sslmode: 'PGSSLMODE', sslrootcert: 'PGSSLROOTCERT', sslcert: 'PGSSLCERT',
  sslkey: 'PGSSLKEY', sslpassword: 'PGSSLPASSWORD', sslcrl: 'PGSSLCRL',
};

function dumpEnvironment(connectionString: string): NodeJS.ProcessEnv {
  const url = new URL(connectionString);
  const env: NodeJS.ProcessEnv = {
    NODE_ENV: process.env.NODE_ENV,
    PATH: process.env.PATH,
    HOME: process.env.HOME,
    PGHOST: url.hostname.replace(/^\[|\]$/g, ''),
    PGPORT: url.port || '5432',
    PGUSER: decodeURIComponent(url.username),
    PGPASSWORD: decodeURIComponent(url.password),
    PGDATABASE: decodeURIComponent(url.pathname.slice(1)),
    PGCONNECT_TIMEOUT: '10',
    PGAPPNAME: 'assetpilot-restic',
  };
  for (const [param, name] of Object.entries(pgParameters)) {
    env[name] = url.searchParams.get(param) ?? process.env[name];
  }
  return env;
}

async function hashFile(file: string): Promise<string> {
  const hash = createHash('sha256');
  for await (const data of createReadStream(file)) hash.update(data);
  return hash.digest('hex');
}

async function captureDatabase(client: Client, connectionString: string, directory: string, signal: AbortSignal) {
  const dump = path.join(directory, 'database.dump');
  await client.query('BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY');
  try {
    const snapshot = await client.query<{ id: string }>('SELECT pg_export_snapshot() AS id');
    const attachments = await client.query<TransactionAttachmentRow>('SELECT * FROM public.transaction_attachments ORDER BY id');
    await run('pg_dump', [
      '--format=custom', '--compress=0', '--schema=public', '--no-owner', '--no-privileges',
      '--no-password', '--lock-wait-timeout=15s', '--snapshot', snapshot.rows[0].id, '--file', dump,
    ], { env: dumpEnvironment(connectionString), signal, timeout: 30 * 60_000 });
    await client.query('COMMIT');
    return { attachments: attachments.rows, sha256: await hashFile(dump) };
  } catch {
    await client.query('ROLLBACK').catch(() => undefined);
    throw new ResticBackupError('database_export_failed');
  }
}

async function captureDeployment(directory: string, signal: AbortSignal) {
  const envPath = path.resolve(process.env.ENV_PATH || '/app/data/.env');
  const dataRoot = path.resolve(process.env.ASSETPILOT_RESTIC_DATA_DIR || path.dirname(envPath));
  const data = path.join(directory, 'data');
  const sslRoot = path.resolve(process.env.SSL_PATH || path.join(dataRoot, 'SSL'));
  const saved = await readFile(envPath, 'utf8').catch((error: NodeJS.ErrnoException) => {
    if (error.code === 'ENOENT') return '';
    throw error;
  });
  function includeFile(source: string) {
    signal.throwIfAborted();
    return lstat(source).then(info => {
      // The application secrets file is captured separately without the backup credentials.
      if (source === envPath || /^\.cache$|^\.env\.lock$/.test(path.basename(source))) return false;
      if (info.isSymbolicLink() || (!info.isFile() && !info.isDirectory())) throw new ResticBackupError('app_data_read_failed');
      return true;
    });
  }
  if (dataRoot === process.cwd() || dataRoot === path.parse(dataRoot).root) throw new ResticBackupError('app_data_read_failed');
  await cp(dataRoot, data, { recursive: true, preserveTimestamps: true, filter: includeFile });
  const extraSsl = path.relative(dataRoot, sslRoot).startsWith('..' + path.sep) || path.relative(dataRoot, sslRoot) === '..';
  if (extraSsl) {
    try {
      await lstat(sslRoot);
      await cp(sslRoot, path.join(directory, 'external-ssl'), { recursive: true, preserveTimestamps: true, filter: includeFile });
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error;
    }
  }
  const fileEnvironment = applicationEnvironment(parseEnv(saved));
  const runtimeEnvironment = applicationEnvironment(process.env);
  await writeFile(path.join(directory, 'deployment.json'), JSON.stringify({ envPath, dataRoot, sslRoot, fileEnvironment, runtimeEnvironment }), privateFile);
}

type GapReason = 'missing_file' | 'decrypt_failed';

function knownAttachmentGaps(): Map<string, GapReason> {
  const gaps = new Map<string, GapReason>();
  const input = process.env.ASSETPILOT_RESTIC_KNOWN_GAPS;
  if (!input) return gaps;
  try {
    const parsed: unknown = JSON.parse(input);
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) throw new Error();
    for (const [id, reason] of Object.entries(parsed)) {
      if (!id || (reason !== 'missing_file' && reason !== 'decrypt_failed')) throw new Error();
      gaps.set(id, reason);
    }
  } catch {
    throw new ResticBackupError('invalid_known_gaps');
  }
  return gaps;
}

async function captureAttachment(row: TransactionAttachmentRow, directory: string, expected?: GapReason) {
  const source = { id: row.id, storage: row.storage, localPath: row.local_path, objectKey: row.object_key, bucket: row.bucket, endpoint: row.endpoint };
  let stored: Awaited<ReturnType<typeof readStoredTransactionAttachment>>;
  try {
    stored = await readStoredTransactionAttachment(row, true);
  } catch (error) {
    const missing = (error as NodeJS.ErrnoException).code === 'ENOENT' || (error instanceof S3ObjectReadError && error.status === 404);
    if (missing && expected === 'missing_file') return { ...source, gap: expected };
    throw new ResticBackupError(missing ? 'attachment_missing' : 'attachment_read_failed');
  }
  const original = stored.body;
  let gap: GapReason | undefined;
  let decoded: Buffer | undefined;
  try {
    decoded = decryptPhoto(row.user_id, original);
  } catch {
    if (expected !== 'decrypt_failed') throw new ResticBackupError('attachment_decryption_failed');
    gap = expected;
  }
  const expectedSize = Number(row.byte_size);
  if (decoded && expectedSize > 0 && decoded.length !== expectedSize) throw new ResticBackupError('attachment_size_changed');
  const file = `attachments/${createHash('sha256').update(row.id).digest('hex')}`;
  await writeFile(path.join(directory, file), original, privateFile);
  return { ...source, ...stored.location, file, bytes: original.length, sha256: createHash('sha256').update(original).digest('hex'), gap };
}

export async function captureResticBackup(client: Client, connectionString: string, directory: string, runId: string, signal: AbortSignal) {
  const gaps = knownAttachmentGaps();
  const database = await captureDatabase(client, connectionString, directory, signal);
  try {
    await captureDeployment(directory, signal);
  } catch {
    throw new ResticBackupError('app_data_read_failed');
  }
  await mkdir(path.join(directory, 'attachments'), { mode: 0o700 });
  const attachments = [];
  for (const row of database.attachments) {
    signal.throwIfAborted();
    attachments.push(await captureAttachment(row, directory, gaps.get(row.id)));
  }
  const knownGaps = attachments.filter(attachment => attachment.gap).length;
  const manifest = JSON.stringify({ format: 1, runId, database: { file: 'database.dump', sha256: database.sha256 }, knownGaps, attachments });
  await writeFile(path.join(directory, 'manifest.json'), manifest, privateFile);
  return { manifest, knownGaps };
}
