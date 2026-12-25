import assert from 'node:assert/strict';
import test from 'node:test';
import { ApiResponseError } from '../../lib/clientApi.ts';
import { chartPoints, monthsBefore, periodStart } from '../../components/features/stocks/portfolio/chart.ts';
import {
  asPortfolio, dayGainOf, dayName, firstToShow, parseSort, profitOf, rateOf, realizedOf, shareOf, sortHoldings, staleSince, totalRateOf, totalReturnOf, totalsOf, writeSort, type Dividend, type Holding, type Trade,
} from '../../components/features/stocks/shared/model.ts';
import { createSaveOnce } from '../../components/features/stocks/shared/saveOnce.ts';
import { bodyOf, checkDraft, draftOf, emptyDraft, isSameTrade, previewOf } from '../../components/features/stocks/shared/tradeDraft.ts';
import { estimateFee, estimateTax, investedIn, parseNumber, previewSale, saleProfits, sellable } from '../../components/features/stocks/shared/tradeMath.ts';

const SETTINGS = { feeRate: 0.001425, feeDiscount: 1, feeMinLot: 20, feeMinOdd: 1, sellTaxRateStock: 0.003, sellTaxRateEtf: 0.001, sellTaxRateWarrant: 0.001, sellTaxMin: 1 };
const holding = (patch: Partial<Holding>): Holding => ({
  id: patch.symbol ?? 'a', symbol: 'A', name: patch.symbol ?? 'A', market: 'TW', currency: 'TWD', stockType: 'stock', delisted: false, totalShares: 10, currentPrice: 12, avgCost: 10,
  totalCost: 100, totalCostTwd: 100, marketValue: 120, marketValueTwd: 120, estSellFee: 1, estSellTax: 1, estimatedNet: 118, estimatedProfit: 18, estimatedProfitTwd: 18, returnRate: 18,
  realizedPL: 0, totalDividend: 0, totalDividendTwd: 0, fxRateToTwd: 1, ...patch,
});
const trade = (id: string, type: 'buy' | 'sell', date: string, shares: number, price: number, patch: Partial<Trade> = {}): Trade =>
  ({ id, stock_id: 's', type, date, shares, price, fee: 0, tax: 0, created_at: Number(id.replace(/\D/g, '')), ...patch });
const summary = { totalMarketValue: 0, totalCost: 0, totalDividendTwd: 7 };

test('總報酬等於帳面加已賣出加已領股利；沒有股價或匯率的不算進去，也不會變成賠光', () => {
  const stocks = [
    holding({ symbol: 'A', realizedPL: 5 }),
    holding({ symbol: 'B', currentPrice: 0, estimatedProfit: -100, estimatedProfitTwd: -100, marketValueTwd: 0 }),
    holding({ symbol: 'C', market: 'US', currency: 'USD', fxRateToTwd: 1 }),
    holding({ symbol: 'D', totalShares: 0, realizedPL: 30 }),
  ];
  const totals = totalsOf({ stocks, portfolioSummary: summary });
  assert.deepEqual({ ...totals }, { value: 120, cost: 100, book: 18, bookRate: 18, realized: 35, dividends: 7, total: 60, held: 3, unpriced: 1, unrated: 1, day: null, dayPercent: null, dayUnknown: 3 });
  assert.equal(profitOf(stocks[1]), null);
  assert.equal(rateOf(stocks[1]), null);
  // 伺服器有給台幣的已賣出損益時用伺服器的。
  assert.equal(totalsOf({ stocks, portfolioSummary: { ...summary, realizedTwd: 40 } }).total, 65);
});

test('外幣賣過但不知道台幣損益時，總報酬是不知道，不會拿美元當台幣加', () => {
  const us = holding({ currency: 'USD', market: 'US', fxRateToTwd: 32, realizedPL: 10 });
  assert.equal(realizedOf(us), null);
  assert.equal(totalReturnOf(us), null);
  assert.equal(totalsOf({ stocks: [us], portfolioSummary: summary }).total, null);
  assert.equal(realizedOf({ ...us, realizedPLTwd: 320 }), 320);
  assert.equal(realizedOf({ ...us, realizedPL: 0 }), 0);
});

