import assert from 'node:assert/strict';
import test from 'node:test';
import { describe, lastResult, weekdayName } from '../../components/features/settings/notifications/reports.ts';
import { blockedSteps, pushState, type PushDevice } from '../../components/features/settings/notifications/pushState.ts';
import { zhTW } from '../../lib/i18n/dictionaries/zh-TW.ts';
import { createTranslator } from '../../lib/i18n/translate.ts';

const t = createTranslator(zhTW as never);
const device = (extra: Partial<PushDevice> = {}): PushDevice => ({ id: 'd', endpointHost: 'push.test', userAgent: '', createdAt: 1, lastSuccessAt: null, disabled: false, isCurrent: true, ...extra });
const facts = { open: true, failed: false, supported: true, needsInstall: false, permission: 'granted', devices: [device()] };

test('這台裝置收不收得到通知，每一種原因都分得出來', () => {
  assert.equal(pushState(facts), 'on');
  assert.equal(pushState({ ...facts, open: null }), 'loading');
  assert.equal(pushState({ ...facts, devices: null }), 'loading');
  assert.equal(pushState({ ...facts, failed: true }), 'unread');
  assert.equal(pushState({ ...facts, open: false, supported: false }), 'closed');
  assert.equal(pushState({ ...facts, supported: false }), 'unsupported');
  assert.equal(pushState({ ...facts, supported: false, needsInstall: true }), 'install');
  assert.equal(pushState({ ...facts, permission: 'denied' }), 'blocked');
  assert.equal(pushState({ ...facts, permission: 'default' }), 'off');
  assert.equal(pushState({ ...facts, devices: [device({ disabled: true })] }), 'stopped');
  // 瀏覽器還留著別的帳號的訂閱：伺服器沒有說是這一台，就不算打開。
  assert.equal(pushState({ ...facts, devices: [device({ isCurrent: false })] }), 'off');
});

test('擋住通知時，依瀏覽器給不同的步驟', () => {
  const chrome = 'AppleWebKit/537.36 Chrome/130.0 Safari/537.36';
  assert.equal(blockedSteps(`(Windows NT 10.0) ${chrome}`, 0), 'chrome');
  assert.equal(blockedSteps(`(Linux; Android 14) ${chrome}`, 5), 'android');
  assert.equal(blockedSteps('(iPhone; CPU iPhone OS 18_0 like Mac OS X) Safari/604.1', 5), 'ios');
  assert.equal(blockedSteps('(Macintosh; Intel Mac OS X 10_15) Version/18.0 Safari/605.1', 0), 'safari');
  assert.equal(blockedSteps('(Windows NT 10.0) Gecko/20100101 Firefox/130.0', 0), 'firefox');
  assert.equal(blockedSteps('something', 0), 'other');
});

test('定期寄送報表的時間寫成一句話', () => {
  const base = { id: 'r', ledgerId: '', freq: 'monthly' as const, hour: 9, minute: 5, weekday: 0, dayOfMonth: 1, enabled: true, lastRun: 0, lastSummary: '' };
  assert.equal(describe(t, base), '每月 1 日 09:05');
  assert.equal(describe(t, { ...base, dayOfMonth: 0 }), '每月最後一天 09:05');
  assert.equal(describe(t, { ...base, freq: 'weekly' }), '每週日 09:05');
  assert.equal(describe(t, { ...base, freq: 'daily' }), '每天 09:05');
  assert.equal(weekdayName(t, 1), '週一');
});

test('上次寄送的結果從伺服器的紀錄判斷', () => {
  const at = '2026-12-01T01:00:00.000Z 使用者操作：';
  const result = (text: string, lastRun = 1) => lastResult({ lastRun, lastSummary: text });
  assert.equal(result('', 0), 'never');
  assert.equal(result(''), 'sent');
  assert.equal(result(`${at}Email 成功(smtp)（完成於 2026-12-01T01:00:03.000Z）`), 'sent');
  assert.equal(result(`${at}本月份已寄送過（dedup skip）`), 'sent');
  assert.equal(result(`${at}寄送中`), 'sending');
  assert.equal(result(`${at}寄信服務未設定（請設定 EMAIL_PROVIDER_PRIMARY 環境變數）`), 'mailNoService');
  assert.equal(result(`${at}Email 失敗（完成於 x） | 錯誤：寄信服務未設定`), 'mailNoService');
  assert.equal(result(`${at}已失去此帳本權限，略過寄送（請重新選擇帳本或移除排程）`), 'mailNoLedger');
  assert.equal(result(`${at}此帳本為唯讀，檢視者不接收寄送`), 'mailViewer');
  assert.equal(result(`${at}Email 失敗：timeout`), 'mailFailed');
});
