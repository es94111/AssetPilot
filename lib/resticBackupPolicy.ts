export const RESTIC_BACKUP_INTERVALS = [1, 2, 3, 4, 6, 8, 12, 24] as const;
export type ResticBackupInterval = (typeof RESTIC_BACKUP_INTERVALS)[number];

export interface ResticBackupSettings {
  enabled: boolean;
  intervalHours: ResticBackupInterval;
  retentionDays: number;
  minimumSnapshots: number;
}

export const DEFAULT_RESTIC_BACKUP_SETTINGS: ResticBackupSettings = {
  enabled: false,
  intervalHours: 6,
  retentionDays: 14,
  minimumSnapshots: 8,
};

export type ResticRunStatus = 'queued' | 'running' | 'success' | 'failed';

export interface ResticRunSummary {
  id: string;
  source: 'manual' | 'scheduled';
  status: ResticRunStatus;
  requestedAt: number;
  startedAt: number | null;
  finishedAt: number | null;
  snapshotId: string | null;
  knownGaps: number;
  errorCode: string | null;
  maintenanceError: boolean;
}

export interface ResticBackupStatus {
  configured: boolean;
  settings: ResticBackupSettings;
  nextRunAt: number | null;
  lastRun: ResticRunSummary | null;
  lastSuccess: ResticRunSummary | null;
  /** 之後的備份會用備份公鑰替密鑰上鎖。以前的快照不會改變。 */
  secretsSealed: boolean;
}

export function parseResticBackupSettings(input: unknown): ResticBackupSettings | null {
  if (input === null || typeof input !== 'object') return null;
  const { enabled, intervalHours, retentionDays, minimumSnapshots } = input as Partial<ResticBackupSettings>;
  if (typeof enabled !== 'boolean' || intervalHours === undefined || !RESTIC_BACKUP_INTERVALS.includes(intervalHours)) return null;
  if (typeof retentionDays !== 'number' || !Number.isInteger(retentionDays) || retentionDays < 1 || retentionDays > 3650) return null;
  if (typeof minimumSnapshots !== 'number' || !Number.isInteger(minimumSnapshots) || minimumSnapshots < 8 || minimumSnapshots > 10000) return null;
  return { enabled, intervalHours, retentionDays, minimumSnapshots };
}

const HOUR = 60 * 60_000;
const TAIPEI_UTC_OFFSET = 8 * HOUR;

export function resticBackupWindow(now: number, intervalHours: ResticBackupInterval) {
  // Intervals divide 24, so the same hours recur from midnight in Asia/Taipei.
  const interval = intervalHours * HOUR;
  const current = Math.floor((now + TAIPEI_UTC_OFFSET) / interval) * interval - TAIPEI_UTC_OFFSET;
  return { current, next: current + interval };
}
