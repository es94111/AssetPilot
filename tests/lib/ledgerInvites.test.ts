// tests/lib/ledgerInvites.test.ts — 帳本邀請：哪一張要展開、收起來怎麼記、連結打開看到什麼、傳給對方的文字
import assert from 'node:assert/strict';
import test from 'node:test';
import {
  inviterOf, isMissingApi, isRelay, joinProblem, lineShareUrl, linkProblem, linkState, nextChange, putAway, readMemory, readReceived, seeJoins, shareUrl, SOON_MS, toExpand, unseenJoins,
  type InvitePreview, type Received, type ReceivedInvite,
} from '../../components/features/ledgers/invites/model.ts';
import { ApiResponseError } from '../../lib/clientApi.ts';
import { zhTW } from '../../lib/i18n/dictionaries/zh-TW.ts';
import { createTranslator } from '../../lib/i18n/translate.ts';

const NOW = Date.UTC(2026, 11, 31, 4), DAY = 864e5;
const invite = (id: string, days = 7): ReceivedInvite => ({ id, ledgerName: '我們家', role: 'editor', inviterName: '小華', inviterEmail: 'hua@example.com', expiresAt: NOW + days * DAY });
const received = (invitations: ReceivedInvite[], unverified = 0): Received => ({ invitations, unverified, joined: [] });
const fresh = readMemory(null);

test('只展開最新的一張；按了晚點再說，其他的一起收起來', () => {
  const list = received([invite('new'), invite('old')]);
  assert.equal(toExpand(list, fresh, NOW), list.invitations[0]);
  const memory = putAway(list, fresh, NOW, list.invitations[0]);
  assert.equal(toExpand(list, memory, NOW), null);
  // 之後才來的照樣展開。
  const more = received([invite('newest'), ...list.invitations]);
  assert.equal(toExpand(more, memory, NOW), more.invitations[0]);
});

test('每個邀請展開兩次：剛收到，和剩不到一天', () => {
  const list = received([invite('a', 2)]);
  const once = putAway(list, fresh, NOW, list.invitations[0]);
  assert.equal(toExpand(list, once, NOW + DAY / 2), null);
  const late = NOW + DAY + 1;
  assert.equal(toExpand(list, once, late), list.invitations[0]);
  const twice = putAway(list, once, late, list.invitations[0]);
  assert.equal(toExpand(list, twice, late), null);
});

test('兩張一起收的時候，快到期的那張仍然會自己再展開一次', () => {
  const list = received([invite('new', 7), invite('soon', 0.5)]);
  const memory = putAway(list, fresh, NOW, list.invitations[0]);
  assert.equal(toExpand(list, memory, NOW), list.invitations[1]);
  assert.equal(toExpand(list, putAway(list, memory, NOW, list.invitations[1]), NOW), null);
});

test('收起來的紀錄只留還在的，拒絕或過期的跟著清掉', () => {
  const memory = putAway(received([invite('b')]), putAway(received([invite('a')]), fresh, NOW, invite('a')), NOW, invite('b'));
  assert.deepEqual(memory.later, { b: 'new' });
});

test('信箱還沒證明時看不到是哪幾份：收起來以後，多一份才再提醒', () => {
  assert.equal(toExpand(received([], 1), fresh, NOW), 'unverified');
  const memory = putAway(received([], 1), fresh, NOW);
  assert.equal(toExpand(received([], 1), memory, NOW), null);
  assert.equal(toExpand(received([], 2), memory, NOW), 'unverified');
});

test('畫面下一次要變的時間：進入最後一天，然後到期，都過了就不用再等', () => {
  const list = [invite('a', 3), invite('b', 0.5)];
  assert.equal(nextChange(list, NOW), NOW + DAY / 2);
  assert.equal(nextChange(list, NOW + DAY / 2), NOW + 3 * DAY - SOON_MS);
  assert.equal(nextChange(list, NOW + 3 * DAY), Infinity);
  assert.equal(nextChange([], NOW), Infinity);
});

