import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { asReport, checkRange, percent, readRange, trendLines, verdictOf, type PerformanceReport } from '../../components/features/stocks/performance/report.ts';
import { isSamePlan, missedPeriods, nextPlanDate, planBody, readPlan, upcomingCost, type Plan } from '../../components/features/stocks/plans/plan.ts';
import { asSales, groupSales, totalOf, withRates, type Sale } from '../../components/features/stocks/realized/sales.ts';
import { feeDraft, feeError, feeExample, readFees } from '../../components/features/stocks/settings/fees.ts';
import type { Holding } from '../../components/features/stocks/shared/model.ts';

const TODAY = '2026-12-24';

// ── 已賣出損益 ──
const sale = (fields: Partial<Sale>): Sale => ({
  transactionId: 'x', sellDate: '2026-06-11', stockId: 's', market: 'TW', currency: 'TWD', symbol: '2317', name: '鴻海', shares: 200, sellPrice: 168, costPrice: 150, feeAndTax: 147,
  totalCost: 30_000, totalCostTwd: 30_000, realizedPL: 3453, realizedPLTwd: 3453, returnRate: 11.51, ...fields,
});
const usd = { currency: 'USD', stockId: 'u', symbol: 'AAPL', name: 'Apple', totalCost: 1000, totalCostTwd: 32_000, realizedPL: 100, realizedPLTwd: 3200 };

test('合計是清單上每一筆的台幣相加；一種幣別用原幣算報酬率，好幾種用台幣算', () => {
  assert.deepEqual(totalOf([sale({}), sale({ realizedPL: -453, realizedPLTwd: -453, totalCost: 10_000, totalCostTwd: 10_000 })]), { count: 2, profit: 3000, own: { value: 3000, currency: 'TWD' }, rate: 7.5, missing: [] });
  const mixed = totalOf([sale({}), sale(usd)]);
  assert.equal(mixed.profit, 6653);
  assert.equal(mixed.own, null);
  assert.equal(Math.round(mixed.rate! * 100) / 100, 10.73);
  assert.equal(totalOf([sale({ totalCost: 0, totalCostTwd: 0 })]).rate, null); // 全部是配股
});

test('沒有匯率的外幣不當成台幣，寫出是哪一種幣別', () => {
  const stocks = [{ id: 'u', currency: 'USD', fxRateToTwd: 1 }] as Holding[];
  const rows = withRates([sale({}), sale({ ...usd, realizedPLTwd: 100 })], stocks);
  const total = totalOf(rows);
  assert.deepEqual([total.profit, total.missing, total.rate], [3453, ['USD'], null]);
  const only = totalOf(rows.slice(1));
  assert.deepEqual([only.profit, only.own], [null, { value: 100, currency: 'USD' }]);
  assert.equal(withRates([sale(usd)], [{ id: 'u', currency: 'USD', fxRateToTwd: 32 }] as Holding[])[0].realizedPLTwd, 3200);
});

test('依個股由賺到賠，依年份新的在前', () => {
  const rows = [sale({ stockId: 'a', realizedPLTwd: -5 }), sale({ stockId: 'b', realizedPLTwd: 9, sellDate: '2024-01-01' }), sale({ stockId: 'c', realizedPLTwd: null, currency: 'USD' }), sale({ stockId: 'a', realizedPLTwd: 1 })];
  assert.deepEqual(groupSales(rows, 'stock').map(({ id, sales }) => [id, sales.length]), [['b', 1], ['a', 2], ['c', 1]]);
  assert.deepEqual(groupSales(rows, 'year').map(({ id }) => id), ['2026', '2024']);
  assert.equal(asSales([]), null);
  assert.deepEqual(asSales({ entries: [] }), []);
});

// ── 定期定額 ──
const plan = (fields: Partial<Plan> = {}): Plan => ({
  id: 'p', stockId: 's', symbol: '0050', name: '元大台灣50', currency: 'TWD', amount: 5000, frequency: 'monthly', startDate: '2026-01-06', lastGenerated: '2026-12-06', lastBought: '', accountId: '', note: '', active: true, stop: null, ...fields,
});