test('外幣沒有匯率時，伺服器用 1 換算的漲跌、已賣出和股利都不能算進台幣', () => {
  const tw = holding({ symbol: 'A', dayChange: 1, dayChangePercent: 9 });
  const us = holding({ symbol: 'B', market: 'US', currency: 'USD', fxRateToTwd: 1, dayChange: 2, dayChangePercent: 5, dayGainTwd: 20, realizedPL: 10, realizedPLTwd: 10, totalDividend: 3, totalDividendTwd: 3 });
  const reply = { ...summary, realizedTwd: 10, dayChangeTwd: 30, dayChangePercent: 7, dayChangeComplete: true };
  const totals = totalsOf({ stocks: [tw, us], portfolioSummary: reply });
  assert.deepEqual([totals.day, totals.dayPercent, totals.dayUnknown], [10, null, 1]);
  assert.deepEqual([totals.realized, totals.dividends, totals.total], [null, null, null]);
  assert.deepEqual([realizedOf(us), totalReturnOf(us)], [null, null]);
  assert.equal(totalsOf({ stocks: [us], portfolioSummary: reply }).day, null);
  // 不知道混進多少時不猜，不拿每股漲跌乘股數。
  assert.equal(totalsOf({ stocks: [tw, { ...us, dayGainTwd: null }], portfolioSummary: reply }).day, null);
  const rated = totalsOf({ stocks: [tw, { ...us, fxRateToTwd: 32 }], portfolioSummary: reply });
  assert.deepEqual([rated.day, rated.dayPercent, rated.dayUnknown, rated.realized], [30, 7, 0, 10]);
});

test('今天賺賠用伺服器算好的，不知道就是不知道；下市的不算少一檔', () => {
  const bought = holding({ dayChange: 5, dayChangePercent: 50, dayGainTwd: 20 });
  assert.equal(dayGainOf(bought), 20);
  assert.equal(dayGainOf({ ...bought, dayGainTwd: null }), null);
  assert.equal(dayGainOf({ ...bought, currentPrice: 0 }), null);
  assert.equal(dayGainOf(holding({ ...bought, currency: 'USD', fxRateToTwd: 1 })), null);
  assert.equal(totalsOf({ stocks: [bought, holding({ symbol: 'B', delisted: true })], portfolioSummary: { ...summary, dayChangeTwd: 20 } }).dayUnknown, 0);
});

test('含股利報酬率、占比和電腦先看哪一檔', () => {
  const stock = holding({ estimatedProfit: 18, realizedPL: 5, totalDividend: 7 });
  assert.equal(totalRateOf(stock, 200), 15);
  assert.equal(totalRateOf(stock, 0), null);
  assert.equal(totalRateOf({ ...stock, currentPrice: 0 }, 200), null);
  assert.equal(totalRateOf({ ...stock, totalShares: 0, currentPrice: 0 }, 200), 6);
  assert.equal(shareOf(stock, 480), 25);
  assert.equal(shareOf(stock, null), null);
  const us = holding({ symbol: 'US', market: 'US', currency: 'USD', fxRateToTwd: 32, marketValueTwd: 999 });
  assert.equal(firstToShow([us, stock])?.symbol, 'A');
  assert.equal(firstToShow([us])?.symbol, 'US');
  assert.equal(firstToShow([]), undefined);
});

test('全部沒有股價時市值是不知道；一檔都沒有持股時是 0', () => {
  const none = totalsOf({ stocks: [holding({ currentPrice: 0 })], portfolioSummary: summary });
  assert.deepEqual([none.value, none.book, none.total], [null, null, null]);
  const sold = totalsOf({ stocks: [holding({ totalShares: 0, realizedPL: 3 })], portfolioSummary: summary });
  assert.deepEqual([sold.value, sold.book, sold.total], [0, 0, 10]);
});

test('回應不是持股資料時不當成沒有持股', () => {
  assert.equal(asPortfolio({}), null);
  assert.equal(asPortfolio(null), null);
  assert.equal(asPortfolio([]), null);
  assert.ok(asPortfolio({ stocks: [], portfolioSummary: summary }));
});

test('排序：不知道的永遠在最後，再按一次反過來，記得住', () => {
  const stocks = [holding({ symbol: 'A', marketValueTwd: 1 }), holding({ symbol: 'B', currentPrice: 0 }), holding({ symbol: 'C', marketValueTwd: 9 })];
  const order = (text: string) => sortHoldings(stocks, parseSort(text)).map((stock) => stock.symbol).join('');
  assert.equal(order('value'), 'CAB');
  assert.equal(order('value:reverse'), 'ACB');
  assert.equal(order('壞掉的內容'), 'CAB');
  assert.equal(writeSort(parseSort('day:reverse')), 'day:reverse');
});

