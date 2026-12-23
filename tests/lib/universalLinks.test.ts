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
// 執行方式：node --experimental-transform-types --import tests/setup/register.mjs tests/lib/universalLinks.test.ts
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

type AasaDetail = {
  appIDs?: string[];
  components?: Array<{ '/': string; comment?: string }>;
};

type Aasa = {
  applinks?: {
    details?: AasaDetail[];
  };
};

function readAasa(): Aasa {
  return JSON.parse(readFileSync(AASA_PATH, 'utf8')) as Aasa;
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

test('宣告的路徑涵蓋實際使用的分享帳本邀請路徑', () => {
  // 邀請連結由後端產生：/settings/ledgers?invite=…
  // （見 app/api/ledgers/[ledgerId]/members/route.ts）。
  // 若 AASA 沒涵蓋這個路徑，點邀請連結不會開啟 App。
  const patterns = readAasa().applinks!.details!.flatMap((d) =>
    (d.components ?? []).map((c) => c['/']),
  );
  assert.ok(
    patterns.some((p) => p.startsWith('/settings/ledgers')),
    `AASA 必須涵蓋 /settings/ledgers（實際：${patterns.join(', ')}）`,
  );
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

