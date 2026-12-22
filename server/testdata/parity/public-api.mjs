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
