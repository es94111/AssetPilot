import { nodeRunsJob } from './goJobs';
import { randomUUID } from 'node:crypto';
import { mkdir, rm } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { Client } from 'pg';
import { DATABASE_RESTORE_LOCK } from './databaseBackups';
import { getDB, queryAll, queryOne } from './db';
import { buildPgMaintenanceConfig, isSupabaseTransactionPooler } from './postgresConnection';
import { captureResticBackup } from './resticBackupCapture';
import { resticBackupWindow, type ResticBackupSettings, type ResticBackupStatus, type ResticRunSummary } from './resticBackupPolicy';
import {
  applyResticRetention, discardInterruptedResticSnapshots, getResticRepository, pruneResticRepository, recoverResticSnapshot, ResticBackupError,
  uploadResticSnapshot, type ResticRepository, type ResticRunRecord,
} from './resticBackupRepository';

const backupLock = 'assetpilot:restic-backup';
const week = 7 * 86_400_000;
const tickInterval = 30_000;

interface SettingsRow {
  enabled: boolean;
  interval_hours: ResticBackupSettings['intervalHours'];
  retention_days: number;
  minimum_snapshots: number;
  schedule_started_at: string;
  last_pruned_at: string;
}

interface RunRow {
  id: string;
  source: ResticRunSummary['source'];
  status: ResticRunSummary['status'];
  requested_at: string;
  started_at: string | null;
  finished_at: string | null;
  snapshot_id: string | null;
  known_gaps: number;
  error_code: string | null;
  maintenance_error: boolean;
}

function settingsRow() {
  return queryOne('SELECT * FROM restic_backup_settings WHERE id = 1') as unknown as SettingsRow;
}

function update(sql: string, parameters: Array<string | number | null>) {
  getDB().run(sql, parameters);
}

function publicSettings(row: SettingsRow): ResticBackupSettings {
  return {
    enabled: row.enabled, intervalHours: row.interval_hours,
    retentionDays: row.retention_days, minimumSnapshots: row.minimum_snapshots,
  };
}

function publicRun(row: RunRow | null): ResticRunSummary | null {
  if (!row) return null;
  return {
    id: row.id, source: row.source, status: row.status,
    requestedAt: Number(row.requested_at), startedAt: row.started_at === null ? null : Number(row.started_at),
    finishedAt: row.finished_at === null ? null : Number(row.finished_at), snapshotId: row.snapshot_id,
    knownGaps: row.known_gaps, errorCode: row.error_code, maintenanceError: row.maintenance_error,
  };
}

export function getResticBackupStatus(): ResticBackupStatus {
  const settings = publicSettings(settingsRow());
  const configured = Boolean(getResticRepository());
  const lastRun = queryOne('SELECT * FROM restic_backup_runs ORDER BY COALESCE(finished_at, started_at, requested_at) DESC, id DESC LIMIT 1') as unknown as RunRow | null;
  const lastSuccess = queryOne("SELECT * FROM restic_backup_runs WHERE status = 'success' ORDER BY finished_at DESC, id DESC LIMIT 1") as unknown as RunRow | null;
  return {
    configured, settings, nextRunAt: configured && settings.enabled ? resticBackupWindow(Date.now(), settings.intervalHours).next : null,
    lastRun: publicRun(lastRun), lastSuccess: publicRun(lastSuccess),
  };
}

export function saveResticBackupSettings(settings: ResticBackupSettings) {
  if (settings.enabled) requireResticConfiguration();
  const enabled = Number(settings.enabled);
  update(`UPDATE restic_backup_settings SET
    schedule_started_at = CASE WHEN enabled <> ? OR interval_hours <> ? THEN ? ELSE schedule_started_at END,
    enabled = ?, interval_hours = ?, retention_days = ?, minimum_snapshots = ? WHERE id = 1`,
  [enabled, settings.intervalHours, Date.now(), enabled, settings.intervalHours, settings.retentionDays, settings.minimumSnapshots]);
}

function activeRun() {
  return queryOne("SELECT * FROM restic_backup_runs WHERE status IN ('queued', 'running')") as unknown as RunRow | null;
}

function enqueue(source: ResticRunSummary['source'], scheduledFor: number | null, requestedAt: number) {
  return queryOne(`INSERT INTO restic_backup_runs (id, source, scheduled_for, status, requested_at)
    VALUES (?, ?, ?, 'queued', ?) ON CONFLICT DO NOTHING RETURNING id`, [randomUUID(), source, scheduledFor, requestedAt])?.id as string | undefined;
}