test('下一次的日子和伺服器的規則相同', () => {
  // 和 server/internal/stocks/stockapi/calendar_test.go、App 的 invest_math_test.dart 同樣的情況。
  for (const [frequency, startDate, lastGenerated, expected] of [
    ['daily', '2026-01-01', '2026-02-28', '2026-03-01'], ['weekly', '2026-01-07', '2026-12-23', '2026-12-30'], ['weekly', '2026-12-25', '2026-12-21', '2027-01-01'],
    ['monthly', '2026-01-31', '2026-01-31', '2026-02-28'], ['monthly', '2026-01-31', '2026-02-28', '2026-03-31'], ['monthly', '2026-01-06', '2026-12-06', '2027-01-06'],
    ['yearly', '2024-02-29', '2024-02-29', '2025-02-28'], ['yearly', '2024-02-29', '2027-02-28', '2028-02-29'], ['monthly', '2027-03-05', '2026-12-06', '2027-03-05'],
  ] as const) assert.equal(nextPlanDate({ frequency, startDate, lastGenerated }), expected, `${frequency} ${startDate} ${lastGenerated}`);
  assert.equal(nextPlanDate(plan({ lastGenerated: '', startDate: '2027-01-05' })), '2027-01-05');
  assert.equal(nextPlanDate(plan({ startDate: '壞掉' })), null);
});

test('接下來 30 天：今天算、第 30 天不算，暫停的不算，幣別分開', () => {
  const plans = [
    plan(), plan({ amount: 3000, startDate: '2026-01-20', lastGenerated: '2026-12-20' }), plan({ currency: 'USD', amount: 300, startDate: '2026-01-15', lastGenerated: '2026-12-15' }), plan({ amount: 9999, active: false }),
  ];
  assert.deepEqual(upcomingCost(plans, TODAY), [{ currency: 'TWD', amount: 8000 }, { currency: 'USD', amount: 300 }]);
  assert.deepEqual(upcomingCost([plan({ startDate: TODAY, lastGenerated: '' })], TODAY), [{ currency: 'TWD', amount: 5000 }]);
  assert.deepEqual(upcomingCost([plan({ startDate: '2027-01-23', lastGenerated: '' })], TODAY), []);
  assert.deepEqual(upcomingCost([plan({ frequency: 'daily', amount: 10, startDate: '2026-12-01', lastGenerated: '2026-12-23' })], TODAY), [{ currency: 'TWD', amount: 300 }]);
});

test('開始日在以前時，會補買幾次', () => {
  const of = (startDate: string) => missedPeriods({ frequency: 'monthly', lastGenerated: '', startDate }, TODAY);
  assert.deepEqual([of('2026-10-05'), of(TODAY), of('2027-01-05')], [3, 0, 0]);
  assert.equal(missedPeriods({ frequency: 'daily', lastGenerated: '', startDate: '2000-01-01' }, TODAY), 999);
});

test('新舊兩種欄位名稱都讀得懂，認得出剛送出的那一個', () => {
  const old = readPlan({ id: 'p', stock_id: 's', amount: 3000, frequency: 'weekly', start_date: '2026-01-07', is_active: 1, account_id: 'a', stopReason: 'amount', stopSince: '2026-12-20' }, []);
  assert.deepEqual([old.active, old.accountId, old.stop], [true, 'a', { reason: 'amount', since: '2026-12-20' }]);
  assert.equal(readPlan({ id: 'p', isActive: false, stopReason: '不認得' }, []).stop, null);
  const body = planBody({ stockId: 's', amount: '3,000', frequency: 'weekly', startDate: '2026-01-07', accountId: 'a', note: ' ' });
  assert.ok(isSamePlan(old, body, new Set()) && !isSamePlan(old, body, new Set(['p'])) && !isSamePlan({ ...old, amount: 1 }, body, new Set()));
});

// ── 手續費與稅率 ──
const FEES = { feeRate: 0.001425, feeDiscount: 0.6, feeMinLot: 20, feeMinOdd: 1, sellTaxRateStock: 0.003, sellTaxRateEtf: 0.001, sellTaxRateWarrant: 0.001, sellTaxMin: 1 };

test('畫面用 % 和折，來回換算不會多出小數', () => {
  const draft = feeDraft(FEES);
  assert.deepEqual([draft.feeRate, draft.feeDiscount, draft.sellTaxRateStock, draft.feeMinLot], ['0.1425', '6', '0.3', '20']);
  assert.deepEqual(readFees(draft), FEES);
  assert.deepEqual(readFees({ ...draft, feeDiscount: '2.8' })?.feeDiscount, 0.28);
  assert.deepEqual(feeExample(FEES), { fee: 85, tax: 300 });
});

