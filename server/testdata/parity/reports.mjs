// 報表與儀表板的完整比對。先在登入者的個人帳本建立一組資料，再讀各種期間、幣別與資訊看板。
// 放在 investments 組：core 的請求數快到限流上限，而且只有這一組有股價替身。
// 時鐘固定不動，日期以台北今天為準往前推，跨月和跨年執行時也成立。

const today = new Date(Date.now() + 8 * 3600_000).toISOString().slice(0, 10);
const monthsAgo = (n, day = '10') => {
  const date = new Date(Date.UTC(Number(today.slice(0, 4)), Number(today.slice(5, 7)) - 1 - n, 1));
  return date.toISOString().slice(0, 8) + day;
};
const month = (n) => monthsAgo(n).slice(0, 7);

export function withReportChecks(request) {
  const cookie = { Cookie: request.headers.Cookie };
  // 每站的識別碼不同，要先存下來才能對照。
  const post = (name, path, body, save = 'rep_' + name.replaceAll('-', '_'), expectStatus = 201, more = {}) => ({
    name: 'reports/seed-' + name, method: 'POST', path: '/api/' + path, expectStatus, body,
    headers: { ...cookie, Origin: '{{base}}' }, save: { [save]: '/id', ...more },
  });
  const get = (name, path, expect = {}, expectStatus = 200, headers = cookie) => ({
    name: 'reports/' + name, method: 'GET', path: '/api/' + path, headers, expectStatus, expect,
  });
  const csv = (name, query, expect, headers = cookie) => ({
    name: 'reports/export-' + name, method: 'GET', path: '/api/reports/export' + query, headers, expectStatus: 200, sheet: 'csv', expect,
  });
  const category = (key, name, type, extra = {}) =>
    post('category-' + key, 'categories', { name, type, color: '#336699', ...extra }, 'rep_' + key, 200);
  const account = (key, body) => post('account-' + key, 'accounts', { initialBalance: 0, currency: 'TWD', ...body }, 'rep_' + key);
  const entry = (key, amount, date, categoryKey, extra = {}, more = {}) => post('transaction-' + key, 'transactions', {
    type: 'expense', amount, originalAmount: amount, currency: 'TWD', date, note: '報表比對',
    categoryId: categoryKey ? `{{rep_${categoryKey}}}` : '', accountId: '{{rep_bank}}', ...extra,
  }, undefined, 201, more);
  const recurring = (key, body) => post('recurring-' + key, 'recurring', {
    type: 'expense', accountId: '{{rep_bank}}', categoryId: '{{rep_bus}}', frequency: 'monthly', currency: 'TWD', startDate: '2030-01-31', ...body,
  }, undefined, 200);
  const trade = (key, stock, body) => post('trade-' + key, 'stock-transactions', { stockId: `{{rep_${stock}}}`, type: 'buy', fee: 20, tax: 0, ...body });

  return [
    request,
    category('food', '比對餐飲', 'expense'),
    category('lunch', '比對午餐', 'expense', { parentId: '{{rep_food}}' }),
    category('fund', '比對 ETF', 'expense', { parentId: '{{rep_food}}' }),
    category('travel', '比對交通', 'expense'),
    category('bus', '比對公車', 'expense', { parentId: '{{rep_travel}}' }),
    category('earned', '比對收入', 'income'),
    category('salary', '比對薪資', 'income', { parentId: '{{rep_earned}}' }),
    account('bank', { name: '比對銀行', category: 'bank', initialBalance: 1000.55 }),
    account('usd', { name: '比對美元', category: 'bank', initialBalance: 12, currency: 'USD' }),
    account('card', { name: '比對信用卡', category: 'credit_card', overseasFeeRate: 1.5 }),
    // 時鐘固定時同一天的交易沒有先後，所以每天一筆。外幣消費會多一筆手續費，放在最前面。
    // 每月 1 日只會比較上月 1 日，當天須有計入統計的交易。
    entry('foreign', 20, monthsAgo(1, '01'), 'lunch', { currency: 'USD', originalAmount: 20, fxRate: 31.5, accountId: '{{rep_card}}' }, { rep_fee: '/feeId' }),
    entry('dollars', 10, monthsAgo(1, '03'), 'salary', { type: 'income', currency: 'USD', originalAmount: 10, fxRate: 31.5, accountId: '{{rep_usd}}' }),
    entry('fund', 260, monthsAgo(1, '04'), 'fund'),
    entry('hidden', 9999, monthsAgo(1, '05'), 'bus', { excludeFromStats: true }),
    entry('bus', 80, monthsAgo(1, '06'), 'bus'),
    entry('none', 35, monthsAgo(1, '07'), ''),
    entry('lunch', 120, monthsAgo(1, '08'), 'lunch'),
    entry('salary', 50000, monthsAgo(1, '09'), 'salary', { type: 'income' }),
    entry('today', 45, today, 'lunch'),
    entry('older', 75, monthsAgo(2, '28'), 'bus'),
    entry('year', 640, monthsAgo(13), 'lunch'),
    recurring('rent', { amount: 18000, note: '房租' }),
    recurring('pay', { type: 'income', amount: 52000, categoryId: '{{rep_salary}}', note: '薪水' }),
    recurring('card', { amount: 390, accountId: '{{rep_card}}', note: '不是銀行帳戶' }),
    post('goal', 'goals', { name: '落後的目標', accountId: '{{rep_usd}}', targetAmount: 900000, targetDate: '2035-01-01' }),
    post('stock-tw', 'stocks', { market: 'TW', symbol: '0050', name: '比對台股', stockType: 'etf' }, 'rep_tw'),
    trade('tw', 'tw', { shares: 1000, price: 100, date: monthsAgo(3) }),
    trade('tw-sell', 'tw', { type: 'sell', shares: 400, price: 130, tax: 52, date: monthsAgo(1) }),
    post('stock-us', 'stocks', { market: 'US', symbol: 'AAPL', name: '比對美股', stockType: 'stock' }, 'rep_us'),
    trade('us', 'us', { shares: 2, price: 200.5, fee: 1, date: monthsAgo(2) }),

    // 外幣消費 630 元加手續費 9 元，兩筆都算在午餐；不列入統計的 9,999 元不計。
    get('dashboard', 'dashboard', { '/yearMonth': month(0), '/income': 0, '/expense': 45, '/net': -45, '/todayExpense': 45,
      '/comparison/available': true, '/cashOutlook/includedScheduleCount': 2, '/portfolioHealth/unavailableReason': 'mixedCurrencies' }),
    get('dashboard-previous', 'dashboard?yearMonth=' + month(1), { '/income': 50315, '/expense': 1134, '/net': 49181,
      '/comparison/window/mode': 'fullMonth', '/attention/uncategorizedTransactionCount': 1 }),
    get('dashboard-empty', 'dashboard?yearMonth=2001-02', { '/income': 0, '/comparison/previousTransactionCount': 0 }),
    get('dashboard-future', 'dashboard?yearMonth=9999-12', { '/comparison/window': null }),
    get('dashboard-unknown', 'dashboard?yearMonth=2026-13', { '/yearMonth': month(0) }),
    get('dashboard-shared', 'dashboard', {}, 200, request.headers),

    get('month', 'reports', { '/total': 45, '/periodStart': monthsAgo(0, '01') }),
    get('income', 'reports?type=income&from=' + monthsAgo(1, '01'), { '/total': 50315, '/periodEnd': today }),
    get('until', 'reports?to=' + monthsAgo(1), { '/total': 1134, '/periodStart': monthsAgo(1, '01'),
      '/categoryBreakdown/0/total': 759, '/categoryBreakdown/0/parentName': '比對餐飲' }),
    get('years', `reports?from=${monthsAgo(14)}&to=${today}`, { '/total': 1894 }),
    get('transfers', 'reports?type=transfer_in', { '/total': 0, '/categoryBreakdown': [] }),
    get('reversed', 'reports?from=2026-02-02&to=2026-02-01', { '/error': '起始日不可晚於結束日' }, 400),
    get('odd-dates', 'reports?from=abc&to=%E6%97%A5', { '/total': 0 }),
    get('currency-empty', 'reports?baseCurrency=', { '/currency/source': 'identity', '/total': 45 }),
    get('currency-jpy', `reports?baseCurrency=jpy&from=${monthsAgo(14)}`, { '/currency/baseCurrency': 'JPY', '/currency/source': 'default' }),
    get('currency-usd', 'reports?baseCurrency=%20usd', { '/currency/baseCurrency': 'USD' }),
    get('currency-unavailable', 'reports?baseCurrency=ZMW', { '/code': 'RateUnavailable', '/baseCurrency': 'ZMW' }, 400),
    get('currency-invalid', 'reports?baseCurrency=x&include=infoBoard', { '/code': 'InvalidCurrency' }, 400),

    // 第一次向證交所的替身補抓月結收盤價，第二次使用快取。選了共用帳本仍是登入者自己的資料。
    get('board', 'reports?include=infoBoard', { '/infoBoard/hasRecordedData': true, '/infoBoard/sections/0/title': '資產市值', '/total': 45 }),
    get('board-cached', 'reports?include=infoBoard&baseCurrency=USD', { '/infoBoard/sections/2/rows/0/item': '比對信用卡' }, 200, request.headers),
    csv('previous', `?from=${monthsAgo(1, '01')}&to=${monthsAgo(1)}`, { '/rows/1/4': '比對午餐', '/rows/1/5': '759', '/rows/5/4': '合計', '/rows/5/5': '1134' }),
    csv('income-usd', `?type=income&baseCurrency=usd&from=${monthsAgo(1, '01')}`, { '/rows/1/2': '收入', '/rows/1/6': 'USD' }),
    csv('odd', '?type=transfer_in&from=abc&to=%E6%97%A5', { '/rows/1/2': '支出', '/rows/1/5': '45' }),
    csv('shared', '', { '/rows/0/0': '期間起始' }, request.headers),
    get('export-reversed', 'reports/export?from=2026-02-02&to=2026-02-01', { '/error': '起始日不可晚於結束日' }, 400),
    get('export-unavailable', 'reports/export?baseCurrency=ZMW', { '/code': 'RateUnavailable', '/baseCurrency': 'ZMW' }, 400),
    // Go 的手續費刻意比主要交易晚一毫秒，讀完就連同手續費一起刪除，資料庫才能逐列比對。
    { name: 'reports/remove-foreign', method: 'DELETE', path: '/api/transactions/{{rep_transaction_foreign}}', headers: { ...cookie, Origin: '{{base}}' }, expectStatus: 200, expect: { '/ok': true } },
  ];
}