test('日期寫法：今天、這一週寫星期、更早寫日期，跨年寫年份', () => {
  assert.deepEqual(dayName('2026-12-24', '2026-12-24'), { kind: 'today' });
  assert.deepEqual(dayName('2026-12-25', '2026-12-27'), { kind: 'weekday', day: 5 });
  assert.deepEqual(dayName('2026-12-17', '2026-12-24'), { kind: 'date', text: '12/17' });
  assert.deepEqual(dayName('2025-12-31', '2026-01-10'), { kind: 'date', text: '2025/12/31' });
});

test('股價太舊：別檔已有新的交易日，或超過五天；週末不算', () => {
  const day = (ms: number) => new Date(ms).toISOString().slice(0, 10);
  const old = holding({ symbol: 'A', quoteDate: '2026-12-22' }), fresh = holding({ symbol: 'B', quoteDate: '2026-12-24' });
  assert.equal(staleSince(old, [old, fresh], '2026-12-24', day), '2026-12-22');
  assert.equal(staleSince(old, [old], '2026-12-24', day), null);
  assert.equal(staleSince(holding({ quoteDate: '2026-12-18' }), [], '2026-12-21', day), null);
  assert.equal(staleSince(holding({ quoteDate: '2026-12-10' }), [], '2026-12-24', day), '2026-12-10');
  // 美股和台股的交易日不同，不互相比較。
  assert.equal(staleSince({ ...old, market: 'US' }, [fresh], '2026-12-24', day), null);
  assert.equal(staleSince(holding({ updatedAt: Date.UTC(2026, 11, 1) }), [], '2026-12-24', day), '2026-12-01');
});

test('輸入的數字：逗號與全形可以，負數、文字、空白不行', () => {
  assert.equal(parseNumber('1,234.5'), 1234.5);
  assert.equal(parseNumber('１２．５'), 12.5);
  for (const text of ['', ' ', '-1', '1e5', 'abc', '1.2.3', 'Infinity']) assert.equal(parseNumber(text), null, text);
});

test('手續費與稅：零股最低 1 元、整張最低 20 元、無條件捨去、ETF 與當沖稅率、美股不收', () => {
  const base = { market: 'TW', stockType: 'stock', symbol: '2330', date: '2026-12-24' } as const;
  assert.equal(estimateFee({ ...base, shares: 1, price: 10 }, SETTINGS), 1);
  assert.equal(estimateFee({ ...base, shares: 1000, price: 10 }, SETTINGS), 20);
  assert.equal(estimateFee({ ...base, shares: 80, price: 1465 }, SETTINGS), 167);
  assert.equal(estimateTax({ ...base, shares: 80, price: 1465 }, SETTINGS), 351);
  assert.equal(estimateTax({ ...base, shares: 1000, price: 100, dayTrade: true }, SETTINGS), 150);
  assert.equal(estimateTax({ ...base, shares: 1000, price: 100, stockType: 'etf', symbol: '0050' }, SETTINGS), 100);
  assert.equal(estimateTax({ ...base, shares: 1000, price: 100, stockType: 'etf', symbol: '00679B' }, SETTINGS), 0);
  assert.equal(estimateFee({ ...base, market: 'US', shares: 1.5, price: 200 }, SETTINGS), 0);
});

test('能賣幾股：看那一天，也不能讓後來的賣出變成賣超過', () => {
  const trades = [trade('t1', 'buy', '2026-01-10', 100, 10), trade('t2', 'sell', '2026-03-10', 60, 12), trade('t3', 'buy', '2026-05-10', 50, 11)];
  assert.deepEqual(sellable(trades, [], '2026-01-09'), { max: 0, held: 0, limitedLater: false });
  assert.deepEqual(sellable(trades, [], '2026-02-01'), { max: 40, held: 100, limitedLater: true });
  assert.deepEqual(sellable(trades, [], '2026-06-01'), { max: 90, held: 90, limitedLater: false });
  // 修改既有的賣出時，先把它拿掉再算。
  assert.equal(sellable(trades, [], '2026-03-10', 't2').max, 100);
  const dividend = { id: 'd1', stock_id: 's', date: '2026-07-01', cash_dividend: 0, stock_dividend_shares: 10 } as Dividend;
  assert.equal(sellable(trades, [dividend], '2026-08-01').max, 100, '只有股利紀錄的配股也算');
  assert.equal(sellable([...trades, trade('t4', 'buy', '2026-07-01', 10, 0, { linked_dividend_id: 'd1' })], [dividend], '2026-08-01').max, 100, '有對應的買進就不重複算');
});

