// 後台各區的規則：名單、紀錄的篩選與匯出、金鑰輪替的設定與進度。
import assert from 'node:assert/strict';
import test from 'node:test';
import { dayStart, toMs } from '../../components/features/admin/clock.ts';
import type { KeyStatus, Login } from '../../components/features/admin/data.ts';
import { canDelete, filterLogins, loginsCsv, NO_FILTER } from '../../components/features/admin/people/loginRows.ts';
import { locksOut, parseList, wrongEmails, wrongIps } from '../../components/features/admin/people/registration.ts';
import { auditDetails, auditUrl, metaKey, NO_FILTER as ALL } from '../../components/features/admin/security/auditRows.ts';
import { keyBody, keyForm, needsBackup, newlyOn, stepOf, wrongDays, wrongInstances } from '../../components/features/admin/security/keyPlan.ts';
import { summaryBody } from '../../components/features/admin/service/summary.ts';

test('名單接受換行、逗號、分號和空白，重複的只留一個', () => {
  assert.deepEqual(parseList(' A@b.com\nc@d.com, *@e.com;a@b.com '), ['a@b.com', 'c@d.com', '*@e.com']);
  assert.deepEqual(wrongEmails(['a@b.com', '*@e.com', 'abc', '*@', '@x.com']), ['abc', '*@', '@x.com']);
  assert.deepEqual(wrongIps(['203.0.113.5', '2001:db8::1', '203.0.113.0/24', '300.1.1.1', 'office']), ['203.0.113.0/24', '300.1.1.1', 'office']);
});

test('存好會不會把自己關在外面：名單空的不限制，查不到自己的位址當成會', () => {
  assert.equal(locksOut([], ''), false);
  assert.equal(locksOut(['203.0.113.5'], '203.0.113.5'), false);
  assert.equal(locksOut(['2001:db8::1'], '2001:DB8::1'), false);
  assert.equal(locksOut(['203.0.113.5'], '198.51.100.7'), true);
  assert.equal(locksOut(['203.0.113.5'], ''), true);
});

const login = (id: string, at: string, extra: Partial<Login> = {}): Login => ({ id, loginAt: Date.parse(at), ipAddress: '1.1.1.1', country: 'TW', loginMethod: 'google', device: 'Chrome', userAgent: '', email: 'a@b.com', displayName: '王', isSuccess: true, ...extra });

test('登入紀錄的日期用帳本時區的整天，不是電腦的時區', () => {
  const logs = [login('1', '2026-12-23T15:59:00Z'), login('2', '2026-12-23T16:00:00Z'), login('3', '2026-12-24T15:59:59Z', { isSuccess: false }), login('4', '2026-12-24T16:00:00Z')];
  const ids = (filter: object) => filterLogins(logs, { ...NO_FILTER, ...filter }, 'Asia/Taipei').map((log) => log.id);
  assert.deepEqual(ids({ from: '2026-12-24', to: '2026-12-24' }), ['2', '3']);
  assert.deepEqual(ids({ from: '2026-12-24', failed: true }), ['3']);
  assert.deepEqual(ids({ email: 'x@y.com' }), []);
});

test('沒有識別碼的舊紀錄不能刪，匯出時別人填的公式不會執行', () => {
  assert.deepEqual([login('ts:123', '2026-12-24'), login('', '2026-12-24'), login('ok', '2026-12-24')].map(canDelete), [false, false, true]);
  const csv = loginsCsv([login('1', '2026-12-24', { displayName: '=HYPERLINK("x")', device: 'A "B"' })], () => '2026/12/24 08:00:00');
  assert.equal(csv.split('\n')[1], `"2026/12/24 08:00:00","1.1.1.1","TW","google","A ""B""","true","a@b.com","'=HYPERLINK(""x"")"`);
});

