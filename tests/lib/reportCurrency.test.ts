// tests/lib/reportCurrency.test.ts — 報表基準幣別（issue #255）。
//
// 零相依純函式測試：基準幣別解析、匯率來源標示與字典鍵一致，以及顯示格式。
// 換算與匯率查詢在伺服器，由 server/internal/reports 與 rates 的測試核對。
import assert from 'node:assert/strict';
import test from 'node:test';
import {
  REPORT_BASE_CURRENCY_DEFAULT,
  REPORT_RATE_SOURCES,
  REPORT_RATE_SOURCE_LABEL_KEYS,
  REPORT_RATE_SOURCE_SOURCE_LABELS,
  reportRateSourceLabelKey,
  reportRateSourceLabel,
  reportCurrencyFractionDigits,
  reportBaseCurrencyOptions,
  resolveReportBaseCurrency,
  formatReportMoney,
} from '../../lib/reportCurrency.ts';
import { ISO_4217_CODES, isValidCurrency } from '../../lib/iso4217.ts';
import { zhTW } from '../../lib/i18n/dictionaries/zh-TW.ts';

function lookup(path: string): unknown {
  return path.split('.').reduce<unknown>((acc, key) => (
    acc && typeof acc === 'object' ? (acc as Record<string, unknown>)[key] : undefined
  ), zhTW);
}

test('resolveReportBaseCurrency：未指定／空白一律回預設 TWD（既有行為）', () => {
  assert.equal(REPORT_BASE_CURRENCY_DEFAULT, 'TWD');
  assert.equal(resolveReportBaseCurrency(null), 'TWD');
  assert.equal(resolveReportBaseCurrency(undefined), 'TWD');
  assert.equal(resolveReportBaseCurrency(''), 'TWD');
  assert.equal(resolveReportBaseCurrency('   '), 'TWD');
  assert.equal(resolveReportBaseCurrency('TWD'), 'TWD');
});

test('resolveReportBaseCurrency：大小寫正規化，僅接受 ISO 4217 白名單', () => {
  assert.equal(resolveReportBaseCurrency('usd'), 'USD');
  assert.equal(resolveReportBaseCurrency(' jpy '), 'JPY');
  assert.equal(resolveReportBaseCurrency('bhd'), 'BHD');
  for (const code of ISO_4217_CODES) {
    assert.equal(resolveReportBaseCurrency(code), code, `${code} 應為合法基準幣別`);
    assert.equal(resolveReportBaseCurrency(code.toLowerCase()), code);
  }
});

test('resolveReportBaseCurrency：非白名單輸入回 null（呼叫端須回 400）', () => {
  for (const bad of ['XYZ', 'TW', 'TWDX', '123', 'US$', '台幣', '<script>', 'ZZZ']) {
    assert.equal(resolveReportBaseCurrency(bad), null, `${bad} 應被拒絕`);
  }
  // 僅 3 碼英文字母但不在白名單者亦須拒絕（避免放行任意代碼）
  assert.equal(isValidCurrency('ZZZ'), false);
  assert.equal(resolveReportBaseCurrency('ZZZ'), null);
});

test('reportBaseCurrencyOptions：TWD 置頂、其餘依字母排序、去重且限白名單', () => {
  const options = reportBaseCurrencyOptions(['USD', 'JPY', 'USD', 'eur', 'ZZZ', 'TW']);
  assert.deepEqual(options, ['TWD', 'EUR', 'JPY', 'USD']);
  assert.equal(options[0], 'TWD');
  // 無可用清單時至少仍提供預設幣別
  assert.deepEqual(reportBaseCurrencyOptions(null), ['TWD']);
  assert.deepEqual(reportBaseCurrencyOptions(undefined), ['TWD']);
  assert.deepEqual(reportBaseCurrencyOptions([]), ['TWD']);
});

test('reportBaseCurrencyOptions：current 一律保留（深層連結），但須通過白名單', () => {
  assert.deepEqual(reportBaseCurrencyOptions(['USD'], 'JPY'), ['TWD', 'JPY', 'USD']);
  assert.deepEqual(reportBaseCurrencyOptions(['USD'], 'ZZZ'), ['TWD', 'USD']);
  assert.deepEqual(reportBaseCurrencyOptions(['USD'], 'twd'), ['TWD', 'USD']);
});

test('匯率來源：標籤鍵與固定中文標示皆涵蓋全部來源且與字典一致', () => {
  for (const source of REPORT_RATE_SOURCES) {
    const key = reportRateSourceLabelKey(source);
    assert.equal(key, REPORT_RATE_SOURCE_LABEL_KEYS[source]);
    assert.equal(typeof lookup(key as string), 'string', `${key} 應存在於 zh-TW 字典`);
    assert.notEqual(String(lookup(key as string)).trim(), '', `${key} 不應為空字串`);

    // CSV 匯出用的固定中文字串必須與字典值完全相同，避免畫面與匯出漂移。
    assert.equal(reportRateSourceLabel(source), lookup(key as string), `${source} 的 CSV 標示應等於字典值`);
  }
  assert.equal(reportRateSourceLabelKey('unknown'), null);
  assert.equal(reportRateSourceLabel('unknown'), 'unknown');
});

test('reportRateSourceLabelKey 與固定標示表的鍵集合相等（無遺漏、無多餘）', () => {
  assert.deepEqual(Object.keys(REPORT_RATE_SOURCE_LABEL_KEYS).sort(), [...REPORT_RATE_SOURCES].sort());
  assert.deepEqual(Object.keys(REPORT_RATE_SOURCE_SOURCE_LABELS).sort(), [...REPORT_RATE_SOURCES].sort());
});

test('formatReportMoney：預設 TWD 輸出與既有報表完全相同（NT$ 3,000）', () => {
  assert.equal(formatReportMoney(3000), 'NT$ 3,000');
  assert.equal(formatReportMoney(3000, 'TWD'), 'NT$ 3,000');
  assert.equal(formatReportMoney(3000, 'TWD', 'zh-TW'), 'NT$ 3,000');
  assert.equal(formatReportMoney('3000', 'twd'), 'NT$ 3,000');
  // 既有實作為 Math.round → 四捨五入至整數，不得出現小數
  assert.equal(formatReportMoney(3000.4, 'TWD'), 'NT$ 3,000');
  assert.equal(formatReportMoney(1299.6, 'TWD'), 'NT$ 1,300');
  assert.equal(formatReportMoney(-1.5, 'TWD'), 'NT$ -1');
  assert.equal(formatReportMoney(0, 'TWD'), 'NT$ 0');
  // 未提供幣別時回退預設
  assert.equal(formatReportMoney(500, ''), 'NT$ 500');
  assert.equal(formatReportMoney(500, undefined as unknown as string), 'NT$ 500');
});

test('formatReportMoney：非 TWD 幣別附上代碼並依最小單位顯示小數', () => {
  assert.equal(formatReportMoney(95.24, 'USD', 'zh-TW'), '95.24 USD');
  assert.equal(formatReportMoney(14286, 'JPY', 'zh-TW'), '14,286 JPY');
  assert.equal(formatReportMoney('95.2', 'usd', 'zh-TW'), '95.20 USD');
  assert.equal(formatReportMoney(3000, 'ZZZ', 'zh-TW'), '3,000.00 ZZZ');
});

// ── 匯率解析（lib/reportCurrencyRate.ts，零相依） ─────────────────────

