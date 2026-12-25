import type { ResticBackupStatus } from '@/lib/resticBackupPolicy';
import {
  activeRotation, PURPOSES, summaryFailed, type AuditPage, type Certs, type EmailProviders, type KeyStatus, type Login, type MegaStatus, type PushKey,
  type Schedule, type ServerTime, type Settings,
} from '../data';
import { toMs } from '../clock';

/** 讀到的內容。null 是還沒讀到或讀取失敗，failed 分得出是哪一種。 */
export interface Snapshot {
  settings: Settings | null;
  email: EmailProviders | null;
  push: PushKey | null;
  /** clockGap 是伺服器時間減這台裝置的時間（毫秒），slack 是網路來回造成的誤差。 */
  time: (ServerTime & { clockGap: number; slack: number }) | null;
  logins: Login[] | null;
  keys: KeyStatus | null;
  certs: Certs | null;
  schedules: Schedule[] | null;
  mega: MegaStatus | null;
  /** 只有超級管理員讀得到。 */
  restic: ResticBackupStatus | null;
  lastBackup: AuditPage | null;
}
export type Part = keyof Snapshot;
/** setup 是還沒設定的服務，busy 是正在進行、不用處理的事。 */
export type Tone = 'bad' | 'warn' | 'setup' | 'busy';
export interface Attention { id: string; tone: Tone; section: string; vars?: Record<string, string | number>; /** 要換成時間文字的那一個變數。 */ at?: number }

export const CLOCK_LIMIT = 60_000;
export const OFFSET_LIMIT = 5_000;
export const FAILED_LOGINS = 5;
export const MANUAL_BACKUP_DAYS = 30;
export const CERT_DAYS = 30;
const HOUR = 3_600_000, DAY = 24 * HOUR;
const ORDER: Tone[] = ['bad', 'warn', 'setup', 'busy'];

/** 過去一天的登入失敗，以及失敗最多的來源位址。 */
export function failedLogins(logins: readonly Login[], now: number) {
  const recent = logins.filter((login) => login.isSuccess === false && now - login.loginAt < DAY);
  const counts = new Map<string, number>();
  for (const { ipAddress } of recent) counts.set(ipAddress, (counts.get(ipAddress) ?? 0) + 1);
  const [ip = '', most = 0] = [...counts].sort((a, b) => b[1] - a[1])[0] ?? [];
  return { count: recent.length, ip, most };
}

/** 最近一次確定做完的整站備份，包含自動備份和自己下載、上傳的。沒有紀錄時是 0。 */
export const lastBackupAt = ({ restic, lastBackup }: Pick<Snapshot, 'restic' | 'lastBackup'>) =>
  Math.max(restic?.lastSuccess?.finishedAt ?? 0, toMs(lastBackup?.data[0]?.timestamp));

function backup(all: Snapshot, now: number): Attention[] {
  const { restic, mega, lastBackup } = all;
  const section = 'backup', out: Attention[] = [];
  if (restic?.lastRun?.status === 'failed') out.push({ id: 'backupFailed', tone: 'bad', section, at: restic.lastRun.finishedAt ?? restic.lastRun.requestedAt });
  if (!lastBackup) return out;
  const at = lastBackupAt(all);
  // 一般管理員看不到自動備份的狀態，沒有手動紀錄時不能說沒有備份過。
  if (!restic) return out;
  if (restic.configured && restic.settings.enabled) {
    // 沒有失敗，卻超過三輪都沒有新的快照，多半是伺服器停過或排程沒有跑。
    const limit = Math.max(restic.settings.intervalHours * 3, 26) * HOUR;
    if (at && now - at > limit && !out.length) out.push({ id: 'backupStale', tone: 'warn', section, at });
    if (!at && !out.length && restic.lastRun?.status !== 'queued' && restic.lastRun?.status !== 'running') out.push({ id: 'backupNone', tone: 'warn', section });
    return out;
  }
  if (!at) out.push({ id: restic.configured || mega?.configured ? 'backupNone' : 'backupUnset', tone: 'warn', section });
  else if (now - at > MANUAL_BACKUP_DAYS * DAY) out.push({ id: 'backupOld', tone: 'warn', section, at, vars: { days: Math.floor((now - at) / DAY) } });
  return out;
}