function createMaintenanceClient() {
  const config = buildPgMaintenanceConfig();
  if (!config.connectionString) throw new ResticBackupError('database_session_required');
  const client = new Client({ ...config, connectionTimeoutMillis: 5000, application_name: 'assetpilot-restic-scheduler' });
  if (isSupabaseTransactionPooler(client.host, client.port)) throw new ResticBackupError('database_session_required');
  return { client, url: config.connectionString };
}

function requireResticConfiguration() {
  if (!getResticRepository()) throw new ResticBackupError('repository_not_configured');
  createMaintenanceClient();
}

export function requestResticBackup() {
  requireResticConfiguration();
  const id = enqueue('manual', null, Date.now());
  if (!id) throw new ResticBackupError('backup_in_progress');
  wakeResticBackupScheduler();
  return id;
}

function pendingSlot(settings: SettingsRow, now: number) {
  if (!settings.enabled) return null;
  const { current } = resticBackupWindow(now, settings.interval_hours);
  if (current < Number(settings.schedule_started_at)) return null;
  return queryOne('SELECT id FROM restic_backup_runs WHERE scheduled_for = ?', [current]) ? null : current;
}

async function tryLock(client: Client, name: string) {
  const lock = await client.query<{ locked: boolean }>('SELECT pg_try_advisory_lock(hashtextextended($1, 0)) AS locked', [name]);
  return lock.rows[0].locked;
}

function markFailed(id: string, error: unknown) {
  const code = error instanceof ResticBackupError ? error.code : 'backup_failed';
  update("UPDATE restic_backup_runs SET status = 'failed', finished_at = ?, error_code = ? WHERE id = ?", [Date.now(), code, id]);
  console.warn(JSON.stringify({ event: 'restic_backup_failed', runId: id, code }));
}

function nextJob(now: number) {
  const slot = pendingSlot(settingsRow(), now);
  if (slot !== null) enqueue('scheduled', slot, now);
  return activeRun();
}

function recordMaintenanceConnectionFailure(now: number) {
  const db = getDB();
  db.run('BEGIN');
  try {
    // A transaction lock also works through the runtime transaction pooler.
    const lock = queryOne(`SELECT pg_try_advisory_xact_lock(hashtextextended(?, 0))
      AND pg_try_advisory_xact_lock(hashtextextended(?, 0)) AS locked`, [backupLock, DATABASE_RESTORE_LOCK]);
    const job = lock?.locked ? nextJob(now) : null;
    if (job) markFailed(job.id, new ResticBackupError('database_connection_failed'));
    db.run('COMMIT');
    return job;
  } catch (error) {
    db.run('ROLLBACK');
    throw error;
  }
}

function recordedRunResults(runIds: string[]) {
  const results = new Map<string, ResticRunRecord>();
  if (runIds.length === 0) return results;
  const rows = queryAll(`SELECT id, status, snapshot_id FROM restic_backup_runs WHERE status IN ('success', 'failed')
    AND id IN (SELECT jsonb_array_elements_text(?::jsonb))`, [JSON.stringify(runIds)]);
  for (const row of rows) {
    if (row.status === 'success' || row.status === 'failed') {
      results.set(String(row.id), { status: row.status, snapshotId: typeof row.snapshot_id === 'string' ? row.snapshot_id : null });
    }
  }
  return results;
}

async function createSnapshot(repo: ResticRepository, job: RunRow, client: Client, url: string, signal: AbortSignal) {
  const recovered = await recoverResticSnapshot(repo, job.id, signal);
  if (!/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/.test(job.id)) throw new ResticBackupError('backup_failed');
  const stage = path.join(os.tmpdir(), `assetpilot-restic-${job.id}`);
  // This run holds the distributed lock, so it can discard only its own interrupted capture.
  await rm(stage, { recursive: true, force: true });
  if (recovered) return recovered;
  if (job.status === 'running') await discardInterruptedResticSnapshots(repo, job.id, signal);
  await mkdir(stage, { mode: 0o700 });
  try {
    const { manifest } = await captureResticBackup(client, url, stage, job.id, signal);
    return await uploadResticSnapshot(repo, job.id, stage, manifest, signal);
  } finally {
    await rm(stage, { recursive: true, force: true }).catch(() => {
      console.warn('[restic-backup] staging_cleanup_failed');
    });
  }
}

