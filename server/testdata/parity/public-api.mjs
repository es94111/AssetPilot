// Authenticate strictly by bearer token, including the read-only ledger member.
export function publicApi(group, read, write) {
  const missingLedger = { ledger: 'not-a-member', status: 404 };
  const badToken = { invalidSession: true, status: 401 };
  const bad = (body) => ({ body, status: 400 });
  const missing = (base) => ({ path: base + '/missing', status: 404 });
  group('getV1Me', 'GET', '/api/v1/me', {
    ...read, invalid: badToken, expect: { '/user/id': 'owner', '/token/name': 'parity-owner' },
  });
  group('getV1Ledgers', 'GET', '/api/v1/ledgers', { ...read, invalid: badToken });
  for (const [operation, path] of [
    ['getV1Accounts', 'accounts'], ['getV1Categories', 'categories'],
    ['getV1Tags', 'tags'], ['getV1Recurring', 'recurring'],
  ]) {
    group(operation, 'GET', '/api/v1/' + path, { ...read, invalid: missingLedger });
  }
  group('getV1Budgets', 'GET', '/api/v1/budgets?yearMonth=2026-11', {
    ...read, invalid: { path: '/api/v1/budgets?yearMonth=invalid', status: 400 },
  });
  group('getV1StatsSummary', 'GET', '/api/v1/stats/summary?from=2026-11-01&to=2026-11-30', {
    ...read, invalid: { path: '/api/v1/stats/summary?from=bad&to=2026-11-30', status: 400 },
    expect: { '/expense/total': 300, '/netTotal': -300 },
  });
  const accounts = '/api/v1/accounts';
  const account = { name: '測試現金', currency: 'TWD', category: 'cash', initialBalance: 500 };
  group('createV1Account', 'POST', accounts, {
    ...write, body: account, status: 201, save: { account: '/account/id' }, timestamps: ['/account/updatedAt'],
    invalid: bad({ ...account, initialBalance: 'bad' }), expect: { '/account/name': account.name },
  });
  group('updateV1Account', 'PATCH', accounts + '/{{account}}', {
    ...write, body: { name: '隨身現金' }, invalid: bad({ name: '' }), timestamps: ['/account/updatedAt'],
    expect: { '/account/name': '隨身現金', '/account/id': '{{account}}' },
  });
  const categories = '/api/v1/categories';
  const category = { name: '公車', type: 'expense', color: '#447799', parentId: '{{parent}}' };
  group('createV1Category', 'POST', categories, {
    ...write, body: category, status: 201, invalid: bad({ ...category, type: 'invalid' }),
    save: { category: '/category/id' }, expect: { '/category/parentId': '{{parent}}' },
  });
  group('updateV1Category', 'PATCH', categories + '/{{category}}', {
    ...write, body: { name: '公車票' }, invalid: bad({ name: '' }), expect: { '/category/name': '公車票' },
  });
  const tags = '/api/v1/tags';
  group('createV1Tag', 'POST', tags, {
    ...write, body: { name: '通勤', color: '#008800' }, invalid: bad({ name: '' }), status: 201, save: { tag: '/tag/id' },
  });
  group('updateV1Tag', 'PATCH', tags + '/{{tag}}', {
    ...write, body: { name: '日常通勤' }, invalid: bad({ color: 'bad' }), expect: { '/tag/name': '日常通勤' },
  });
  const tx = '/api/v1/transactions';
  const detail = tx + '/{{tx}}';
  const item = { type: 'expense', currency: 'TWD', amount: 35, date: '2026-11-18', note: '交通', accountId: '{{account}}' };
  group('createV1Transaction', 'POST', tx, {
    ...write, body: item, invalid: bad({ ...item, amount: 0 }), status: 201, save: { tx: '/transaction/id' },
    expect: { '/transaction/amount': 35, '/transaction/accountId': '{{account}}' },
  });
  group('getV1Transactions', 'GET', tx + '?dateFrom=2026-11-18&dateTo=2026-11-18', {
    ...read, invalid: { path: tx + '?dateFrom=bad', status: 400 }, timestamps: ['/transactions/0/updatedAt'],
    expect: { '/total': 1, '/transactions/0/id': '{{tx}}' },
  });
  group('getV1Transaction', 'GET', detail, {
    ...read, invalid: missing(tx), timestamps: ['/transaction/updatedAt'], expect: { '/transaction/note': '交通' },
  });
  group('updateV1Transaction', 'PATCH', detail, {
    ...write, body: { ...item, amount: 40, tagIds: ['{{tag}}'] }, invalid: bad({ ...item, tagIds: 'bad' }),
    timestamps: ['/transaction/updatedAt'], expect: { '/transaction/amount': 40 },
  });
  group('updateV1ExpenseCategory', 'PATCH', detail + '/category', {
    ...write, body: { categoryId: '{{category}}', expectedCategoryId: null },
    invalid: { body: { categoryId: '{{category}}', expectedCategoryId: 'stale' }, status: 409 },
    timestamps: ['/transaction/updatedAt'], expect: { '/transaction/categoryId': '{{category}}' },
  });
  // POST accepts a batch for suggestions but only reads transaction history.
  group('getV1BankBackfillCategorySuggestions', 'POST', tx + '/category-suggestions', {
    ...write, viewer: 200, body: { items: [{ key: 'ride', merchant: '公車', date: '2026-11-19' }] },
    invalid: bad({ items: [] }), expect: { '/items/0/key': 'ride' },
  });
  for (const [operation, base, id] of [
    ['deleteV1Transaction', tx, '{{tx}}'], ['deleteV1Tag', tags, '{{tag}}'],
    ['deleteV1Category', categories, '{{category}}'], ['deleteV1Account', accounts, '{{account}}'],
  ]) {
    group(operation, 'DELETE', base + '/' + id, { ...write, invalid: missing(base), expect: { '/ok': true } });
  }
}