function keys({ keys: status }: Snapshot): Attention[] {
  if (!status) return [];
  if (status.keyringErrorCode) return [{ id: 'keysBroken', tone: 'bad', section: 'keys' }];
  return PURPOSES.flatMap((purpose): Attention[] => {
    const rotation = activeRotation(status, purpose);
    const schedule = status.schedules.find((item) => item.purpose === purpose);
    // 管理員自己暫停、而且沒有做到一半的，不算有事。
    const failure = [rotation?.lastErrorCode, schedule?.lastErrorCode].find((code) => code && code !== 'ADMIN_PAUSED');
    if (failure) return [{ id: 'keysFailed', tone: 'bad', section: 'keys', vars: { purpose } }];
    if (rotation?.status === 'paused') return [{ id: 'keysPaused', tone: 'warn', section: 'keys', vars: { purpose } }];
    return rotation ? [{ id: 'keysRunning', tone: 'busy', section: 'keys', vars: { purpose } }] : [];
  });
}

function certs({ certs: all }: Snapshot, now: number): Attention[] {
  if (!all) return [];
  return (['originCert', 'originCa'] as const).flatMap((name): Attention[] => {
    const cert = all[name];
    if (!cert) return [];
    if (cert.error) return [{ id: 'certBroken', tone: 'bad', section: 'certs' }];
    const until = toMs(cert.validTo);
    if (!until || until - now > CERT_DAYS * DAY) return [];
    return [until <= now ? { id: 'certExpired', tone: 'bad', section: 'certs', at: until } : { id: 'certSoon', tone: 'warn', section: 'certs', at: until }];
  });
}

/** 有哪些事要處理，嚴重的在前面。只看讀到的部分，沒讀到的由畫面另外說明，不能當成沒事。 */
export function attention(all: Snapshot, now: number): Attention[] {
  const { time, email, push, logins, schedules, settings } = all;
  const out = [...backup(all, now), ...keys(all), ...certs(all, now)];
  if (time) {
    if (Math.abs(time.clockGap) - time.slack > CLOCK_LIMIT) out.push({ id: time.clockGap > 0 ? 'clockAhead' : 'clockBehind', tone: 'warn', section: 'time', vars: { gap: Math.abs(time.clockGap) } });
    else if (Math.abs(time.offsetMs) >= OFFSET_LIMIT) out.push({ id: 'clockOffset', tone: 'warn', section: 'time', vars: { gap: Math.abs(time.offsetMs) } });
  }
  const mail = !!(email?.primary || email?.fallback);
  const sending = schedules?.filter((item) => item.enabled && item.notifyEmail) ?? [];
  if (email && !mail) out.push(sending.length ? { id: 'mailNeeded', tone: 'bad', section: 'email', vars: { count: sending.length } } : { id: 'mailUnset', tone: 'setup', section: 'email' });
  const failing = sending.filter((item) => summaryFailed(item.lastSummary));
  if (failing.length && mail) out.push({ id: 'reportsFailed', tone: 'warn', section: 'reports', vars: { count: failing.length } });
  if (push && !push.enabled) out.push({ id: 'pushUnset', tone: 'setup', section: 'push' });
  if (settings?.stockAutoUpdateEnabled && /更新失敗/.test(settings.stockAutoUpdateLastSummary)) out.push({ id: 'stocksFailed', tone: 'warn', section: 'stocks', at: settings.stockAutoUpdateLastRun });
  if (logins) {
    const { count, ip, most } = failedLogins(logins, now);
    if (count >= FAILED_LOGINS) out.push({ id: 'loginsFailed', tone: 'warn', section: 'logins', vars: { count, ip, most } });
  }
  return out.sort((a, b) => ORDER.indexOf(a.tone) - ORDER.indexOf(b.tone));
}
