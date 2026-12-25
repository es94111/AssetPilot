import assert from 'node:assert/strict';
import test from 'node:test';
import { compareVersions, readChangelog } from '../../components/layout/releaseNotes.ts';

test('版號照數字比，不是照文字', () => {
  assert.ok(compareVersions('7.10.0', '7.9.9') > 0);
  assert.ok(compareVersions('7.0', '7.0.1') < 0);
  assert.equal(compareVersions('7.0', '7.0.0'), 0);
});

test('新的在前，同一種放在一起，看得出哪些是還沒更新到的', () => {
  const { current, latest, update, releases } = readChangelog({
    currentVersion: '7.0.0', localCurrentVersion: '7.0.0', latestVersion: '7.1.0', updateAvailable: true,
    releases: [
      { version: '7.0.0', date: '2026-12-24', title: '伺服器改寫', changes: [{ tag: 'new', text: '更快' }] },
      { version: '7.1.0', date: '2026-12-25', title: '', changes: [{ tag: 'fixed', text: '修好 `日期`' }, { tag: 'weird', text: '別的' }, { tag: 'warning', text: '先備份' }, { tag: 'fix', text: '修好金額' }] },
    ],
  });
  assert.deepEqual([current, latest, update], ['7.0.0', '7.1.0', true]);
  assert.deepEqual(releases.map(({ version, date, fresh }) => [version, date, fresh]), [['7.1.0', '2026/12/25', true], ['7.0.0', '2026/12/24', false]]);
  assert.deepEqual(releases[0].groups, [
    { kind: 'notice', items: ['先備份'] }, { kind: 'fixed', items: ['修好 日期', '修好金額'] }, { kind: 'other', items: ['別的'] },
  ]);
});

test('沒有新版時，每一版都算已經有的；沒有內容也不會壞', () => {
  assert.equal(readChangelog({ currentVersion: '7.0.0', updateAvailable: false, releases: [{ version: '7.0.0' }] }).releases[0].fresh, false);
  assert.deepEqual(readChangelog({}), { current: '', latest: '', update: false, releases: [] });
});