test('超出伺服器範圍的先在畫面上說', () => {
  assert.deepEqual([feeError('feeRate', '0'), feeError('feeDiscount', '10.1'), feeError('feeMinLot', '20.5'), feeError('sellTaxMin', '101'), feeError('feeRate', 'abc'), feeError('sellTaxRateEtf', '0')], ['positive', 'range', 'whole', 'range', 'number', null]);
  assert.equal(readFees({ ...feeDraft(FEES), feeRate: '3' }), null);
});

// ── 績效 ──
const report = (fields: object = {}) => asReport({
  currency: 'TWD', summary: { startValue: '1000', endValue: '1500', netFlow: '300', totalGain: '200', contributions: '300', withdrawals: '0', realizedPl: '0', unrealizedChange: '200', dividends: '0', feesAndTaxes: '0' },
  xirr: null, twr: { status: 'ok', twr: '0.1922' }, benchmark: { available: true, meta: { symbol: '0050' }, reason: null, return: '0.2242', difference: '-0.0320' },
  trend: [{ date: '2025-12-23', marketValue: '1000', netContributions: '0' }, { date: TODAY, marketValue: '1500', netContributions: '300' }], flows: [], missingPrices: [], fx: null, ...fields,
}) as PerformanceReport;

test('先說比大盤多或少幾個百分點；沒有大盤時只說賺賠', () => {
  assert.deepEqual(verdictOf(report()), { kind: 'less', points: 3.2 });
  assert.deepEqual(verdictOf(report({ benchmark: { available: true, meta: { symbol: '0050' }, difference: '0.0004' } })), { kind: 'same', points: 0 });
  const missing = { benchmark: { available: false, meta: { symbol: '0050' }, reason: 'fetch-failed', difference: null } };
  assert.deepEqual(verdictOf(report(missing)), { kind: 'alone', gain: 200 });
  assert.deepEqual(verdictOf(report({ ...missing, summary: { totalGain: null } })), { kind: 'unknown' });
  assert.equal(percent(null), null);
  assert.equal(asReport('<h1>維護中</h1>'), null);
});

test('兩條線最後的差距就是這段期間的賺賠', () => {
  const lines = trendLines(report());
  assert.equal(lines.values.at(-1)! - lines.paid.at(-1)!, 200);
  assert.equal(lines.values[0]! - lines.paid[0]!, 0);
  assert.equal(trendLines(report({ summary: { startValue: null } })).exact, false);
});

test('期間照帳本的今天算，壞掉或超過三年的自訂日期不送出去', () => {
  assert.deepEqual(readRange(null, null, null, TODAY), { period: '1y', from: '2025-12-24', to: TODAY });
  assert.deepEqual(readRange('ytd', null, null, '2027-01-01'), { period: 'ytd', from: '2027-01-01', to: '2027-01-01' });
  assert.deepEqual(readRange('custom', '2026-01-01', '2026-02-01', TODAY), { period: 'custom', from: '2026-01-01', to: '2026-02-01' });
  assert.equal(readRange('custom', '2020-01-01', TODAY, TODAY).period, '1y');
  assert.deepEqual([checkRange('2026-02-01', '2026-01-01'), checkRange('', TODAY), checkRange('2023-12-24', TODAY), checkRange('2023-12-23', TODAY)], ['reversed', 'date', null, 'long']);
});

test('網頁和 App 對定期定額、股利說一樣的話', () => {
  const arb = JSON.parse(readFileSync(new URL('../../shared/i18n/app_zh_Hant_TW.arb', import.meta.url), 'utf8'));
  for (const [web, app] of [
    ['uiInvestPlanComing', 'uiAppStockNext30Days'], ['uiInvestPlanPausedHint', 'uiAppStockPausedHint'], ['uiInvestPlanCatchUp', 'uiAppStockWillCatchUp'], ['uiInvestPlanEmpty', 'uiAppStockNoPlans'],
    ['uiInvestDivEstimatedHint', 'uiAppStockEstimatedHint'], ['uiInvestDivReceivedIn', 'uiAppStockReceivedIn'], ['uiInvestDivWaiting', 'uiAppStockWaiting'], ['uiInvestDivSyncHint', 'uiAppStockSyncHint'],
    ['uiInvestSoldHint', 'uiAppStockRealizedHint'], ['uiInvestSoldTimes', 'uiAppStockSoldTimes'], ['uiInvestTradesFromDividendHint', 'uiAppStockFromDividendHint'], ['uiInvestSetFeeRate', 'uiAppStockFeeRate'],
  ]) assert.equal(arb[web], arb[app], web);
});
