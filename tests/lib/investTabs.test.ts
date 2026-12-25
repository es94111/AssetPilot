import assert from 'node:assert/strict';
import test from 'node:test';
import { dividendYear } from '../../components/features/stocks/dividends/dividendYear.ts';
import type { Holding } from '../../components/features/stocks/shared/model.ts';
import { fromDividend, groupByMonth, matchesRecord, pageOf, sumTrades, tradeTotal, type ListedDividend, type ListedTrade } from '../../components/features/stocks/shared/records.ts';

const TODAY = '2026-12-24';
const trade = (fields: Partial<ListedTrade>): ListedTrade => ({ id: 't', stock_id: 's', type: 'buy', date: '2026-01-05', shares: 100, price: 10, fee: 0, tax: 0, stock_name: '台積電', symbol: '2330', currency: 'TWD', ...fields });
const dividend = (fields: Partial<ListedDividend>): ListedDividend => ({ id: 'd', stock_id: 's', date: '2026-06-18', cash_dividend: 100, stock_dividend_shares: 0, currency: 'TWD', ...fields });
const stock = (fields: Partial<Holding> = {}) => ({ id: 's', symbol: '2330', name: '台積電', market: 'TW', currency: 'TWD', delisted: false, totalShares: 100, fxRateToTwd: 1, ...fields }) as Holding;

test('合計含手續費與稅，不同幣別分開，台幣在前', () => {
  assert.equal(tradeTotal(trade({ shares: 500, price: 22.38, fee: 20 })), 11_210);
  assert.equal(tradeTotal(trade({ type: 'sell', shares: 20, price: 1390, fee: 39, tax: 83 })), 27_678);
  assert.deepEqual(sumTrades([trade({ currency: 'USD', shares: 2, price: 623.89 }), trade({ fee: 20 }), trade({ type: 'sell', fee: 1, tax: 3 })]), [
    { currency: 'TWD', bought: 1020, sold: 996, cost: 24 }, { currency: 'USD', bought: 1247.78, sold: 0, cost: 0 },
  ]);
});

test('股利產生的買進認得出來，自己記的不會', () => {
  assert.ok(fromDividend(trade({ linked_dividend_id: 'd' })));
  assert.ok(fromDividend(trade({ price: 0, note: '[SYNTH] 股票股利配發' })));
  assert.ok(!fromDividend(trade({ price: 0, note: '朋友送的' })));
  assert.ok(!fromDividend(trade({ note: '股票股利的錢買的' })));
  assert.ok(!fromDividend(trade({ type: 'sell', price: 0, note: '股票股利' })));
});

test('依月份分組照原本的順序；篩選可以找名稱、代號、日期；換頁不會超出', () => {
  const rows = ['2026-12-20', '2026-12-01', '2025-12-31'].map((date, i) => trade({ id: String(i), date }));
  assert.deepEqual(groupByMonth(rows, (row) => row.date).map(({ id, rows: list }) => [id, list.length]), [['2026-12', 2], ['2025-12', 1]]);
  const all = { keyword: '', stockId: '', from: '', to: '' };
  assert.ok(matchesRecord(rows[0], { ...all, keyword: ' 台積 ' }) && matchesRecord(rows[0], { ...all, keyword: '233' }));
  assert.ok(!matchesRecord(rows[0], { ...all, stockId: 'x' }) && !matchesRecord(rows[2], { ...all, from: '2026-01-01' }) && !matchesRecord(rows[0], { ...all, to: '2026-12-19' }));
  assert.deepEqual(pageOf([1, 2, 3], 9, 2), { rows: [3], page: 2, pages: 2 });
  assert.deepEqual(pageOf([], Number('abc'), 50), { rows: [], page: 1, pages: 1 });
});

test('股利分成已領、等入帳、預估；今年領過的月份不再估', () => {
  const of = (dividends: ListedDividend[], stocks = [stock()], trades = [trade({ date: '2025-01-05' })]) => dividendYear({ year: 2026, today: TODAY, dividends, stocks, trades });
  const year = of([
    dividend({ id: 'a', date: '2026-06-18', cash_dividend: 375 }), dividend({ id: 'b', date: '2026-12-31', cash_dividend: 2430 }),
    dividend({ id: 'c', date: '2025-06-18', cash_dividend: 300 }), dividend({ id: 'e', date: '2025-12-10', cash_dividend: 900 }),
  ]);
  assert.deepEqual([year.totalReceived, year.totalWaiting, year.totalEstimated], [375, 2430, 0]);
  // 今天入帳的就是已領。
  assert.equal(of([dividend({ date: TODAY })]).received[11], 100);
});

test('預估照去年每股的金額乘現在的股數，賣光、下市、沒有匯率的不估', () => {
  const last = [dividend({ date: '2025-12-10', cash_dividend: 900 })];
  // 去年 12 月有 100 股，現在 250 股。
  const trades = [trade({ date: '2025-01-05', shares: 100 }), trade({ id: 'u', date: '2026-03-05', shares: 150 })];
  const of = (fields: Partial<Holding>, rows = last) => dividendYear({ year: 2026, today: TODAY, dividends: rows, stocks: [stock(fields)], trades });
  assert.equal(of({ totalShares: 250 }).estimated[11], 2250);
  for (const fields of [{ totalShares: 0 }, { totalShares: 250, delisted: true }, { totalShares: 250, currency: 'USD', fxRateToTwd: 1 }]) assert.equal(of(fields).totalEstimated, 0);
  assert.equal(of({ totalShares: 250 }, [dividend({ date: '2025-11-10' })]).totalEstimated, 0); // 已經過去的月份
  assert.equal(dividendYear({ year: 2025, today: TODAY, dividends: last, stocks: [stock({ totalShares: 250 })], trades }).totalEstimated, 0);
});

test('外幣股利沒有匯率時不算進去，也不會當成台幣', () => {
  const rows = [dividend({ cash_dividend: 10, currency: 'USD' })], trades = [trade({})];
  assert.deepEqual(dividendYear({ year: 2026, today: TODAY, dividends: rows, stocks: [stock({ currency: 'USD', fxRateToTwd: 1 })], trades }).missingRates, ['USD']);
  assert.equal(dividendYear({ year: 2026, today: TODAY, dividends: rows, stocks: [stock({ currency: 'USD', fxRateToTwd: 32.15 })], trades }).totalReceived, 322);
});