test('操作紀錄的日期換成帳本時區那一天的開頭與結尾', () => {
  const url = new URL(auditUrl({ ...ALL, from: '2026-12-24', to: '2026-12-24', result: 'failed', group: 'purge', user: 'u1' }, 3, 'Asia/Taipei'), 'http://x');
  assert.deepEqual(Object.fromEntries(url.searchParams), {
    user_id: 'u1', action: 'admin.audit.purge,admin.login_audit.delete,admin.login_audit.batch_delete', result: 'failed', start: '2026-12-23T16:00:00.000Z', end: '2026-12-24T15:59:59.999Z', page: '3', pageSize: '50',
  });
  assert.equal(auditUrl(ALL, 1, 'Asia/Taipei'), '/api/admin/data-audit?page=1&pageSize=50');
  // 夏令時間開始與結束的那兩天，一天不是 24 小時。
  assert.equal(dayStart('America/New_York', '2026-03-09'), '2026-03-09T04:00:00.000Z');
  assert.equal(dayStart('America/New_York', '2026-11-02'), '2026-11-02T05:00:00.000Z');
});

test('細節欄位看得懂物件、文字與壞掉的內容，沒有內容的不列', () => {
  assert.deepEqual(auditDetails({ metadata: '{"rows":0,"a":"","b":null,"self":false}' }), [['rows', 0], ['self', false]]);
  assert.deepEqual(auditDetails({ metadata: '{壞' }), []);
  assert.deepEqual(auditDetails({ metadata: null }), []);
  assert.equal(metaKey('retentionDays'), 'retention_days');
});

test('執行摘要去掉機器用的時間', () => {
  assert.equal(summaryBody('2026-12-24T05:30:00Z 排程：更新 11/12 檔（30 筆持股），失敗 1 檔（完成於 2026-12-24T05:30:04Z）'), '排程：更新 11/12 檔（30 筆持股），失敗 1 檔');
  assert.equal(summaryBody('手動'), '手動');
  assert.equal(toMs('1766000000000'), 1766000000000);
  assert.equal(toMs('看不懂'), 0);
});

const status = (extra: Partial<KeyStatus> = {}): KeyStatus => ({
  keyringEnabled: true, keyringErrorCode: '', expectedInstanceCount: 2, backupConfirmedAt: 0, freshInstanceCount: 2, instances: [], activeKeys: [], rotations: [], readiness: [],
  schedules: [{ purpose: 'jwt', enabled: true, paused: false, intervalDays: 60, nextRunAt: 0, lastCompletedAt: 0, lastErrorCode: '', lastErrorAt: 0 }], ...extra,
});

test('輪替設定：沒改的照舊，沒確認過備份就不能打開，新打開的要再問一次', () => {
  const saved = status();
  assert.deepEqual(keyBody(keyForm(saved, {})), {
    expectedInstanceCount: 2, backupConfirmed: false,
    schedules: [{ purpose: 'jwt', enabled: true, intervalDays: 60 }, { purpose: 'api-token', enabled: false, intervalDays: 365 }, { purpose: 'photo', enabled: false, intervalDays: 365 }],
  });
  const form = keyForm(saved, { plans: { photo: { enabled: true } } });
  assert.equal(needsBackup(form, saved), true);
  assert.equal(needsBackup({ ...form, backup: true }, saved), false);
  assert.equal(needsBackup(form, status({ backupConfirmedAt: 1 })), false);
  assert.deepEqual(newlyOn(form, saved), ['photo']);
  assert.deepEqual(['0', '3651', '1.5', '', '30'].map((days) => wrongDays(keyForm(saved, { plans: { jwt: { days } } }), 'jwt')), [true, true, true, true, false]);
  assert.deepEqual(['0', '101', 'x', '100'].map((instances) => wrongInstances(keyForm(saved, { instances }))), [true, true, true, false]);
});

test('輪替停在哪一步：等副本回報、重新加密、還沒開始就停下來', () => {
  assert.equal(stepOf({ status: 'prepared', scanned: 0, reencrypted: 0 }, false), 1);
  assert.equal(stepOf({ status: 'running', scanned: 10, reencrypted: 4 }, true), 2);
  assert.equal(stepOf({ status: 'paused', scanned: 0, reencrypted: 0 }, false), 1);
  assert.equal(stepOf({ status: 'paused', scanned: 10, reencrypted: 4 }, false), 2);
});