// 接在改分類之後，這時帳戶、子分類、標籤與第一筆交易都在。最後刪掉自己建立的交易，
// 後面才刪得掉帳戶與分類。兩站的識別碼不同，同一天的先後無法比較，所以每筆的日期都不同，
// 也避開固定資料已經用掉的 11 月。
export function withPublicApiChecks(request) {
  const { headers } = request;
  const { 'X-Ledger-Id': ledger, ...personal } = headers;
  const tx = '/api/v1/transactions';
  const range = tx + '?dateFrom=2026-08-15&dateTo=2026-08-17';
  const step = (operation, name, method, path, expectStatus, more = {}) => ({
    name: operation + '/api01-' + name, method, path, headers, expectStatus, ...more,
  });
  const list = (name, path, more = {}) => step('getV1Transactions', name, 'GET', path, 200, {
    timestamps: ['/transactions/0/updatedAt'], ...more,
  });
  const badList = (name, query, field) => step('getV1Transactions', name, 'GET', tx + '?' + query, 400, {
    expect: { '/code': 'ValidationError', '/field': field },
  });
  // 舊結構的交易一定要有帳戶，Node 沒有指定帳戶會回 400。
  const place = process.env.TEST_SCHEMA === 'legacy' ? (own) => ({ accountId: own ? '{{personalFrom}}' : '{{account}}' }) : () => ({});
  const create = (name, body, more = {}) => step('createV1Transaction', name, 'POST', tx, 201, { body, ...more });
  const badCreate = (name, body, status, code, more = {}) => create(name, { type: 'expense', amount: 1, date: '2026-08-15', ...body }, {
    expectStatus: status, expect: { '/code': code }, ...more,
  });
  const foreign = { type: 'expense', amount: 1, originalAmount: '12.34', currency: 'usd', fxRate: 32.125, fxFee: '3.4', date: '2026-08-17',
    categoryId: '{{category}}', accountId: '{{account}}', note: 'Coffee 100%_\\', excludeFromStats: 1 };
  const remove = (name, id, more = {}) => step('deleteV1Transaction', name, 'DELETE', tx + '/{{' + id + '}}', 200, { expect: { '/ok': true }, ...more });
  return [
    request,
    { ...request, name: 'updateV1ExpenseCategory/api01-replay' },
    { ...request, name: 'updateV1ExpenseCategory/api01-parent', body: { categoryId: '{{parent}}', expectedCategoryId: null },
      expectStatus: 400, timestamps: undefined, expect: { '/field': 'categoryId' } },
    create('foreign', foreign, { save: { apiForeign: '/transaction/id' },
      expect: { '/transaction/amount': 396, '/transaction/currency': 'USD', '/transaction/excludeFromStats': true } }),
    create('income', { type: 'income', amount: '99.5', date: ' 2026-08-16 ', ...place() }, { save: { apiIncome: '/transaction/id' }, expect: { '/transaction/amount': 100 } }),
    create('plain', { type: 'expense', amount: 7, date: '2026-08-15', note: 'coffee', ...place() }, { save: { apiPlain: '/transaction/id' } }),
    // 個人帳本沒有填日期時，用帳本時區的今天。
    create('today', { type: 'income', amount: 1, ...place(true) }, { headers: personal, save: { apiToday: '/transaction/id' } }),
    remove('today', 'apiToday', { headers: personal }),
    badCreate('missing-category', { categoryId: 'missing', accountId: 'missing' }, 400, 'ValidationError'),
    badCreate('parent-category', { categoryId: '{{parent}}' }, 400, 'ValidationError'),
    badCreate('missing-account', { accountId: 'missing' }, 400, 'ValidationError'),
    badCreate('bad-rate', { currency: 'USD', fxRate: 0 }, 400, 'ValidationError'),
    badCreate('nul-note', { note: 'a\0b' }, 400, 'WriteFailed', { messages: ['/error'] }), // Node 會送出資料庫的原文
    list('page-1', range + '&limit=2', { save: { apiCursor: '/nextCursor' }, expect: { '/total': 3, '/transactions/1/id': '{{apiIncome}}' } }),
    list('page-2', range + '&limit=2&cursor={{apiCursor}}', { expect: { '/total': 3, '/nextCursor': null, '/transactions/0/id': '{{apiPlain}}' } }),
    list('wildcard', tx + '?q=%25_%5C', { expect: { '/total': 1, '/transactions/0/id': '{{apiForeign}}' } }),
    list('keyword', tx + '?q=COFFEE&limit=500', { expect: { '/total': 2 } }),
    list('children', range + '&categoryId={{parent}}', { expect: { '/total': 1, '/transactions/0/id': '{{apiForeign}}' } }),
    list('uncategorized', range + '&uncategorized=true&type=income', { expect: { '/total': 1 } }),
    badList('bad-cursor', 'cursor=e30', 'cursor'),
    badList('repeated', 'type=income&type=expense', 'type'),
    badList('bad-limit', 'limit=1e2', 'limit'),
    step('updateV1Transaction', 'stale', 'PATCH', tx + '/{{apiPlain}}', 409, {
      body: { type: 'expense', amount: 1, date: '2026-08-15', expectedUpdatedAt: 1 }, expect: { '/code': 'OptimisticLockConflict' } }),
    step('deleteV1Transaction', 'no-version', 'DELETE', tx + '/{{apiPlain}}?expectedUpdatedAt=', 400, { expect: { '/code': 'MissingExpectedUpdatedAt' } }),
    step('deleteV1Account', 'in-use', 'DELETE', '/api/v1/accounts/{{account}}', 422, { expect: { '/code': 'AccountInUse', '/referenceCount': 3 + 2 * Object.keys(place()).length } }),
    step('createV1Tag', 'duplicate', 'POST', '/api/v1/tags', 409, { body: { name: '日常通勤' }, expect: { '/code': 'TagNameDuplicate' } }),
    step('getV1StatsSummary', 'this-month', 'GET', '/api/v1/stats/summary', 200),
    step('getV1StatsSummary', 'personal', 'GET', '/api/v1/stats/summary', 200, { headers: personal }),
    step('getV1StatsSummary', 'reversed', 'GET', '/api/v1/stats/summary?from=2026-12-01&to=2026-11-01', 400, { expect: { '/field': 'from' } }),
    step('getV1Accounts', 'personal', 'GET', '/api/v1/accounts', 200, { headers: personal }),
    remove('foreign', 'apiForeign'), remove('income', 'apiIncome'), remove('plain', 'apiPlain'),
  ];
}
