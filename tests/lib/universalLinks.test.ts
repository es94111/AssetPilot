// tests/lib/universalLinks.test.ts — Universal Links 的設定檢查
//
// 對應 docs/ios-app-development-plan.md 第 5.4 節與
// docs/ios-release-checklist.md 第 5.3 節。
//
// 為什麼需要這份檢查：Universal Links 的驗證檔必須放在
// `/.well-known/apple-app-site-association`，而且必須以
// `Content-Type: application/json` 提供。任何一項不合規，Apple 就會
// **靜默地**不開啟 App——沒有錯誤訊息，只會看到「點了網址沒反應」。
// 這類問題很難在開發時察覺，因此以自動化檢查守住。
//
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import test from 'node:test';

const ROOT = join(import.meta.dirname, '..', '..');
const AASA_PATH = join(
  ROOT,
  'public',
  '.well-known',
  'apple-app-site-association',
);
const ENTITLEMENTS_PATH = join(
  ROOT,
  'mobile',
  'ios',
  'Runner',
  'Runner.entitlements',
);

type Component = { '/'?: string; '?'?: string | Record<string, string>; '#'?: string; exclude?: boolean; comment?: string };
type AasaDetail = {
  appIDs?: string[];
  components?: Component[];
};

type Aasa = {
  applinks?: {
    details?: AasaDetail[];
  };
};

function readAasa(): Aasa {
  return JSON.parse(readFileSync(AASA_PATH, 'utf8')) as Aasa;
}

const read = (...file: string[]) => readFileSync(join(ROOT, ...file), 'utf8');

/** Apple 的比對方式：* 是任意長度，? 是任意一個字，區分大小寫。 */
const like = (pattern: string, value: string) =>
  new RegExp(`^${pattern.replace(/[.+^${}()|[\]\\]/g, '\\$&').replaceAll('*', '[\\s\\S]*').replaceAll('?', '[\\s\\S]')}$`).test(value);

/** 裝了 App 的 iPhone 會不會把這個網址交給 App。第一個符合的規則決定。 */
function opensApp(target: string): boolean {
  const url = new URL(target, 'https://asset.shao.one');
  const rule = readAasa().applinks!.details!.flatMap((d) => d.components ?? []).find((c) => {
    const query = c['?'] ?? '*';
    return like(c['/'] ?? '*', url.pathname) && like(c['#'] ?? '*', url.hash.slice(1)) && (typeof query === 'string'
      ? like(query, url.search.slice(1))
      : Object.entries(query).every(([name, pattern]) => url.searchParams.getAll(name).some((value) => like(pattern, value))));
  });
  return rule !== undefined && !rule.exclude;
}

test('apple-app-site-association 檔案存在且非空', () => {
  const raw = readFileSync(AASA_PATH, 'utf8');
  assert.ok(raw.length > 0, 'AASA 檔案不可為空');
});

test('AASA 是合法的 JSON，結構符合 Apple 規格', () => {
  const aasa = readAasa();
  const details = aasa.applinks?.details;
  assert.ok(Array.isArray(details), 'applinks.details 必須是陣列');
  assert.ok(details!.length > 0, 'applinks.details 不可為空');

  for (const detail of details!) {
    assert.deepEqual(detail.appIDs, ['3J24GFN36S.com.assetpilot.assetpilot']);
    assert.ok(detail.components, '每個 detail 都要有 components');
    assert.ok(detail.components!.length > 0, 'components 不可為空');
  }
});

test('只有邀請的網址會交給 App，一般網址留在瀏覽器', () => {
  const token = 'a1'.repeat(32);
  for (const target of [
    `/settings/ledgers?invite=${token}`, `/settings/ledgers?utm_source=mail&invite=${token}#top`, '/settings/ledgers?invite=abc',
    '/settings/ledgers?invited=1', '/settings/ledgers?invited=1&openExternalBrowser=1',
  ]) assert.ok(opensApp(target), `要交給 App：${target}`);
  // App 只認得邀請。其他網址交過去只會打開 App，什麼都看不到。
  for (const target of [
    '/', '/login', '/dashboard', '/settings/ledgers', '/settings/ledgers?invite=', '/settings/ledgers?token=x', '/settings/ledgers?invited=0', '/settings/ledgers?openExternalBrowser=1',
    `/settings/ledgersx?invite=${token}`, '/settings/ledgers/x?invited=1', `/settings/account?invite=${token}`, '/app/google-callback?code=x',
  ]) assert.ok(!opensApp(target), `要留在瀏覽器：${target}`);
});

test('信裡的連結、手機系統的設定和 App 的程式說的是同一個網址', () => {
  // 少改一個地方，點連結只會打開 App，沒有任何錯誤訊息。
  const letters = read('server', 'internal', 'ledger', 'letters.go');
  const link = /origin \+ "(\/[^"?]+)\?(\w+)=" \+ token/.exec(letters);
  assert.ok(link, 'letters.go 找不到邀請信的連結');
  const [, path, param] = link;
  assert.ok(opensApp(`${path}?${param}=${'a'.repeat(64)}`), 'AASA 沒有涵蓋邀請信的連結');
  // 提醒信沒有權杖，和擁有者自己傳的是同一個網址。
  assert.ok(letters.includes(`origin + "${path}?invited=1"`), 'letters.go 找不到提醒信的連結');
  assert.ok(opensApp(`${path}?invited=1`), 'AASA 沒有涵蓋提醒信的連結');

  const filters = read('mobile', 'android', 'app', 'src', 'main', 'AndroidManifest.xml').match(/<intent-filter android:autoVerify="true">[\s\S]*?<\/intent-filter>/g) ?? [];
  assert.ok(filters.some((f) => f.includes('android:host="asset.shao.one"') && new RegExp(`android:path(?:Prefix)?="${path}"`).test(f)), 'AndroidManifest 沒有涵蓋信裡的連結');

  const swift = read('mobile', 'ios', 'Runner', 'DeepLinkQueue.swift');
  const dart = read('mobile', 'lib', 'platform', 'invite_link.dart');
  assert.ok(swift.includes('static let inviteHost = "asset.shao.one"') && swift.includes(`static let invitePath = "${path}"`), 'iPhone 原生層的網址不同');
  assert.ok(dart.includes(`const inviteHost = 'asset.shao.one', invitePath = '${path}';`), 'App 的網址不同');
  // 信裡的權杖，和擁有者自己傳的 invited=1。
  for (const name of [param, 'invited']) {
    assert.ok(swift.includes(`values("${name}")`), `iPhone 原生層不收 ${name}`);
    assert.ok(dart.includes(`query['${name}']`), `App 不收 ${name}`);
  }
});

test('entitlements 宣告的網域與 AASA 檔案相符', () => {
  const entitlements = readFileSync(ENTITLEMENTS_PATH, 'utf8');
  assert.ok(
    entitlements.includes('applinks:asset.shao.one'),
    'entitlements 必須宣告 applinks:asset.shao.one',
  );
  assert.ok(
    entitlements.includes('com.apple.developer.associated-domains'),
    'entitlements 必須宣告 associated-domains',
  );
});