test('誰加入了：看過的不再出現，看不懂的紀錄當成什麼都沒記', () => {
  const join = (email: string, joinedAt = NOW) => ({ ledgerId: 'l', ledgerName: '我們家', name: '', email, joinedAt });
  const list = { ...received([]), joined: [join('a@example.com'), join('b@example.com')] };
  assert.equal(unseenJoins(list, fresh).length, 2);
  const memory = seeJoins({ ...list, joined: [list.joined[1]] }, fresh);
  assert.deepEqual(unseenJoins(list, memory), [list.joined[0]]);
  // 離開又重新加入，是新的一次。
  assert.equal(unseenJoins({ ...list, joined: [join('b@example.com', NOW + 1)] }, memory).length, 1);
  for (const text of ['', '{', 'null', '[]', '"x"', '{"later":"x","joins":{}}', '{"later":{"a":"other"},"joins":[1]}']) assert.deepEqual(readMemory(text), { later: {}, joins: [] }, text);
  assert.deepEqual(readMemory('{"later":{"a":"new","b":"soon"},"joins":["k"]}'), { later: { a: 'new', b: 'soon' }, joins: ['k'] });
});

const preview = (extra: Partial<InvitePreview>): InvitePreview => ({ state: 'pending', mine: true, emailHint: 'hu•••@example.com', canRegister: false, expiresAt: NOW, ...extra });

test('從連結打開：每一種狀態各自的畫面，不是本人只說寄給別的信箱', () => {
  assert.deepEqual((['pending', 'expired', 'declined', 'revoked', 'accepted'] as const).map((state) => linkState(preview({ state }))), ['offer', 'expired', 'refused', 'revoked', 'already']);
  assert.equal(linkState(preview({ mine: false })), 'wrong');
  assert.equal(linkState(preview({ state: 'other' as never })), 'gone');
});

test('讀不到的原因分得出來：不能用、伺服器還沒更新、連不上', () => {
  const failed = (status: number, code = '') => new ApiResponseError(status, '說明', code);
  assert.equal(linkProblem(failed(404, '邀請連結無效或已失效')), 'gone');
  assert.equal(linkProblem(failed(404)), 'legacy');
  assert.equal(linkProblem(failed(405)), 'legacy');
  for (const error of [failed(429, 'x'), failed(500, 'x'), new TypeError('Failed to fetch')]) assert.equal(linkProblem(error), 'unread');
  assert.equal(isMissingApi(failed(405)), true);
  assert.equal(isMissingApi(failed(403, 'x')), false);
  assert.deepEqual([403, 404, 409, 429, 500].map((status) => joinProblem(failed(status), { token: 'a' })), ['wrong', 'gone', 'already', null, null]);
  // 清單裡的一定是寄給自己的，403 是別的原因。
  assert.equal(joinProblem(failed(403), { invitationId: 'a' }), null);
  assert.equal(joinProblem(new TypeError('Failed to fetch'), { token: 'a' }), null);
  assert.deepEqual(readReceived(null), { invitations: [], unverified: 0, joined: [] });
});

test('沒有寫名字的人用信箱稱呼；認得 Apple 的轉寄信箱', () => {
  assert.equal(inviterOf({ inviterName: '', inviterEmail: 'hua@example.com' }), 'hua@example.com');
  assert.equal(isRelay('abc123@privaterelay.appleid.com'), true);
  assert.equal(isRelay('abc123@Private.iCloud.com'), true);
  for (const email of ['me@icloud.com', 'me@privaterelay.appleid.com.example.com', 'privaterelay.appleid.com@example.com']) assert.equal(isRelay(email), false, email);
});

test('傳給對方的文字寫明用哪個信箱，網址不帶權杖，LINE 會用手機的瀏覽器打開', () => {
  const url = shareUrl('https://asset.example');
  assert.equal(url, 'https://asset.example/settings/ledgers?invited=1&openExternalBrowser=1');
  const text = createTranslator(zhTW as never)('ui.ledgers.share.text', { ledger: '我們家 & 爸媽', email: 'hua+home@example.com', url });
  for (const part of ['「我們家 & 爸媽」', 'hua+home@example.com', url]) assert.ok(text.includes(part), part);
  assert.doesNotMatch(text, /[a-f0-9]{32}/i);
  const line = new URL(lineShareUrl(text));
  assert.equal(line.origin + line.pathname, 'https://line.me/R/share');
  assert.equal(line.searchParams.get('text'), text);
});