test('賣出的賺賠：先買的先賣，手續費照比例分，扣掉賣出的費用與稅', () => {
  const trades = [trade('t1', 'buy', '2026-01-10', 100, 10, { fee: 20 }), trade('t2', 'buy', '2026-02-10', 100, 20, { fee: 20 })];
  const sale = previewSale(trades, [], { date: '2026-03-01', shares: 150, price: 30, fee: 6, tax: 13 });
  assert.deepEqual([sale.cost, sale.profit], [1000 + 20 + 1000 + 10, 4500 - 19 - 2030]);
  assert.equal(investedIn(trades), 3040);
});

test('整份清單的賺賠一次算完：和一筆一筆算的相同，一千筆也不會停住', () => {
  const dividends = [{ id: 'd1', stock_id: 's', date: '2026-02-03', cash_dividend: 0, stock_dividend_shares: 7 } as Dividend];
  const many = (count: number) => Array.from({ length: count }, (_, i) => trade(`t${i}`, i % 3 === 2 ? 'sell' : 'buy', `2026-0${1 + Math.floor((i * 8) / count)}-0${1 + (i % 9)}`, i % 3 === 2 ? 13 : 10, 10 + (i % 7) * 1.35, { fee: 3, tax: i % 3 === 2 ? 1 : 0 }));
  const few = many(90), profits = saleProfits(few, dividends), sales = few.filter((item) => item.type === 'sell');
  assert.equal(profits.size, sales.length);
  for (const sale of sales) {
    assert.equal(profits.get(sale.id), previewSale(few, dividends, { date: sale.date, shares: sale.shares, price: sale.price, fee: 3, tax: 1 }, sale.id).profit, sale.id);
  }
  const lots = many(1000), started = performance.now();
  assert.equal(saleProfits(lots, dividends).size, 333);
  const took = performance.now() - started;
  assert.ok(took < 150, `${Math.round(took)} 毫秒`);
});

test('表單檢查：賣超過、零股、沒有持股、價格 0、壞掉的手續費', () => {
  const stock = { market: 'TW', symbol: '2330', stockType: 'stock' } as const;
  const sell = { ...emptyDraft('sell', '2026-12-24'), shares: '101', price: '10' };
  const room = { max: 100, held: 100, limitedLater: false };
  assert.equal(checkDraft(sell, stock, room).shares, 'over');
  assert.equal(checkDraft({ ...sell, shares: '100' }, stock, room).shares, undefined);
  assert.equal(checkDraft(sell, stock, { ...room, max: 0 }).shares, 'none');
  assert.equal(checkDraft({ ...sell, shares: '1.5' }, stock, room).shares, 'whole');
  assert.equal(checkDraft({ ...sell, shares: '1.5' }, { ...stock, market: 'US' }, room).shares, undefined);
  assert.equal(checkDraft({ ...sell, price: '0' }, stock, room).price, 'price');
  assert.equal(checkDraft({ ...sell, fee: 'x' }, stock, room).fee, 'fee');
  const free = trade('t1', 'buy', '2026-12-24', 10, 0);
  assert.equal(checkDraft({ ...emptyDraft('buy', '2026-12-24'), shares: '10', price: '0' }, stock, room, free).price, undefined);
});

test('試算：買進合計含手續費，賣出是拿回的錢；賣超過時不寫賺賠', () => {
  const stock = { market: 'TW', symbol: '2330', stockType: 'stock' } as const, records = { trades: [trade('t1', 'buy', '2026-01-10', 100, 10)], dividends: [] };
  const buy = previewOf({ ...emptyDraft('buy', '2026-12-24'), shares: '80', price: '1465' }, stock, SETTINGS, records);
  assert.deepEqual([buy.amount, buy.fee, buy.total, buy.left], [117200, 167, 117367, 180]);
  const draft = { ...emptyDraft('sell', '2026-12-24'), shares: '40', price: '20' };
  const sell = previewOf(draft, stock, SETTINGS, records);
  assert.deepEqual([sell.amount, sell.fee, sell.tax, sell.total, sell.left, sell.sale?.profit], [800, 1, 2, 797, 60, 397]);
  assert.equal(previewOf({ ...draft, shares: '400' }, stock, SETTINGS, records).sale, null);
  assert.equal(previewOf(draft, stock, null, records).total, null, '讀不到費率時不猜');
  assert.equal(previewOf({ ...draft, fee: '5' }, stock, SETTINGS, records).fee, 5);
});