async function maintainAfterRun(repo: ResticRepository, job: RunRow, signal: AbortSignal, succeeded: boolean) {
  try {
    const row = settingsRow();
    if (succeeded) await applyResticRetention(repo, publicSettings(row), signal, recordedRunResults);
    if (Date.now() - Number(row.last_pruned_at) >= week) {
      await pruneResticRepository(repo, row.retention_days, signal);
      update('UPDATE restic_backup_settings SET last_pruned_at = ? WHERE id = 1', [Date.now()]);
    }
  } catch {
    if (signal.aborted) return;
    update('UPDATE restic_backup_runs SET maintenance_error = TRUE WHERE id = ?', [job.id]);
    console.warn(JSON.stringify({ event: 'restic_maintenance_failed', runId: job.id }));
  }
}

async function executeBackup(repo: ResticRepository, job: RunRow, client: Client, url: string, signal: AbortSignal) {
  update("UPDATE restic_backup_runs SET status = 'running', started_at = COALESCE(started_at, ?) WHERE id = ?", [Date.now(), job.id]);
  let snapshot: { id: string; knownGaps: number };
  try {
    snapshot = await createSnapshot(repo, job, client, url, signal);
  } catch (error) {
    // A lost lock or process shutdown leaves the run recoverable by the next replica.
    if (!signal.aborted) {
      markFailed(job.id, error);
      await maintainAfterRun(repo, job, signal, false);
    }
    return;
  }
  signal.throwIfAborted();
  const recorded = queryOne(`UPDATE restic_backup_runs SET status = 'success', finished_at = ?, snapshot_id = ?, known_gaps = ?
    WHERE id = ? AND status = 'running' RETURNING id`, [Date.now(), snapshot.id, snapshot.knownGaps, job.id]);
  if (!recorded) {
    console.warn(JSON.stringify({ event: 'restic_backup_record_missing', runId: job.id, snapshotId: snapshot.id }));
    return;
  }
  console.info(JSON.stringify({ event: 'restic_backup_succeeded', runId: job.id, snapshotId: snapshot.id, knownGaps: snapshot.knownGaps }));
  await maintainAfterRun(repo, job, signal, true);
}

export async function runResticBackupTick(repo = getResticRepository(), now = Date.now(), controller = new AbortController()) {
  if (!repo || controller.signal.aborted || (!activeRun() && pendingSlot(settingsRow(), now) === null)) return;
  let maintenance: ReturnType<typeof createMaintenanceClient> | undefined;
  try {
    maintenance = createMaintenanceClient();
    maintenance.client.on('error', () => controller.abort());
    await maintenance.client.connect();
  } catch {
    await maintenance?.client.end().catch(() => undefined);
    if (!controller.signal.aborted) {
      const failed = recordMaintenanceConnectionFailure(now);
      // Restic serializes repository maintenance while the source's session connection is down.
      // This path only prunes unreferenced data and expired pending snapshots.
      if (failed) await maintainAfterRun(repo, failed, controller.signal, false);
    }
    return;
  }
  const { client, url } = maintenance;
  try {
    if (controller.signal.aborted) return;
    if (!await tryLock(client, backupLock)) return;
    // Imports can replace the run table, so hold the restore lock until the outcome is recorded.
    if (!await tryLock(client, DATABASE_RESTORE_LOCK)) return;
    const job = nextJob(now);
    if (job) await executeBackup(repo, job, client, url, controller.signal);
  } finally {
    await client.end().catch(() => undefined);
  }
}

let schedulerStarted = false;
let stopping = false;
let activeController: AbortController | undefined;

function wakeResticBackupScheduler() {
  if (!schedulerStarted || stopping || activeController) return;
  const controller = new AbortController();
  activeController = controller;
  void runResticBackupTick(undefined, Date.now(), controller)
    .catch(() => console.warn('[restic-backup] scheduler_tick_failed'))
    .finally(() => { activeController = undefined; });
}

export function startResticBackupScheduler() {
  if (!nodeRunsJob('restic')) return;
  if (schedulerStarted || !getResticRepository()) return;
  schedulerStarted = true;
  const timer = setInterval(wakeResticBackupScheduler, tickInterval);
  timer.unref();
  const stop = () => {
    stopping = true;
    clearInterval(timer);
    activeController?.abort();
  };
  process.prependOnceListener('SIGTERM', stop);
  process.prependOnceListener('SIGINT', stop);
  wakeResticBackupScheduler();
}
