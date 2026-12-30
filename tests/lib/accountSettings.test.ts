import assert from 'node:assert/strict';
import test from 'node:test';
import { countryName, methodName } from '../../components/features/settings/account/logins.ts';
import { countMethods, judge } from '../../components/features/settings/account/safety.ts';
import { readAgent } from '../../components/features/settings/shared/device.ts';
import { allZones, zoneName } from '../../components/features/settings/shared/zones.ts';

const OPEN = { googleClientId: 'id', googleCodeFlow: true };

test('登入方式只算真的能登入的：網站沒有開放 Google 時不算', () => {
  assert.equal(countMethods(true, OPEN, 0), 1);
  assert.equal(countMethods(true, OPEN, 2), 3);
  assert.equal(countMethods(false, OPEN, 1), 1);
  assert.equal(countMethods(true, { googleClientId: null, googleCodeFlow: true }, 0), 0);
  assert.equal(countMethods(true, { googleClientId: 'id', googleCodeFlow: false }, 1), 1);
});

test('Apple 啟用且已連結時才算登入方式', () => {
  assert.equal(countMethods(false, { appleWebEnabled: true }, 0, true), 1);
  assert.equal(countMethods(false, { appleWebEnabled: false }, 0, true), 0);
  assert.equal(countMethods(false, { appleEnabled: true, appleWebEnabled: false }, 0, true), 1);
  assert.equal(countMethods(true, { ...OPEN, appleEnabled: true, appleWebEnabled: false }, 0, true), 2);
  assert.equal(countMethods(false, { appleWebEnabled: true }, 0, false), 0);
  assert.equal(countMethods(true, { ...OPEN, appleWebEnabled: true }, 1, true), 3);
});

test('現在安不安全：先看進不進得來，再看救不救得回來', () => {
  assert.equal(judge(0, 10), 'none');
  assert.equal(judge(1, 0), 'risk');
  assert.equal(judge(3, 0), 'noCodes');
  assert.equal(judge(3, 2), 'low');
  assert.equal(judge(1, 3), 'single');
  assert.equal(judge(2, 10), 'good');
});

test('從瀏覽器的識別文字認出裝置', () => {
  const chrome = 'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36';
  const mac = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15';
  assert.deepEqual(readAgent(`Mozilla/5.0 (Windows NT 10.0; Win64; x64) ${chrome}`), { system: 'Windows', browser: 'Chrome' });
  assert.deepEqual(readAgent(`Mozilla/5.0 (Windows NT 10.0; Win64; x64) ${chrome} Edg/130.0`), { system: 'Windows', browser: 'Edge' });
  assert.deepEqual(readAgent(`Mozilla/5.0 (Linux; Android 14; SM-S918B) ${chrome}`), { system: 'Android', browser: 'Chrome' });
  assert.deepEqual(readAgent('Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Version/18.0 Mobile/15E148 Safari/604.1'), { system: 'iPhone', browser: 'Safari' });
  assert.deepEqual(readAgent(mac), { system: 'Mac', browser: 'Safari' });
  assert.equal(readAgent(mac, 5).system, 'iPad');
  assert.deepEqual(readAgent(''), { system: '', browser: '' });
});

test('登入紀錄的方式和國家寫成看得懂的字，認不出來就不亂寫', () => {
  assert.deepEqual(methodName('passkey'), { name: 'Passkey' });
  assert.equal(methodName('password').key, 'password');
  assert.equal(methodName('passkey_recovery').key, 'recovery');
  assert.equal(methodName('something').name, 'something');
  assert.equal(countryName('TW', 'zh-TW'), '台灣');
  for (const code of [undefined, '', '-', 'LOCAL', 'XX']) assert.equal(countryName(code, 'zh-TW'), '');
});

test('時區清單一定有現在的那一個，名稱認不得時用代號', () => {
  assert.equal(allZones('Asia/Taipei').filter((zone) => zone === 'Asia/Taipei').length, 1);
  assert.equal(allZones('Etc/Unknown')[0], 'Etc/Unknown');
  assert.match(zoneName('Asia/Taipei', 'zh-TW'), /台北|台灣/);
  assert.equal(zoneName('No/Where', 'zh-TW'), 'No/Where');
});
