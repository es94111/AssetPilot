import { execFile } from 'node:child_process';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import path from 'node:path';
import { promisify } from 'node:util';
import type { ResticBackupSettings } from './resticBackupPolicy';
import { isMegaS4Endpoint } from './s3Storage';

export class ResticBackupError extends Error {
  constructor(readonly code: string) { super(code); }
}

export interface ResticRepository {
  url: string;
  password: string;
  accessKey: string;
  secretKey: string;
  region: string;
}

const run = promisify(execFile);
const host = 'assetpilot';
const pendingTag = 'assetpilot-pending';
const verifiedTag = 'assetpilot-verified';
const snapshotIdPattern = /^[a-f0-9]{64}$/;

export function getResticRepository(env = process.env): ResticRepository | null {
  const endpoint = env.ASSETPILOT_RESTIC_ENDPOINT?.trim();
  const bucket = env.ASSETPILOT_RESTIC_BUCKET?.trim();
  const region = env.ASSETPILOT_RESTIC_REGION?.trim();
  const password = env.ASSETPILOT_RESTIC_PASSWORD;
  const accessKey = env.ASSETPILOT_RESTIC_ACCESS_KEY_ID;
  const secretKey = env.ASSETPILOT_RESTIC_SECRET_ACCESS_KEY;
  if (!endpoint || !bucket || !region || !accessKey?.trim() || !secretKey?.trim() || !password?.trim()) return null;
  if (!isMegaS4Endpoint(endpoint)) return null;
  if (!/^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$/.test(bucket) || !/^[a-z0-9-]+$/.test(region)) return null;
  if ([env.MEGA_S4_BUCKET, env.TRANSACTION_PHOTO_S3_BUCKET, env.S3_BUCKET].some(source => source?.trim() === bucket)) return null;
  return { url: `s3:${endpoint.replace(/\/$/, '')}/${bucket}/assetpilot`, password, accessKey, secretKey, region };
}

interface Snapshot {
  id: string;
  time: string;
  paths: string[];
}

function runTag(id: string) {
  return `assetpilot-run-${id}`;
}

async function restic(repo: ResticRepository, args: string[], signal: AbortSignal) {
  try {
    const { stdout } = await run('restic', ['-o', 's3.bucket-lookup=path', '-o', 's3.connections=2', ...args], {
      signal, timeout: 120 * 60_000, maxBuffer: 32 * 1024 * 1024,
      env: {
        NODE_ENV: process.env.NODE_ENV,
        PATH: process.env.PATH,
        HOME: process.env.HOME,
        SSL_CERT_FILE: process.env.SSL_CERT_FILE,
        RESTIC_CACHE_DIR: path.join(process.env.TMPDIR || '/tmp', 'assetpilot-restic-cache'),
        RESTIC_REPOSITORY: repo.url,
        RESTIC_PASSWORD: repo.password,
        AWS_ACCESS_KEY_ID: repo.accessKey,
        AWS_SECRET_ACCESS_KEY: repo.secretKey,
        AWS_DEFAULT_REGION: repo.region,
      },
    });
    return stdout;
  } catch (error) {
    if (signal.aborted) throw new ResticBackupError('backup_interrupted');
    const code = (error as { code?: string | number }).code;
    switch (code) {
      case 'ENOENT': throw new ResticBackupError('restic_unavailable');
      case 3: throw new ResticBackupError('snapshot_incomplete');
      case 10: throw new ResticBackupError('repository_not_initialized');
      case 11: throw new ResticBackupError('repository_locked');
      case 12: throw new ResticBackupError('repository_credentials_invalid');
      default: throw new ResticBackupError('repository_unavailable');
    }
  }
}

async function listSnapshots(repo: ResticRepository, tag: string, signal: AbortSignal): Promise<Snapshot[]> {
  const value: unknown = JSON.parse(await restic(repo, ['snapshots', '--json', '--host', host, '--tag', tag], signal));
  if (value === null) return [];
  if (!Array.isArray(value) || value.some(snapshot => !snapshotIdPattern.test(snapshot?.id) || !Array.isArray(snapshot.paths))) {
    throw new ResticBackupError('snapshot_verification_failed');
  }
  return value as Snapshot[];
}

