// 後台首頁「有沒有事要處理」的判斷。
import assert from 'node:assert/strict';
import test from 'node:test';
import type { KeyStatus, Login, Schedule } from '../../components/features/admin/data.ts';
import { attention, CLOCK_LIMIT, failedLogins, lastBackupAt, type Snapshot } from '../../components/features/admin/overview/attention.ts';

const NOW = Date.parse('2026-12-25T04:00:00Z'), HOUR = 3_600_000, DAY = 24 * HOUR;
const run = (status: 'success' | 'failed' | 'running', hoursAgo: number) => ({ id: 'r', source: 'scheduled' as const, status, requestedAt: NOW - hoursAgo * HOUR, startedAt: null, finishedAt: status === 'running' ? null : NOW - hoursAgo * HOUR, snapshotId: null, knownGaps: 0, errorCode: null, maintenanceError: false });
const restic = (extra: object = {}) => ({ configured: true, settings: { enabled: true, intervalHours: 6 as const, retentionDays: 14, minimumSnapshots: 8 }, nextRunAt: null, lastRun: run('success', 3), lastSuccess: run('success', 3), secretsSealed: true, ...extra });
const audit = (daysAgo?: number) => ({ data: daysAgo === undefined ? [] : [{ id: 'a', user_id: '', role: '', action: 'download_backup', ip_address: '', user_agent: '', timestamp: new Date(NOW - daysAgo * DAY).toISOString(), result: 'success', metadata: {} }], total: 0, page: 1, totalPages: 1 });
const keys = (extra: Partial<KeyStatus> = {}): KeyStatus => ({ keyringEnabled: true, keyringErrorCode: '', expectedInstanceCount: 1, backupConfirmedAt: 1, freshInstanceCount: 1, instances: [], schedules: [], activeKeys: [], rotations: [], readiness: [], ...extra });
const fine: Snapshot = {
  settings: { publicRegistration: false, invitedRegistration: 'admin', allowedRegistrationEmails: [], adminIpAllowlist: [], transactionPhotoStorage: null, transactionPhotoMaxBytes: null, stockAutoUpdateEnabled: true, stockAutoUpdateIntervalMin: 10, stockAutoUpdateLastRun: NOW, stockAutoUpdateLastSummary: '2026-12-24T05:30:00Z 排程：更新 3/3 檔（3 筆持股）' },
  email: { primary: 'smtp', fallback: '', configured: { smtp: true, resend: false } }, push: { enabled: true }, time: { realNow: NOW, offsetMs: 0, timezone: 'UTC', uptimeSeconds: 9, clockGap: 120, slack: 80 },
  logins: [], keys: keys(), certs: { originCert: null, originKeyExists: false, originCa: null }, schedules: [], mega: { configured: true, bucket: 'b' }, restic: restic(), lastBackup: audit(),
};
const ids = (change: Partial<Snapshot>) => attention({ ...fine, ...change }, NOW).map((item) => item.id);

test('沒有事的時候什麼都不列', () => assert.deepEqual(ids({}), []));

test('還沒讀到的部分不會被當成有事，也不會讓判斷壞掉', () => {
  const empty = Object.fromEntries(Object.keys(fine).map((name) => [name, null])) as unknown as Snapshot;
  assert.deepEqual(attention(empty, NOW), []);
});

test('備份：失敗、停了、從來沒有、太久沒做，各講各的', () => {
  assert.deepEqual(ids({ restic: restic({ lastRun: run('failed', 1) }) }), ['backupFailed']);
  assert.deepEqual(ids({ restic: restic({ lastRun: run('success', 40), lastSuccess: run('success', 40) }) }), ['backupStale']);
  assert.deepEqual(ids({ restic: restic({ lastRun: null, lastSuccess: null }) }), ['backupNone']);
  assert.deepEqual(ids({ restic: restic({ lastRun: run('running', 0), lastSuccess: null }) }), [], '第一次正在備份，不用提醒');
  const off = restic({ configured: false, lastRun: null, lastSuccess: null });
  assert.deepEqual(ids({ restic: off, mega: { configured: false, bucket: '' } }), ['backupUnset']);
  assert.deepEqual(ids({ restic: off, lastBackup: audit(29) }), []);
  assert.deepEqual(ids({ restic: off, lastBackup: audit(41) }), ['backupOld']);
  assert.equal(lastBackupAt({ restic: restic(), lastBackup: audit(0) }), NOW, '取自動與手動裡比較新的');
});

test('一般管理員讀不到自動備份，不能說沒有備份過', () => assert.deepEqual(ids({ restic: null }), []));