test('修改時：自動算的手續費留空白，自己填過的留著', () => {
  const stock = { market: 'TW', symbol: '2330', stockType: 'stock' } as const;
  assert.equal(draftOf(trade('t1', 'buy', '2026-01-10', 80, 1465, { fee: 167 }), stock, SETTINGS).fee, '');
  assert.equal(draftOf(trade('t1', 'buy', '2026-01-10', 80, 1465, { fee: 50 }), stock, SETTINGS).fee, '50');
  assert.equal(draftOf(trade('t1', 'buy', '2026-01-10', 80, 1465, { fee: 167 }), stock, null).fee, '167');
  const body = bodyOf({ ...emptyDraft('buy', '2026-01-10'), shares: '80', price: '1,465', tax: '9' }, 's', true);
  assert.deepEqual(body, { stockId: 's', type: 'buy', date: '2026-01-10', shares: 80, price: 1465, accountId: null, note: '', dayTrade: false });
  const same = trade('t9', 'buy', '2026-01-10', 80, 1465);
  assert.equal(isSameTrade(same, body, new Set()), true);
  assert.equal(isSameTrade(same, body, new Set(['t9'])), false, '原本就有的不算');
});

test('走勢圖期間：月底、今年、全部最多 60 個月；現價比最後一根新才補', () => {
  assert.equal(monthsBefore('2026-03-31', 1), '2026-02-28');
  assert.equal(monthsBefore('2026-01-15', 3), '2025-10-15');
  assert.equal(periodStart('ytd', '2026-12-24', '2020-01-01'), '2026-01-01');
  assert.equal(periodStart('all', '2026-12-24', '2026-05-08'), '2026-05-01');
  assert.equal(periodStart('all', '2026-12-24', '2010-01-01'), '2022-01-01');
  const candles = [{ date: '2026-12-22', close: 10 }, { date: '2026-12-23', close: 11 }];
  assert.deepEqual(chartPoints(candles, '2026-12-23', { date: '2026-12-24', close: 12 }), { dates: ['2026-12-23', '2026-12-24'], values: [11, 12] });
  assert.deepEqual(chartPoints(candles, '2026-12-01', { date: '2026-12-23', close: 12 }).values, [10, 11]);
});

// ── 存檔 ──
const once = () => createSaveOnce({ online: () => true, wait: async () => {} });
const lost = async () => { throw new TypeError('Failed to fetch'); };
/** 假的帳本：認得 clientRef，late 裡的那一筆要等到下次送出前才寫好。 */
function book() {
  const rows = new Map<string, { id: string; content: string }>();
  const row = (id: string) => [...rows.values()].find((item) => item.id === id);
  return {
    rows,
    get contents() { return [...rows.values()].map((item) => item.content); },
    async send(ref: string, content: string) {
      const old = rows.get(ref);
      if (old) return { id: old.id, inserted: false };
      rows.set(ref, { id: `r${rows.size + 1}`, content });
      return { id: rows.get(ref)!.id, inserted: true };
    },
    async update(id: string, content: string) {
      const old = row(id);
      if (!old) throw new ApiResponseError(404, '交易紀錄不存在');
      old.content = content;
      return { ok: true };
    },
    find: async (content: string) => [...rows.values()].find((item) => item.content === content)?.id ?? null,
  };
}
const never = async () => { throw new Error('不該送出'); };

test('存檔沒收到回應：清單裡有就是存好了，不會再送', async () => {
  const save = once();
  assert.deepEqual(await save.save({ send: lost, find: async () => 'x1', update: never }), { status: 'saved', id: 'x1', earlier: true });
  assert.equal(save.unsure, false);
});