function manifestPath(snapshot: Snapshot) {
  const [root] = snapshot.paths;
  if (snapshot.paths.length !== 1 || !root.startsWith('/') || path.posix.normalize(root) !== root) {
    throw new ResticBackupError('snapshot_verification_failed');
  }
  return path.posix.join(root, 'manifest.json');
}

export async function recoverResticSnapshot(repo: ResticRepository, id: string, signal: AbortSignal) {
  const snapshots = await listSnapshots(repo, `${verifiedTag},${runTag(id)}`, signal);
  if (snapshots.length === 0) return null;
  if (snapshots.length !== 1) throw new ResticBackupError('snapshot_verification_failed');
  const manifest = JSON.parse(await restic(repo, ['dump', snapshots[0].id, manifestPath(snapshots[0])], signal));
  if (manifest.runId !== id || !Number.isInteger(manifest.knownGaps) || manifest.knownGaps < 0) throw new ResticBackupError('snapshot_verification_failed');
  return { id: snapshots[0].id, knownGaps: manifest.knownGaps as number };
}

export async function uploadResticSnapshot(repo: ResticRepository, id: string, directory: string, manifest: string, signal: AbortSignal) {
  const output = await restic(repo, [
    'backup', '--json', '--quiet', '--host', host, '--tag', pendingTag, '--tag', runTag(id), directory,
  ], signal);
  const summary = output.trim().split('\n').map(line => JSON.parse(line)).find(entry => entry.message_type === 'summary');
  const snapshotId: unknown = summary?.snapshot_id;
  if (typeof snapshotId !== 'string' || !/^[a-f0-9]{8,64}$/.test(snapshotId)) throw new ResticBackupError('snapshot_verification_failed');
  const snapshots = await listSnapshots(repo, `${pendingTag},${runTag(id)}`, signal);
  const matches = snapshots.filter(snapshot => snapshot.id.startsWith(snapshotId));
  if (matches.length !== 1) throw new ResticBackupError('snapshot_verification_failed');
  const verification = await mkdtemp(path.join(directory, '.restic-verify-'));
  try {
    await restic(repo, ['--no-cache', 'restore', matches[0].id, '--target', verification, '--verify', '--quiet'], signal);
    if (await readFile(path.join(verification, manifestPath(matches[0])), 'utf8') !== manifest) {
      throw new ResticBackupError('snapshot_verification_failed');
    }
  } finally {
    await rm(verification, { recursive: true, force: true });
  }
  await restic(repo, ['tag', '--remove', pendingTag, '--add', verifiedTag, matches[0].id], signal);
  const verified = await recoverResticSnapshot(repo, id, signal);
  if (!verified) throw new ResticBackupError('snapshot_verification_failed');
  return verified;
}

export async function maintainResticRepository(repo: ResticRepository, settings: ResticBackupSettings, prune: boolean, signal: AbortSignal) {
  // Group by the logical host rather than the unique local staging directory of each run.
  await restic(repo, ['forget', '--host', host, '--tag', verifiedTag, '--group-by', 'host',
    '--keep-within', `${settings.retentionDays}d`, '--keep-last', String(settings.minimumSnapshots)], signal);
  if (!prune) return;
  await restic(repo, ['check'], signal);
  const cutoff = Date.now() - settings.retentionDays * 86_400_000;
  const expired = (await listSnapshots(repo, pendingTag, signal)).filter(snapshot => Date.parse(snapshot.time) < cutoff);
  for (let start = 0; start < expired.length; start += 100) {
    await restic(repo, ['forget', ...expired.slice(start, start + 100).map(snapshot => snapshot.id)], signal);
  }
  await restic(repo, ['prune'], signal);
  await restic(repo, ['check'], signal);
}