test('報表寄不出去比單純沒設定寄信嚴重', () => {
  const none = { primary: '', fallback: '', configured: { smtp: false, resend: false } };
  const schedule: Schedule = { id: 's', userId: 'u', freq: 'daily', hour: 9, weekday: 1, dayOfMonth: 1, enabled: true, notifyEmail: true, lastRun: 0, lastSummary: '' };
  assert.deepEqual(ids({ email: none }), ['mailUnset']);
  assert.deepEqual(attention({ ...fine, email: none, schedules: [schedule] }, NOW).map(({ id, tone }) => [id, tone]), [['mailNeeded', 'bad']]);
  assert.deepEqual(ids({ email: none, schedules: [{ ...schedule, enabled: false }] }), ['mailUnset']);
  assert.deepEqual(ids({ email: { ...none, fallback: 'resend' } }), [], '只有備援也寄得出去');
  assert.deepEqual(ids({ schedules: [{ ...schedule, lastSummary: '2026-12-20T13:30:00Z 使用者操作：Email 寄送失敗 | 錯誤：timeout' }] }), ['reportsFailed']);
});

test('時間：網路慢造成的誤差不算，伺服器自己量過的偏差要算', () => {
  const time = fine.time!;
  assert.deepEqual(ids({ time: { ...time, clockGap: CLOCK_LIMIT + 50, slack: 100 } }), []);
  assert.deepEqual(ids({ time: { ...time, clockGap: 180_000 } }), ['clockAhead']);
  assert.deepEqual(ids({ time: { ...time, clockGap: -180_000 } }), ['clockBehind']);
  assert.deepEqual(ids({ time: { ...time, offsetMs: -9000 } }), ['clockOffset']);
});

test('金鑰：出錯、停在一半、正在進行分得開，管理員自己暫停的排程不算有事', () => {
  const schedule = { purpose: 'jwt' as const, enabled: true, paused: true, intervalDays: 90, nextRunAt: 0, lastCompletedAt: 0, lastErrorCode: 'ADMIN_PAUSED', lastErrorAt: 0 };
  const rotation = { id: 'r', purpose: 'jwt' as const, status: 'running', scanned: 0, reencrypted: 0, updatedAt: 0, lastErrorCode: '' };
  assert.deepEqual(ids({ keys: keys({ schedules: [schedule] }) }), []);
  assert.deepEqual(ids({ keys: keys({ schedules: [schedule], rotations: [{ ...rotation, status: 'paused' }] }) }), ['keysPaused']);
  assert.deepEqual(attention({ ...fine, keys: keys({ rotations: [rotation] }) }, NOW).map(({ tone }) => tone), ['busy']);
  assert.deepEqual(ids({ keys: keys({ rotations: [{ ...rotation, status: 'paused', lastErrorCode: 'ROTATION_BATCH_FAILED' }] }) }), ['keysFailed']);
  assert.deepEqual(ids({ keys: keys({ rotations: [{ ...rotation, status: 'completed' }] }) }), []);
  assert.deepEqual(ids({ keys: keys({ keyringEnabled: false, keyringErrorCode: 'KEYRING_CHECK_FAILED' }) }), ['keysBroken']);
  assert.deepEqual(ids({ keys: keys({ keyringEnabled: false }) }), [], '沒有啟用是正常的選擇');
});

test('憑證快到期、過期、讀不懂', () => {
  const certs = (validTo?: string, error?: string) => ({ certs: { originCert: { validTo, error }, originKeyExists: true, originCa: null } });
  assert.deepEqual(ids(certs('Mar 25 00:00:00 2027 GMT')), []);
  assert.deepEqual(ids(certs('Jan  5 00:00:00 2027 GMT')), ['certSoon']);
  assert.deepEqual(ids(certs('Dec 20 00:00:00 2026 GMT')), ['certExpired']);
  assert.deepEqual(ids(certs(undefined, '憑證格式錯誤')), ['certBroken']);
});

test('登入失敗只算過去一天，並找出最多的來源', () => {
  const log = (hoursAgo: number, ipAddress: string, isSuccess = false): Login => ({ id: `${hoursAgo}`, loginAt: NOW - hoursAgo * HOUR, ipAddress, country: '', loginMethod: '', device: '', userAgent: '', isSuccess });
  const logins = [log(1, 'a'), log(2, 'b'), log(3, 'b'), log(4, 'b'), log(5, 'a', true), log(30, 'a'), log(31, 'a')];
  assert.deepEqual(failedLogins(logins, NOW), { count: 4, ip: 'b', most: 3 });
  assert.deepEqual(ids({ logins }), []);
  assert.deepEqual(ids({ logins: [...logins, log(6, 'c')] }), ['loginsFailed']);
});

test('嚴重的排前面，還沒設定的在後面', () => {
  assert.deepEqual(ids({ push: { enabled: false }, restic: restic({ lastRun: run('failed', 1) }), time: { ...fine.time!, offsetMs: 9000 } }), ['backupFailed', 'clockOffset', 'pushUnset']);
});