test('504 與不是 JSON 的 200 都算不確定，查不到清單時不能說存好或沒存', async () => {
  for (const send of [async () => { throw new ApiResponseError(504, '逾時'); }, async () => ({})]) {
    const save = once();
    assert.deepEqual(await save.save({ send, find: lost, update: never }), { status: 'unsure' });
    assert.equal(save.unsure, true);
    assert.deepEqual(await save.check(), { status: 'unsure' });
  }
});

test('不確定之後再按：先查清單，上次其實存好了就不再送第二次', async () => {
  const save = once();
  let sent = 0, listed: string | null = null, changed = '';
  const record = { send: async () => { sent += 1; throw new ApiResponseError(504, '逾時'); }, find: async () => listed, update: async (id: string) => { changed = id; return { ok: true }; } };
  assert.deepEqual(await save.save(record), { status: 'absent' });
  assert.equal(save.tied, true);
  listed = 'late';
  assert.deepEqual(await save.save(record), { status: 'saved', id: 'late', earlier: true });
  assert.deepEqual([sent, changed, save.tied], [1, 'late', false]);
});

test('伺服器拒絕時照實丟出，沒有網路時說沒有送出', async () => {
  await assert.rejects(once().save({ send: async () => { throw new ApiResponseError(400, '賣出股數超過持股'); }, find: async () => null, update: never }), /超過持股/);
  const offline = createSaveOnce({ online: () => false, wait: async () => {} });
  assert.deepEqual(await offline.save({ send: lost, find: async () => null, update: never }), { status: 'offline' });
  assert.equal(offline.tied, false);
});

test('第一筆在改過內容、再送的那一刻才寫好：只有一筆，而且是現在的內容', async () => {
  const save = once(), ledger = book();
  let late = '';
  const first = { send: async (ref: string) => { late = ref; throw new ApiResponseError(504, '逾時'); }, find: () => ledger.find('買 20 股'), update: (id: string) => ledger.update(id, '買 20 股') };
  assert.deepEqual(await save.save(first), { status: 'absent' });
  const second = {
    send: async (ref: string) => { await ledger.send(late, '買 20 股'); assert.equal(ref, late); return ledger.send(ref, '買 30 股'); },
    find: () => ledger.find('買 30 股'), update: (id: string) => ledger.update(id, '買 30 股'),
  };
  assert.deepEqual(await save.save(second), { status: 'saved', id: 'r1', earlier: true });
  assert.deepEqual(ledger.contents, ['買 30 股']);
  // 同一個表單之後再存，是另一筆。
  assert.deepEqual(await save.save({ ...second, send: (ref) => ledger.send(ref, '買 5 股') }), { status: 'saved', id: 'r2', earlier: false });
  assert.deepEqual(ledger.contents, ['買 30 股', '買 5 股']);
});

test('換成現在的內容時沒收到回應要說不確定，再按一次會重做；那一筆已經刪掉就重新新增', async () => {
  const save = once(), ledger = book();
  let ref = '', broken = true;
  assert.deepEqual(await save.save({ send: async (value) => { ref = value; throw new TypeError('Failed to fetch'); }, find: async () => null, update: never }), { status: 'absent' });
  await ledger.send(ref, '舊');
  const record = { send: (value: string) => ledger.send(value, '新'), find: () => ledger.find('新'), update: async (id: string) => { const reply = await ledger.update(id, '新'); if (broken) throw new ApiResponseError(504, '逾時'); return reply; } };
  assert.deepEqual(await save.save(record), { status: 'changing' });
  broken = false;
  assert.deepEqual(await save.save(record), { status: 'saved', id: 'r1', earlier: true });
  assert.deepEqual(ledger.contents, ['新']);

  const again = once(), other = book();
  let once2 = '';
  await again.save({ send: async (value) => { once2 = value; await other.send(value, '甲'); throw new TypeError('Failed to fetch'); }, find: async () => null, update: never });
  const gone = { send: (value: string) => { if (value === once2 && other.rows.size) return Promise.resolve({ id: 'r1', inserted: false }); return other.send(value, '乙'); }, find: async () => null, update: async (id: string) => { other.rows.clear(); return other.update(id, '乙'); } };
  assert.deepEqual(await again.save(gone), { status: 'absent' });
  assert.deepEqual(await again.save({ ...gone, update: never }), { status: 'saved', id: 'r1', earlier: false });
  assert.deepEqual(other.contents, ['乙']);
});
