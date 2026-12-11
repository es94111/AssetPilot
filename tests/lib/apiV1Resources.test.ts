// tests/lib/apiV1Resources.test.ts — 公開 API /api/v1 帳戶與分類端點測試（API 自動化）。
//
// 涵蓋：查詢帳戶清單／新增支付帳戶／查詢分類清單、scope 最小權限、帳本範圍防護
// （非成員 404 不揭露存在性、viewer 寫入 403）、輸入驗證（400/413）與
// 雙層速率限制（429 + Retry-After）。
// 需要真實 PostgreSQL（DATABASE_URL）；未設定時略過（與 apiTokenWebhook.test.ts 相同策略）。
// 執行方式：node --experimental-transform-types --import tests/setup/register.mjs tests/lib/apiV1Resources.test.ts
import assert from 'node:assert/strict';
import test, { after, beforeEach } from 'node:test';

const DB_URL = process.env.DATABASE_URL;

if (!DB_URL) {
  test('apiV1Resources（略過：未設定 DATABASE_URL，需搭配 PostgreSQL 執行完整驗證）', () => {});
} else {
  const { initDB, getDB, queryAll } = await import('../../lib/db.ts');
  after(() => { getDB().close(); });
  const { uid } = await import('../../lib/userDefaults.ts');
  const { createApiToken } = await import('../../lib/apiTokenAuth.ts');
  const { _resetApiRateLimitsForTests } = await import('../../lib/apiRateLimit.ts');
  const { NextRequest } = await import('next/server');
  const accountsRoute = await import('../../app/api/v1/accounts/route.ts');
  const categoriesRoute = await import('../../app/api/v1/categories/route.ts');
  const transactionsRoute = await import('../../app/api/v1/transactions/route.ts');
  const categorySuggestionsRoute = await import('../../app/api/v1/transactions/category-suggestions/route.ts');
  const transactionCategoryRoute = await import('../../app/api/v1/transactions/[id]/category/route.ts');
  const transactionRoute = await import('../../app/api/v1/transactions/[id]/route.ts');
  const categoryRoute = await import('../../app/api/v1/categories/[id]/route.ts');
  const accountRoute = await import('../../app/api/v1/accounts/[id]/route.ts');
  const tagsRoute = await import('../../app/api/v1/tags/route.ts');
  const tagRoute = await import('../../app/api/v1/tags/[id]/route.ts');
  const budgetsRoute = await import('../../app/api/v1/budgets/route.ts');
  const recurringRoute = await import('../../app/api/v1/recurring/route.ts');
  const statsRoute = await import('../../app/api/v1/stats/summary/route.ts');
  const ledgersRoute = await import('../../app/api/v1/ledgers/route.ts');
  const meRoute = await import('../../app/api/v1/me/route.ts');
  const webhooksRoute = await import('../../app/api/v1/webhooks/route.ts');
  const webhookRoute = await import('../../app/api/v1/webhooks/[id]/route.ts');
  const deliveriesRoute = await import('../../app/api/v1/webhooks/deliveries/route.ts');
  process.env.API_TOKEN_ENCRYPTION_KEY =
    process.env.API_TOKEN_ENCRYPTION_KEY || '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f';

  await initDB();
  beforeEach(() => _resetApiRateLimitsForTests());

  function createTestUser(userId: string): void {
    getDB().run(
      'INSERT INTO users (id, email, password_hash, display_name, created_at) VALUES (?,?,?,?,?)',
      [userId, `${userId}@test.local`, 'test', 'Test User', new Date().toISOString().slice(0, 10)],
    );
  }

  function cleanupUser(userId: string): void {
    getDB().run('DELETE FROM webhook_deliveries WHERE user_id = ?', [userId]);
    getDB().run('DELETE FROM webhook_subscriptions WHERE user_id = ?', [userId]);
    getDB().run('DELETE FROM transaction_tag_links WHERE user_id = ?', [userId]);
    getDB().run('DELETE FROM transaction_tags WHERE user_id = ?', [userId]);
    getDB().run('DELETE FROM budgets WHERE user_id = ?', [userId]);
    getDB().run('DELETE FROM recurring WHERE user_id = ?', [userId]);
    getDB().run('DELETE FROM transactions WHERE user_id = ?', [userId]);
    getDB().run('DELETE FROM accounts WHERE user_id = ?', [userId]);
    getDB().run('DELETE FROM categories WHERE user_id = ?', [userId]);
    getDB().run('DELETE FROM api_tokens WHERE user_id = ?', [userId]);
    getDB().run(
      'DELETE FROM ledger_members WHERE user_id = ? OR ledger_id IN (SELECT id FROM financial_ledgers WHERE owner_user_id = ?)',
      [userId, userId],
    );
    getDB().run('DELETE FROM financial_ledgers WHERE owner_user_id = ?', [userId]);
    getDB().run('DELETE FROM users WHERE id = ?', [userId]);
  }

  interface ReqOptions {
    method?: string;
    url?: string;
    body?: unknown;
    rawBody?: string;
    ip?: string;
    ledgerId?: string;
    token?: string | null;
  }

  function buildRequest(route: string, opts: ReqOptions = {}) {
    const headers: Record<string, string> = {};
    if (opts.token !== null) headers['authorization'] = `Bearer ${opts.token}`;
    if (opts.ip) headers['x-forwarded-for'] = opts.ip;
    const raw = opts.rawBody !== undefined ? opts.rawBody : opts.body !== undefined ? JSON.stringify(opts.body) : undefined;
    if (raw !== undefined) headers['content-type'] = 'application/json';
    const url = new URL(opts.url || `http://localhost${route}`);
    if (opts.ledgerId) url.searchParams.set('ledgerId', opts.ledgerId);
    return new NextRequest(url, {
      method: opts.method || (raw === undefined ? 'GET' : 'POST'),
      headers,
      ...(raw === undefined ? {} : { body: raw }),
    });
  }

  test('GET /api/v1/accounts 回傳帳戶清單與餘額（scope accounts:read）', async () => {
    const userId = 'test_v1acc_' + uid();
    createTestUser(userId);
    try {
      const token = createApiToken(userId, '帳戶讀寫', ['accounts:read', 'accounts:write']).token;

      const created = await accountsRoute.POST(buildRequest('/api/v1/accounts', {
        token, ip: '198.51.100.1',
        body: { name: '日常支出', category: 'bank', initialBalance: 1000, currency: 'TWD' },
      }));
      assert.equal(created.status, 201);
      const createdBody = await created.json();
      assert.equal(createdBody.account.name, '日常支出');
      assert.equal(createdBody.account.category, 'bank');
      assert.equal(createdBody.account.initialBalance, 1000);
      assert.equal(createdBody.account.isActive, true);

      const res = await accountsRoute.GET(buildRequest('/api/v1/accounts', { token, ip: '198.51.100.1' }));
      assert.equal(res.status, 200);
      const list = await res.json();
      assert.equal(list.accounts.length, 1);
      assert.equal(list.accounts[0].balance, 1000);
      assert.equal(list.accounts[0].twdBalance, 1000);
      assert.equal(list.accounts[0].statementClosingDay, null);

      // 唯讀 scope 無法寫入
      const readOnly = createApiToken(userId, '只讀', ['accounts:read']).token;
      const forbidden = await accountsRoute.POST(buildRequest('/api/v1/accounts', {
        token: readOnly, ip: '198.51.100.2', body: { name: '無權建立' },
      }));
      assert.equal(forbidden.status, 403);
      assert.equal((await forbidden.json()).code, 'InsufficientScope');
    } finally {
      cleanupUser(userId);
    }
  });

  test('POST /api/v1/accounts 信用卡完整欄位（含扣款銀行與結帳日）', async () => {
    const userId = 'test_v1cc_' + uid();
    createTestUser(userId);
    try {
      const token = createApiToken(userId, '信用卡', ['accounts:write', 'accounts:read']).token;
      const bankRes = await accountsRoute.POST(buildRequest('/api/v1/accounts', {
        token, ip: '198.51.100.3', body: { name: '扣款帳戶', category: 'bank' },
      }));
      const bankId = (await bankRes.json()).account.id;

      const res = await accountsRoute.POST(buildRequest('/api/v1/accounts', {
        token, ip: '198.51.100.3',
        body: {
          name: '萬里遊信用卡',
          category: 'credit_card',
          currency: 'TWD',
          statementClosingDay: 25,
          overseasFeeRate: 1.5,
          linkedBankId: bankId,
        },
      }));
      assert.equal(res.status, 201);
      const card = (await res.json()).account;
      assert.equal(card.category, 'credit_card');
      assert.equal(card.statementClosingDay, 25);
      assert.equal(card.overseasFeeRate, 1.5);
      assert.equal(card.linkedBankId, bankId);
    } finally {
      cleanupUser(userId);
    }
  });

  test('POST /api/v1/accounts 輸入驗證（400/413，含欄位回報）', async () => {
    const userId = 'test_v1valid_' + uid();
    createTestUser(userId);
    try {
      const token = createApiToken(userId, '驗證', ['accounts:write']).token;
      const post = (body: unknown, raw?: string) =>
        accountsRoute.POST(buildRequest('/api/v1/accounts', {
          token, ip: '198.51.100.4', ...(raw !== undefined ? { rawBody: raw } : { body }),
        }));

      const longName = await post({ name: 'x'.repeat(65) });
      assert.equal(longName.status, 400);
      const longNameBody = await longName.json();
      assert.equal(longNameBody.code, 'ValidationError');
      assert.equal(longNameBody.field, 'name');

      const badDay = await post({ name: '卡', category: 'credit_card', statementClosingDay: 99 });
      assert.equal(badDay.status, 400);
      assert.equal((await badDay.json()).field, 'statementClosingDay');

      const badFee = await post({ name: '卡', category: 'credit_card', overseasFeeRate: 200 });
      assert.equal(badFee.status, 400);
      assert.equal((await badFee.json()).field, 'overseasFeeRate');

      const badBank = await post({ name: '卡', category: 'credit_card', linkedBankId: 'nope' });
      assert.equal(badBank.status, 400);

      const badBalance = await post({ name: '帳戶', initialBalance: 'abc' });
      assert.equal(badBalance.status, 400);
      assert.equal((await badBalance.json()).field, 'initialBalance');

      const arrayBody = await post(undefined, '[]');
      assert.equal(arrayBody.status, 400);
      assert.equal((await arrayBody.json()).code, 'ValidationError');

      const malformed = await post(undefined, '{not json');
      assert.equal(malformed.status, 400);

      const huge = await post(undefined, JSON.stringify({ name: 'x'.repeat(70 * 1024) }));
      assert.equal(huge.status, 413);
      assert.equal((await huge.json()).code, 'PayloadTooLarge');

      // 全部被拒絕，不得寫入
      const rows = queryAll('SELECT id FROM accounts WHERE user_id = ?', [userId]);
      assert.equal(rows.length, 0);
    } finally {
      cleanupUser(userId);
    }
  });

  test('GET /api/v1/categories 回傳分類清單（scope categories:read）', async () => {
    const userId = 'test_v1cat_' + uid();
    createTestUser(userId);
    try {
      const parentId = uid();
      getDB().run(
        'INSERT INTO categories (id, user_id, name, type, color, sort_order, parent_id) VALUES (?,?,?,?,?,?,?)',
        [parentId, userId, '餐飲', 'expense', '#ff0000', 1, ''],
      );
      getDB().run(
        'INSERT INTO categories (id, user_id, name, type, color, sort_order, parent_id) VALUES (?,?,?,?,?,?,?)',
        [uid(), userId, '午餐', 'expense', '#00ff00', 2, parentId],
      );

      const token = createApiToken(userId, '分類讀取', ['categories:read']).token;
      const res = await categoriesRoute.GET(buildRequest('/api/v1/categories', { token, ip: '198.51.100.5' }));
      assert.equal(res.status, 200);
      const list = await res.json();
      assert.equal(list.categories.length, 2);
      assert.equal(list.categories[0].name, '餐飲');
      assert.equal(list.categories[0].parentId, null, '頂層分類 parentId 為 null');
      assert.equal(list.categories[1].parentId, parentId);
      assert.equal(list.categories[0].isDefault, false);

      // 缺 scope 403
      const noScope = createApiToken(userId, '無分類權限', ['transactions:read']).token;
      const forbidden = await categoriesRoute.GET(buildRequest('/api/v1/categories', { token: noScope, ip: '198.51.100.5' }));
      assert.equal(forbidden.status, 403);
    } finally {
      cleanupUser(userId);
    }
  });

  test('PATCH 支出分類保留交易內容、同步手續費，並防止覆蓋其他分類', async () => {
    const userId = 'test_v1tx_category_' + uid();
    const outsider = 'test_v1tx_outsider_' + uid();
    createTestUser(userId);
    createTestUser(outsider);
    try {
      const parent = uid();
      const lunch = uid();
      const dinner = uid();
      const income = uid();
      const addCategory = (id: string, name: string, type: string, parentId: string) =>
        getDB().run('INSERT INTO categories (id, user_id, name, type, parent_id) VALUES (?,?,?,?,?)',
          [id, userId, name, type, parentId]);
      addCategory(parent, '餐飲', 'expense', '');
      addCategory(lunch, '午餐', 'expense', parent);
      addCategory(dinner, '晚餐', 'expense', parent);
      addCategory(income, '收入子類', 'income', parent);

      const token = createApiToken(userId, '讀寫交易', ['transactions:read', 'transactions:write']).token;
      const readOnly = createApiToken(userId, '唯讀', ['transactions:read']).token;
      const stranger = createApiToken(outsider, '其他帳本', ['transactions:write']).token;
      const note = '測試餐廳｜信用卡末四碼 0000｜12:43｜中國信託消費通知';
      const created = await transactionsRoute.POST(buildRequest('/api/v1/transactions', {
        token,
        ip: '198.51.100.33',
        body: { type: 'expense', amount: 5, currency: 'USD', fxRate: 32, fxFee: 3, date: '2026-11-20', note },
      }));
      assert.equal(created.status, 201);
      const initial = (await created.json()).transaction;
      assert.equal(initial.categoryId, null);
      const readTransactions = async () => (await transactionsRoute.GET(
        buildRequest('/api/v1/transactions', { token, ip: '198.51.100.33' }),
      )).json();
      const before = (await readTransactions()).transactions[0];
      assert.equal(before.id, initial.id);

      const patchCategory = (body: unknown, authToken = token, id = initial.id) =>
        transactionCategoryRoute.PATCH(buildRequest('/api/v1/transactions/' + id + '/category', {
          token: authToken, method: 'PATCH', ip: '198.51.100.33', body,
        }), { params: Promise.resolve({ id }) });
      const choice = { categoryId: lunch, expectedCategoryId: null };
      assert.equal((await patchCategory(choice, readOnly)).status, 403);
      assert.equal((await patchCategory(choice, stranger)).status, 404);
      assert.equal((await patchCategory({ categoryId: lunch })).status, 400);
      assert.equal((await patchCategory({ ...choice, categoryId: parent })).status, 400);
      assert.equal((await patchCategory({ ...choice, categoryId: income })).status, 400);

      const updated = await patchCategory(choice);
      assert.equal(updated.status, 200);
      const updatedBody = await updated.json();
      assert.equal(updatedBody.transaction.id, initial.id);
      assert.equal(updatedBody.transaction.categoryId, lunch);
      const replay = await patchCategory(choice);
      assert.equal(replay.status, 200);
      assert.deepEqual(await replay.json(), updatedBody);
      const conflict = await patchCategory({ ...choice, categoryId: dinner });
      assert.equal(conflict.status, 409);
      assert.equal((await conflict.json()).code, 'CategoryConflict');

      assert.deepEqual((await readTransactions()).transactions, [
        { ...before, categoryId: lunch, updatedAt: updatedBody.transaction.updatedAt },
      ]);
      const fee = queryAll('SELECT id, category_id, amount FROM transactions WHERE linked_id = ? AND is_fx_fee = 1',
        [initial.id]);
      assert.equal(fee.length, 1);
      assert.equal(fee[0].category_id, lunch);
      assert.equal(Number(fee[0].amount), 3);
      assert.equal((await patchCategory(choice, token, fee[0].id)).status, 404);
    } finally {
      cleanupUser(outsider);
      cleanupUser(userId);
    }
  });

  test('補匯分類只使用消費日前 180 天的帳本歷史，保守套用一致分類', async () => {
    const userId = 'test_v1suggest_' + uid();
    createTestUser(userId);
    try {
      const { setSmartAssistEnabled } = await import('../../lib/smartAssist.ts');
      const parent = uid();
      const meal = uid();
      const shopping = uid();
      const income = uid();
      const addCategory = (id: string, name: string, type: string, parentId: string) =>
        getDB().run('INSERT INTO categories (id, user_id, name, type, parent_id) VALUES (?,?,?,?,?)',
          [id, userId, name, type, parentId]);
      addCategory(parent, '一般支出', 'expense', '');
      addCategory(meal, '餐食', 'expense', parent);
      addCategory(shopping, '日用品', 'expense', parent);
      addCategory(income, '其他收入', 'income', parent);
      const entry = (note: string, categoryId: string, date = '2026-11-20', isFxFee = 0) => {
        const id = uid();
        getDB().run(
          'INSERT INTO transactions (id, user_id, type, amount, date, category_id, note, is_fx_fee) VALUES (?,?,?,?,?,?,?,?)',
          [id, userId, 'expense', 80, date, categoryId, note, isFxFee],
        );
        return id;
      };

      entry(' ＴＥＳＴ 咖啡 ', meal, '2026-06-04');
      entry('test 咖啡', meal, '2026-09-20');
      const toCorrect = entry('test 咖啡', meal);
      entry('test 咖啡', shopping, '2026-06-03');
      entry('test 咖啡', shopping, '2026-12-01');
      entry('test 咖啡', shopping, '2026-12-02');
      entry('test 咖啡', shopping, '2026-11-20', 1);
      entry('無效分類店家', income);
      entry('無效分類店家', parent);

      for (const date of ['2026-09-20', '2026-10-15', '2026-11-20']) {
        entry('分歧店家', meal, date);
        entry('無效分類店家', meal, date);
        entry('只有通知｜信用卡末四碼 0000｜12:00｜中國信託消費通知', meal, date);
        entry('商店未提供', shopping, date);
      }
      entry('分歧店家｜信用卡末四碼 0000｜12:00｜永豐銀行信用卡消費通知', shopping);
      entry('只有通知\n[中信通知 ' + 'a'.repeat(64) + ']', meal);

      const token = createApiToken(userId, '補匯分類', ['transactions:read', 'categories:read']).token;
      const items = ['test 咖啡', '分歧店家', '只有通知', '商店未提供', '', '無效分類店家', 'test 咖啡'].map((merchant, index) =>
        ({ key: String(index), merchant, date: index === 6 ? '2024-12-01' : '2026-12-01' }));
      const lookup = () => categorySuggestionsRoute.POST(buildRequest('/api/v1/transactions/category-suggestions', {
        token, ip: '198.51.100.34', body: { items },
      }));
      const before = queryAll('SELECT id, category_id FROM transactions WHERE user_id = ? ORDER BY id', [userId]);
      const response = await lookup();
      assert.equal(response.status, 200);
      assert.equal(response.headers.get('cache-control'), 'no-store');
      const body = await response.json();
      assert.equal(body.enabled, true);
      assert.deepEqual(body.items.map((item: { key: string }) => item.key), items.map((item) => item.key));
      assert.deepEqual(body.items[0], { key: '0', autoCategoryId: meal, suggestions: [{
        categoryId: meal, categoryName: '餐食', parentName: '一般支出', matchedCount: 3,
      }] });
      assert.equal(body.items[1].autoCategoryId, null);
      assert.ok(body.items[1].suggestions.some((item: { categoryId: string }) => item.categoryId === shopping));
      assert.equal(body.items[2].autoCategoryId, null);
      assert.equal(body.items[2].suggestions[0].matchedCount, 4);
      assert.deepEqual(body.items.slice(3, 5).map((item: { suggestions: unknown[] }) => item.suggestions), [[], []]);
      assert.equal(body.items[5].autoCategoryId, null);
      const validSuggestions = body.items[5].suggestions.map((item: { categoryId: string }) => item.categoryId);
      assert.ok(validSuggestions.includes(meal));
      assert.ok(!validSuggestions.includes(income) && !validSuggestions.includes(parent));
      assert.deepEqual(body.items[6], { key: '6', autoCategoryId: null, suggestions: [] });
      assert.deepEqual(queryAll('SELECT id, category_id FROM transactions WHERE user_id = ? ORDER BY id', [userId]), before);

      getDB().run('UPDATE transactions SET category_id = ? WHERE id = ?', [shopping, toCorrect]);
      assert.equal((await (await lookup()).json()).items[0].autoCategoryId, null);
      // 收支分類已刪除或改型時，歷史 ID 不會被當成可套用的子分類。
      getDB().run("UPDATE categories SET type = 'income' WHERE id = ?", [meal]);
      const afterCategoryChange = (await (await lookup()).json()).items[0];
      assert.equal(afterCategoryChange.autoCategoryId, null);
      assert.ok(afterCategoryChange.suggestions.every((item: { categoryId: string }) => item.categoryId !== meal));

      setSmartAssistEnabled(userId, false);
      assert.deepEqual(await (await lookup()).json(), {
        enabled: false,
        items: items.map(({ key }) => ({ key, autoCategoryId: null, suggestions: [] })),
      });
    } finally {
      getDB().run('DELETE FROM user_settings WHERE user_id = ?', [userId]);
      cleanupUser(userId);
    }
  });

  test('補匯分類驗證兩種讀取權限、輸入欄位與所選帳本', async () => {
    const userId = 'test_v1suggest_auth_' + uid();
    const owner = 'test_v1suggest_owner_' + uid();
    createTestUser(userId);
    createTestUser(owner);
    const ledgerId = 'test_suggestion_ledger_' + uid();
    try {
      getDB().run(
        'INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) VALUES (?,?,?,?,?,?,?)',
        [ledgerId, '測試共享帳本', owner, owner, 1, Date.now(), Date.now()],
      );
      const parent = uid();
      const child = uid();
      getDB().run('INSERT INTO categories (id, user_id, name, type, parent_id) VALUES (?,?,?,?,?)',
        [parent, owner, '同帳本分類', 'expense', '']);
      getDB().run('INSERT INTO categories (id, user_id, name, type, parent_id) VALUES (?,?,?,?,?)',
        [child, owner, '子分類', 'expense', parent]);
      for (const date of ['2026-09-20', '2026-10-15', '2026-11-20']) {
        getDB().run(
          'INSERT INTO transactions (id, user_id, type, amount, date, category_id, note) VALUES (?,?,?,?,?,?,?)',
          [uid(), owner, 'expense', 80, date, child, '商家'],
        );
      }
      const token = createApiToken(userId, '查分類', ['transactions:read', 'categories:read']).token;
      const transactionOnly = createApiToken(userId, '只讀交易', ['transactions:read']).token;
      const categoryOnly = createApiToken(userId, '只讀分類', ['categories:read']).token;
      const item = { key: '1', merchant: '商家', date: '2026-12-01' };
      const post = (body: unknown, usingToken: string | null = token, selectedLedger?: string) =>
        categorySuggestionsRoute.POST(buildRequest('/api/v1/transactions/category-suggestions', {
          token: usingToken, ip: '198.51.100.35', ledgerId: selectedLedger, body,
        }));
      assert.equal((await post({ items: [item] }, null)).status, 401);
      assert.equal((await post({ items: [item] }, transactionOnly)).status, 403);
      assert.equal((await post({ items: [item] }, categoryOnly)).status, 403);
      assert.equal((await post({ items: [item, item] })).status, 400);
      assert.equal((await post({ items: [{ ...item, date: '2026-02-30' }] })).status, 400);
      const hidden = await post({ items: [item] }, token, ledgerId);
      assert.equal(hidden.status, 404);
      const missing = await post({ items: [item] }, token, 'absent');
      assert.equal(missing.status, 404);
      assert.deepEqual(await hidden.json(), await missing.json());
      assert.deepEqual((await (await post({ items: [item] })).json()).items[0].suggestions, []);
      getDB().run("INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES (?,?,'viewer',?)",
        [ledgerId, userId, Date.now()]);
      const shared = await post({ items: [item] }, token, ledgerId);
      assert.equal(shared.status, 200);
      assert.equal((await shared.json()).items[0].autoCategoryId, child);
    } finally {
      cleanupUser(userId);
      cleanupUser(owner);
    }
  });

  test('帳本範圍防護：非成員 404（不揭露存在性）、viewer 寫入 403、viewer 讀取 200', async () => {
    const owner = 'test_v1led_owner_' + uid();
    const viewer = 'test_v1led_viewer_' + uid();
    const outsider = 'test_v1led_out_' + uid();
    createTestUser(owner);
    createTestUser(viewer);
    createTestUser(outsider);
    const ledgerId = 'test_ledger_' + uid();
    try {
      getDB().run(
        'INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) VALUES (?,?,?,?,?,?,?)',
        [ledgerId, '測試共享帳本', owner, owner, 1, Date.now(), Date.now()],
      );
      getDB().run(
        "INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES (?,?,'owner',?)",
        [ledgerId, owner, Date.now()],
      );
      getDB().run(
        "INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES (?,?,'viewer',?)",
        [ledgerId, viewer, Date.now()],
      );

      const ownerToken = createApiToken(owner, 'Owner', ['accounts:read', 'accounts:write']).token;
      const viewerToken = createApiToken(viewer, 'Viewer', ['accounts:read', 'accounts:write']).token;
      const outsiderToken = createApiToken(outsider, 'Outsider', ['accounts:read']).token;

      // owner 在共享帳本建立帳戶（資料歸 data_owner_id）
      const created = await accountsRoute.POST(buildRequest('/api/v1/accounts', {
        token: ownerToken, ip: '198.51.100.6', ledgerId, body: { name: '共享現金', category: 'cash' },
      }));
      assert.equal(created.status, 201);

      // viewer 可讀取（讀到 data owner 的資料）
      const viewerRead = await accountsRoute.GET(buildRequest('/api/v1/accounts', {
        token: viewerToken, ip: '198.51.100.7', ledgerId,
      }));
      assert.equal(viewerRead.status, 200);
      assert.equal((await viewerRead.json()).accounts.length, 1);

      // viewer 寫入 403
      const viewerWrite = await accountsRoute.POST(buildRequest('/api/v1/accounts', {
        token: viewerToken, ip: '198.51.100.7', ledgerId, body: { name: '不可建立' },
      }));
      assert.equal(viewerWrite.status, 403);
      assert.equal((await viewerWrite.json()).code, 'Forbidden');

      // 非成員 404（與「不存在」同形狀）
      const outsiderRead = await accountsRoute.GET(buildRequest('/api/v1/accounts', {
        token: outsiderToken, ip: '198.51.100.8', ledgerId,
      }));
      assert.equal(outsiderRead.status, 404);
      const missing = await accountsRoute.GET(buildRequest('/api/v1/accounts', {
        token: outsiderToken, ip: '198.51.100.8', ledgerId: 'ledger_does_not_exist',
      }));
      assert.equal(missing.status, 404);
      assert.deepEqual(await missing.json(), await (async () => {
        const again = await accountsRoute.GET(buildRequest('/api/v1/accounts', {
          token: outsiderToken, ip: '198.51.100.8', ledgerId,
        }));
        return again.json();
      })(), '不存在與非成員的回應完全同形狀');
    } finally {
      cleanupUser(owner);
      cleanupUser(viewer);
      cleanupUser(outsider);
    }
  });

  test('速率限制：per-Token 寫入額度滿 → 429 + Retry-After', async () => {
    const userId = 'test_v1rate_' + uid();
    createTestUser(userId);
    try {
      _resetApiRateLimitsForTests({
        tokenWrite: { limit: 2, windowMs: 60_000 },
        ip: { limit: 1000, windowMs: 60_000 },
      });
      const token = createApiToken(userId, '限流', ['accounts:write']).token;
      const post = () => accountsRoute.POST(buildRequest('/api/v1/accounts', {
        token, ip: '198.51.100.9', body: { name: '帳戶' + uid(), category: 'cash' },
      }));

      assert.equal((await post()).status, 201);
      assert.equal((await post()).status, 201);
      const limited = await post();
      assert.equal(limited.status, 429);
      assert.equal((await limited.json()).code, 'RateLimited');
      assert.ok(Number(limited.headers.get('retry-after')) >= 1, '需帶 Retry-After');
      assert.equal(limited.headers.get('ratelimit-remaining'), '0');
      assert.equal(limited.headers.get('cache-control'), 'no-store');

      // 讀取額度獨立，不受寫入額度影響
      const readToken = createApiToken(userId, '讀', ['accounts:read']).token;
      const read = await accountsRoute.GET(buildRequest('/api/v1/accounts', {
        token: readToken, ip: '198.51.100.10',
      }));
      assert.equal(read.status, 200);
    } finally {
      cleanupUser(userId);
    }
  });

  test('速率限制：per-IP 於認證前生效，無效權杖的暴力猜測同樣被擋', async () => {
    _resetApiRateLimitsForTests({ ip: { limit: 2, windowMs: 60_000 } });
    const bad = () => accountsRoute.GET(buildRequest('/api/v1/accounts', {
      token: 'ap_api_invalid_' + uid(), ip: '203.0.113.50',
    }));
    assert.equal((await bad()).status, 401);
    assert.equal((await bad()).status, 401);
    const limited = await bad();
    assert.equal(limited.status, 429, '無效權杖嘗試超過 IP 額度後應回 429');

    // 不同 IP 不受影響
    const other = await accountsRoute.GET(buildRequest('/api/v1/accounts', {
      token: 'ap_api_invalid', ip: '203.0.113.51',
    }));
    assert.equal(other.status, 401);
  });

  test('回歸：/api/v1/transactions 以共用 body 解析建立交易仍為 201', async () => {
    const userId = 'test_v1txn_' + uid();
    createTestUser(userId);
    try {
      const token = createApiToken(userId, '交易', ['transactions:write', 'transactions:read']).token;
      const res = await transactionsRoute.POST(buildRequest('/api/v1/transactions', {
        token, ip: '198.51.100.11', body: { type: 'expense', amount: 100, note: '回歸測試' },
      }));
      assert.equal(res.status, 201);
      assert.equal((await res.json()).transaction.note, '回歸測試');

      const list = await transactionsRoute.GET(buildRequest('/api/v1/transactions', {
        token, ip: '198.51.100.11',
      }));
      assert.equal(list.status, 200);
      assert.equal((await list.json()).transactions.length, 1);
    } finally {
      cleanupUser(userId);
    }
  });

  test('PATCH 分類支援收入交易：類型不符 400、樂觀鎖衝突 409、scope 缺失 403', async () => {
    const userId = 'test_v1income_category_' + uid();
    createTestUser(userId);
    try {
      const addCategory = (id: string, name: string, type: string, parentId: string) =>
        getDB().run('INSERT INTO categories (id, user_id, name, type, parent_id) VALUES (?,?,?,?,?)',
          [id, userId, name, type, parentId]);
      const incomeParent = uid();
      const salary = uid();
      const bonus = uid();
      const expenseParent = uid();
      const lunch = uid();
      addCategory(incomeParent, '收入', 'income', '');
      addCategory(salary, '薪資', 'income', incomeParent);
      addCategory(bonus, '獎金', 'income', incomeParent);
      addCategory(expenseParent, '餐飲', 'expense', '');
      addCategory(lunch, '午餐', 'expense', expenseParent);

      const token = createApiToken(userId, '讀寫交易', ['transactions:read', 'transactions:write']).token;
      const readOnly = createApiToken(userId, '唯讀', ['transactions:read']).token;
      const created = await transactionsRoute.POST(buildRequest('/api/v1/transactions', {
        token, ip: '198.51.100.41',
        body: { type: 'income', amount: 50000, date: '2026-11-25', note: '十一月薪資' },
      }));
      assert.equal(created.status, 201);
      const txId = (await created.json()).transaction.id;

      const patchCategory = (body: unknown, authToken = token) =>
        transactionCategoryRoute.PATCH(buildRequest('/api/v1/transactions/' + txId + '/category', {
          token: authToken, method: 'PATCH', ip: '198.51.100.41', body,
        }), { params: Promise.resolve({ id: txId }) });

      const forbidden = await patchCategory({ categoryId: salary, expectedCategoryId: null }, readOnly);
      assert.equal(forbidden.status, 403);
      assert.equal((await forbidden.json()).code, 'InsufficientScope');
      // 收入交易配支出子分類、或收入父分類，皆 400
      assert.equal((await patchCategory({ categoryId: lunch, expectedCategoryId: null })).status, 400);
      assert.equal((await patchCategory({ categoryId: incomeParent, expectedCategoryId: null })).status, 400);

      const updated = await patchCategory({ categoryId: salary, expectedCategoryId: null });
      assert.equal(updated.status, 200);
      assert.equal((await updated.json()).transaction.categoryId, salary);
      // 冪等重送同一請求仍成功
      assert.equal((await patchCategory({ categoryId: salary, expectedCategoryId: null })).status, 200);
      // 原分類已被改走時，舊 expectedCategoryId 觸發樂觀鎖衝突
      const conflict = await patchCategory({ categoryId: bonus, expectedCategoryId: null });
      assert.equal(conflict.status, 409);
      assert.equal((await conflict.json()).code, 'CategoryConflict');
      // 帶正確原分類即可改分類
      assert.equal((await patchCategory({ categoryId: bonus, expectedCategoryId: salary })).status, 200);
    } finally {
      cleanupUser(userId);
    }
  });

  test('單筆 GET/PATCH/DELETE：scope、帳本隔離、更新語意與刪除連動手續費', async () => {
    const userId = 'test_v1tx_single_' + uid();
    const outsider = 'test_v1tx_single_out_' + uid();
    createTestUser(userId);
    createTestUser(outsider);
    try {
      const expenseParent = uid();
      const lunch = uid();
      const incomeParent = uid();
      const salary = uid();
      const addCategory = (id: string, name: string, type: string, parentId: string) =>
        getDB().run('INSERT INTO categories (id, user_id, name, type, parent_id) VALUES (?,?,?,?,?)',
          [id, userId, name, type, parentId]);
      addCategory(expenseParent, '餐飲', 'expense', '');
      addCategory(lunch, '午餐', 'expense', expenseParent);
      addCategory(incomeParent, '收入', 'income', '');
      addCategory(salary, '薪資', 'income', incomeParent);

      const token = createApiToken(userId, '讀寫交易', ['transactions:read', 'transactions:write']).token;
      const readOnly = createApiToken(userId, '唯讀', ['transactions:read']).token;
      const stranger = createApiToken(outsider, '其他帳本', ['transactions:read', 'transactions:write']).token;
      const ip = '198.51.100.42';
      const created = await transactionsRoute.POST(buildRequest('/api/v1/transactions', {
        token, ip,
        body: { type: 'expense', amount: 10, currency: 'USD', fxRate: 32, fxFee: 5, date: '2026-11-20', note: '國外餐廳' },
      }));
      assert.equal(created.status, 201);
      const txId = (await created.json()).transaction.id;
      const feeRows = () => queryAll(
        'SELECT id, category_id, amount FROM transactions WHERE linked_id = ? AND is_fx_fee = 1', [txId]);
      assert.equal(feeRows().length, 1);
      const feeId = feeRows()[0].id;

      const getOne = (authToken = token, id = txId) =>
        transactionRoute.GET(buildRequest('/api/v1/transactions/' + id, { token: authToken, ip }),
          { params: Promise.resolve({ id }) });
      const patchOne = (body: unknown, authToken = token, id = txId) =>
        transactionRoute.PATCH(buildRequest('/api/v1/transactions/' + id, {
          token: authToken, method: 'PATCH', ip, body,
        }), { params: Promise.resolve({ id }) });
      const deleteOne = (authToken = token, id = txId, body?: unknown) =>
        transactionRoute.DELETE(buildRequest('/api/v1/transactions/' + id, {
          token: authToken, method: 'DELETE', ip, ...(body === undefined ? {} : { body }),
        }), { params: Promise.resolve({ id }) });

      const got = await getOne();
      assert.equal(got.status, 200);
      assert.equal(got.headers.get('cache-control'), 'no-store');
      const gotTx = (await got.json()).transaction;
      assert.equal(gotTx.id, txId);
      assert.equal(gotTx.amount, 320);
      assert.equal(typeof gotTx.updatedAt, 'number');
      assert.equal((await getOne(stranger)).status, 404, '其他帳本不可見');
      assert.equal((await getOne(token, feeId)).status, 404, '手續費副交易不對外');
      assert.equal((await getOne(readOnly)).status, 200);

      const fullForm = {
        type: 'expense', amount: 12, currency: 'USD', fxRate: 32, fxFee: 6,
        date: '2026-11-21', categoryId: lunch, note: '國外餐廳（更正）',
      };
      assert.equal((await patchOne(fullForm, readOnly)).status, 403, 'scope 缺失');
      assert.equal((await patchOne(fullForm, stranger)).status, 404, '帳本隔離');
      assert.equal((await patchOne(fullForm, token, feeId)).status, 404, '手續費副交易不可編輯');
      assert.equal((await patchOne({ ...fullForm, categoryId: salary })).status, 400, '分類類型不符');
      assert.equal((await patchOne({ date: '2026-11-21', amount: 1 })).status, 400, '整份覆寫缺 type');
      assert.equal((await patchOne({ ...fullForm, amount: -1 })).status, 400);
      assert.equal((await patchOne({ ...fullForm, note: 123 })).status, 400, '欄位型別嚴格');

      const stale = await patchOne({ ...fullForm, expectedUpdatedAt: gotTx.updatedAt + 999 });
      assert.equal(stale.status, 409);
      assert.equal((await stale.json()).code, 'OptimisticLockConflict');

      const patched = await patchOne({ ...fullForm, expectedUpdatedAt: gotTx.updatedAt });
      assert.equal(patched.status, 200);
      const patchedBody = await patched.json();
      assert.equal(patchedBody.transaction.amount, 384);
      assert.equal(patchedBody.transaction.categoryId, lunch);
      assert.equal(patchedBody.transaction.note, '國外餐廳（更正）');
      assert.ok(patchedBody.transaction.updatedAt > gotTx.updatedAt);
      assert.equal(feeRows().length, 1, '手續費連動仍為一筆');
      assert.equal(feeRows()[0].category_id, lunch);
      assert.equal(Number(feeRows()[0].amount), 6);

      assert.equal((await deleteOne(readOnly)).status, 403, 'scope 缺失');
      assert.equal((await deleteOne(stranger)).status, 404, '帳本隔離');
      assert.equal((await deleteOne(token, feeId)).status, 404, '手續費副交易不可單獨刪除');
      const staleDelete = await deleteOne(token, txId, { expectedUpdatedAt: gotTx.updatedAt });
      assert.equal(staleDelete.status, 409, '刪除樂觀鎖衝突');
      const deleted = await deleteOne(token, txId, { expectedUpdatedAt: patchedBody.transaction.updatedAt });
      assert.equal(deleted.status, 200);
      assert.deepEqual(await deleted.json(), { ok: true, id: txId });
      assert.equal((await getOne()).status, 404);
      assert.equal(feeRows().length, 0, '硬刪除連同手續費副交易');
      assert.equal(queryAll('SELECT id FROM transactions WHERE id = ?', [txId]).length, 0);
      assert.equal((await deleteOne()).status, 404, '重複刪除 404');
    } finally {
      cleanupUser(outsider);
      cleanupUser(userId);
    }
  });

  test('列表 cursor 分頁不重不漏、total、篩選與嚴格參數驗證', async () => {
    const userId = 'test_v1tx_list_' + uid();
    createTestUser(userId);
    try {
      const parent = uid();
      const lunch = uid();
      const dinner = uid();
      const accountId = uid();
      getDB().run('INSERT INTO categories (id, user_id, name, type, parent_id) VALUES (?,?,?,?,?)',
        [parent, userId, '餐飲', 'expense', '']);
      getDB().run('INSERT INTO categories (id, user_id, name, type, parent_id) VALUES (?,?,?,?,?)',
        [lunch, userId, '午餐', 'expense', parent]);
      getDB().run('INSERT INTO categories (id, user_id, name, type, parent_id) VALUES (?,?,?,?,?)',
        [dinner, userId, '晚餐', 'expense', parent]);
      getDB().run('INSERT INTO accounts (id, user_id, name, category) VALUES (?,?,?,?)',
        [accountId, userId, '現金', 'cash']);

      const insert = (fields: {
        type?: string; date: string; createdAt: number; categoryId?: string | null;
        accountId?: string | null; note?: string; isFxFee?: number;
      }) => {
        const id = uid();
        getDB().run(
          `INSERT INTO transactions (id, user_id, type, amount, twd_amount, currency, date,
             category_id, account_id, note, is_fx_fee, created_at, updated_at)
           VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)`,
          [id, userId, fields.type || 'expense', 100, 100, 'TWD', fields.date,
            fields.categoryId ?? null, fields.accountId ?? null, fields.note || '',
            fields.isFxFee || 0, fields.createdAt, fields.createdAt],
        );
        return id;
      };
      // 同日同 created_at 以 id 決勝；整體排序 date DESC, created_at DESC, id DESC
      const a = insert({ date: '2026-11-20', createdAt: 3000, categoryId: lunch, accountId, note: 'Coffee 100% 好喝' });
      const b = insert({ date: '2026-11-20', createdAt: 3000, categoryId: dinner, note: 'coffee shop' });
      const c = insert({ date: '2026-11-20', createdAt: 2000, note: '未分類支出' });
      const d = insert({ type: 'income', date: '2026-11-19', createdAt: 9000, note: '薪資' });
      const e = insert({ date: '2026-11-18', createdAt: 1000, categoryId: lunch, accountId, note: '午餐便當' });
      const f = insert({ date: '2026-11-17', createdAt: 1000, note: '1000 元大餐' });
      const g = insert({ date: '2026-11-16', createdAt: 1000, categoryId: dinner, note: '晚餐' });
      insert({ date: '2026-11-21', createdAt: 9999, note: '手續費', isFxFee: 1 });
      insert({ type: 'transfer_out', date: '2026-11-21', createdAt: 9999, note: '轉帳' });
      const expectedOrder = [a, b].sort().reverse().concat([c, d, e, f, g]);

      const token = createApiToken(userId, '讀交易', ['transactions:read']).token;
      const ip = '198.51.100.43';
      const list = (query = '') => transactionsRoute.GET(
        buildRequest('/api/v1/transactions', { token, ip, url: 'http://localhost/api/v1/transactions' + query }));

      // 向後相容：無參數回應含既有 transactions，另加 total／nextCursor
      const all = await (await list()).json();
      assert.deepEqual(all.transactions.map((tx: { id: string }) => tx.id), expectedOrder);
      assert.equal(all.total, 7);
      assert.equal(all.nextCursor, null);
      assert.equal(typeof all.transactions[0].updatedAt, 'number');
      // limit 超過上限比照既有行為夾至 200
      assert.equal((await (await list('?limit=500')).json()).transactions.length, 7);

      // cursor 走完不重不漏
      const seen: string[] = [];
      let cursor: string | null = null;
      for (let page = 0; page < 10; page += 1) {
        const query = '?limit=3' + (cursor ? '&cursor=' + encodeURIComponent(cursor) : '');
        const res = await list(query);
        assert.equal(res.status, 200);
        const body = await res.json();
        assert.equal(body.total, 7, 'total 為篩選後總數，不受 cursor 影響');
        seen.push(...body.transactions.map((tx: { id: string }) => tx.id));
        cursor = body.nextCursor;
        if (!cursor) break;
      }
      assert.equal(cursor, null);
      assert.deepEqual(seen, expectedOrder);

      const idsOf = async (query: string) =>
        (await (await list(query)).json()).transactions.map((tx: { id: string }) => tx.id);
      assert.deepEqual((await idsOf('?categoryId=' + parent)).sort(), [a, b, e, g].sort(), '父分類涵蓋子分類');
      assert.deepEqual((await idsOf('?categoryId=' + lunch)).sort(), [a, e].sort());
      assert.deepEqual((await idsOf('?accountId=' + accountId)).sort(), [a, e].sort());
      assert.deepEqual((await idsOf('?uncategorized=true')).sort(), [c, d, f].sort());
      assert.deepEqual((await idsOf('?q=COFFEE')).sort(), [a, b].sort(), '關鍵字不分大小寫比對備註');
      assert.deepEqual(await idsOf('?q=' + encodeURIComponent('100%')), [a], '% 為字面字元而非萬用字元');
      assert.deepEqual(await idsOf('?type=income'), [d]);
      assert.deepEqual((await idsOf('?dateFrom=2026-11-18&dateTo=2026-11-19')).sort(), [d, e].sort());
      const filteredTotal = await (await list('?type=expense&limit=2')).json();
      assert.equal(filteredTotal.total, 6);
      assert.equal(filteredTotal.transactions.length, 2);
      assert.ok(filteredTotal.nextCursor);

      const invalidQueries = [
        '?cursor=!!!',
        '?cursor=' + Buffer.from('not json').toString('base64url'),
        '?cursor=' + Buffer.from(JSON.stringify({ date: '2026-13-01', createdAt: 1, id: 'x' })).toString('base64url'),
        '?cursor=' + Buffer.from(JSON.stringify({ date: '2026-11-20', createdAt: -1, id: 'x' })).toString('base64url'),
        '?limit=0', '?limit=-1', '?limit=abc', '?limit=1.5',
        '?uncategorized=yes',
        '?categoryId=' + lunch + '&uncategorized=true',
        '?dateFrom=2026-11-20&dateTo=2026-11-19',
        '?dateFrom=2026/11/20',
        '?type=transfer',
        '?type=income&type=expense',
        '?q=' + 'x'.repeat(201),
      ];
      for (const query of invalidQueries) {
        const res = await list(query);
        assert.equal(res.status, 400, query);
        assert.equal((await res.json()).code, 'ValidationError', query);
      }
    } finally {
      cleanupUser(userId);
    }
  });

  test('共享帳本單筆與列表：viewer 可讀不可寫、非成員 404', async () => {
    const owner = 'test_v1tx_led_owner_' + uid();
    const viewer = 'test_v1tx_led_viewer_' + uid();
    const outsider = 'test_v1tx_led_out_' + uid();
    createTestUser(owner);
    createTestUser(viewer);
    createTestUser(outsider);
    const ledgerId = 'test_tx_ledger_' + uid();
    try {
      getDB().run(
        'INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) VALUES (?,?,?,?,?,?,?)',
        [ledgerId, '測試共享帳本', owner, owner, 1, Date.now(), Date.now()],
      );
      getDB().run("INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES (?,?,'owner',?)",
        [ledgerId, owner, Date.now()]);
      getDB().run("INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES (?,?,'viewer',?)",
        [ledgerId, viewer, Date.now()]);

      const scopes = ['transactions:read', 'transactions:write'];
      const ownerToken = createApiToken(owner, 'Owner', scopes).token;
      const viewerToken = createApiToken(viewer, 'Viewer', scopes).token;
      const outsiderToken = createApiToken(outsider, 'Outsider', scopes).token;
      const ip = '198.51.100.44';
      const created = await transactionsRoute.POST(buildRequest('/api/v1/transactions', {
        token: ownerToken, ip, ledgerId, body: { type: 'expense', amount: 200, date: '2026-11-20', note: '共享支出' },
      }));
      assert.equal(created.status, 201);
      const txId = (await created.json()).transaction.id;

      const getOne = (authToken: string, selectedLedger?: string) =>
        transactionRoute.GET(buildRequest('/api/v1/transactions/' + txId, {
          token: authToken, ip, ledgerId: selectedLedger,
        }), { params: Promise.resolve({ id: txId }) });
      assert.equal((await getOne(viewerToken, ledgerId)).status, 200, 'viewer 可讀單筆');
      const viewerList = await transactionsRoute.GET(buildRequest('/api/v1/transactions', {
        token: viewerToken, ip, ledgerId,
      }));
      assert.equal(viewerList.status, 200);
      assert.equal((await viewerList.json()).total, 1);

      const fullForm = { type: 'expense', amount: 250, date: '2026-11-20', note: '改金額' };
      const viewerPatch = await transactionRoute.PATCH(buildRequest('/api/v1/transactions/' + txId, {
        token: viewerToken, method: 'PATCH', ip, ledgerId, body: fullForm,
      }), { params: Promise.resolve({ id: txId }) });
      assert.equal(viewerPatch.status, 403, 'viewer 寫入 403');
      assert.equal((await viewerPatch.json()).code, 'Forbidden');
      const viewerDelete = await transactionRoute.DELETE(buildRequest('/api/v1/transactions/' + txId, {
        token: viewerToken, method: 'DELETE', ip, ledgerId,
      }), { params: Promise.resolve({ id: txId }) });
      assert.equal(viewerDelete.status, 403);
      const viewerCategory = await transactionCategoryRoute.PATCH(
        buildRequest('/api/v1/transactions/' + txId + '/category', {
          token: viewerToken, method: 'PATCH', ip, ledgerId,
          body: { categoryId: 'whatever', expectedCategoryId: null },
        }), { params: Promise.resolve({ id: txId }) });
      assert.equal(viewerCategory.status, 403);

      assert.equal((await getOne(outsiderToken, ledgerId)).status, 404, '非成員 404');
      const outsiderList = await transactionsRoute.GET(buildRequest('/api/v1/transactions', {
        token: outsiderToken, ip, ledgerId,
      }));
      assert.equal(outsiderList.status, 404);
      const outsiderPatch = await transactionRoute.PATCH(buildRequest('/api/v1/transactions/' + txId, {
        token: outsiderToken, method: 'PATCH', ip, ledgerId, body: fullForm,
      }), { params: Promise.resolve({ id: txId }) });
      assert.equal(outsiderPatch.status, 404);
      // 未指定帳本時 viewer 讀自己的個人帳本，看不到共享交易
      assert.equal((await getOne(viewerToken)).status, 404, '帳本隔離');
    } finally {
      cleanupUser(owner);
      cleanupUser(viewer);
      cleanupUser(outsider);
    }
  });

  test('分類 CRUD v1：建立父子、部分更新、刪除保護與 scope 403', async () => {
    const userId = 'test_v1catcrud_' + uid();
    const otherId = 'test_v1catcrud_other_' + uid();
    createTestUser(userId);
    createTestUser(otherId);
    try {
      const token = createApiToken(userId, '分類寫入', ['categories:read', 'categories:write']).token;
      const readOnly = createApiToken(userId, '分類唯讀', ['categories:read']).token;
      const ip = '198.51.100.51';
      const post = (body: unknown, authToken = token) =>
        categoriesRoute.POST(buildRequest('/api/v1/categories', { token: authToken, ip, body }));

      assert.equal((await post({ name: '餐飲', type: 'expense', color: '#112233' }, readOnly)).status, 403);
      const parentRes = await post({ name: '餐飲', type: 'expense', color: '#112233' });
      assert.equal(parentRes.status, 201);
      const parent = (await parentRes.json()).category;
      assert.equal(parent.parentId, null);
      assert.equal(parent.isDefault, false);

      const childRes = await post({ name: '午餐', type: 'expense', color: '#445566', parentId: parent.id });
      assert.equal(childRes.status, 201);
      const child = (await childRes.json()).category;
      assert.equal(child.parentId, parent.id);

      // 站內語意：同層重複、子分類下再建子分類、類型不一致皆 400
      assert.equal((await post({ name: '午餐', type: 'expense', color: '#445566', parentId: parent.id })).status, 400);
      assert.equal((await post({ name: '孫', type: 'expense', color: '#445566', parentId: child.id })).status, 400);
      assert.equal((await post({ name: '薪資', type: 'income', color: '#445566', parentId: parent.id })).status, 400);
      assert.equal((await post({ name: '壞顏色', type: 'expense', color: 'red' })).status, 400);

      // PATCH 部分更新：只改名稱，其餘沿用
      const patched = await categoryRoute.PATCH(
        buildRequest('/api/v1/categories/' + child.id, { token, ip, method: 'PATCH', body: { name: '晚餐' } }),
        { params: Promise.resolve({ id: child.id }) },
      );
      assert.equal(patched.status, 200);
      const patchedBody = (await patched.json()).category;
      assert.equal(patchedBody.name, '晚餐');
      assert.equal(patchedBody.color, '#445566');
      assert.equal(patchedBody.parentId, parent.id);

      // 已有子分類者不可掛到其他父分類下
      const otherParent = (await (await post({ name: '交通', type: 'expense', color: '#778899' })).json()).category;
      const reparent = await categoryRoute.PATCH(
        buildRequest('/api/v1/categories/' + parent.id, { token, ip, method: 'PATCH', body: { parentId: otherParent.id } }),
        { params: Promise.resolve({ id: parent.id }) },
      );
      assert.equal(reparent.status, 400);

      // 跨使用者分類不可見（404）
      const stranger = createApiToken(otherId, '他人', ['categories:write']).token;
      const strangerPatch = await categoryRoute.PATCH(
        buildRequest('/api/v1/categories/' + child.id, { token: stranger, ip, method: 'PATCH', body: { name: '竄改' } }),
        { params: Promise.resolve({ id: child.id }) },
      );
      assert.equal(strangerPatch.status, 404);

      // 有交易的分類不可刪除；移除交易後父分類連同子分類刪除
      getDB().run(
        'INSERT INTO transactions (id, user_id, type, amount, date, category_id, note) VALUES (?,?,?,?,?,?,?)',
        [uid(), userId, 'expense', 100, '2026-11-20', child.id, '午餐'],
      );
      const blocked = await categoryRoute.DELETE(
        buildRequest('/api/v1/categories/' + parent.id, { token, ip, method: 'DELETE' }),
        { params: Promise.resolve({ id: parent.id }) },
      );
      assert.equal(blocked.status, 400);
      getDB().run('DELETE FROM transactions WHERE user_id = ?', [userId]);
      const deleted = await categoryRoute.DELETE(
        buildRequest('/api/v1/categories/' + parent.id, { token, ip, method: 'DELETE' }),
        { params: Promise.resolve({ id: parent.id }) },
      );
      assert.equal(deleted.status, 200);
      assert.deepEqual((await deleted.json()).deletedIds.sort(), [parent.id, child.id].sort());
    } finally {
      cleanupUser(userId);
      cleanupUser(otherId);
    }
  });

  test('帳戶 PATCH/DELETE v1：信用卡停用、幣別鎖定、刪除保護與 scope 403', async () => {
    const userId = 'test_v1accpatch_' + uid();
    createTestUser(userId);
    try {
      const token = createApiToken(userId, '帳戶寫入', ['accounts:read', 'accounts:write']).token;
      const readOnly = createApiToken(userId, '帳戶唯讀', ['accounts:read']).token;
      const ip = '198.51.100.52';
      const create = async (body: unknown) =>
        (await (await accountsRoute.POST(buildRequest('/api/v1/accounts', { token, ip, body }))).json()).account;
      const bank = await create({ name: '銀行', category: 'bank', initialBalance: 1000 });
      const card = await create({ name: '信用卡', category: 'credit_card', linkedBankId: bank.id, statementClosingDay: 25 });

      const patch = (id: string, body: unknown, authToken = token) =>
        accountRoute.PATCH(buildRequest('/api/v1/accounts/' + id, { token: authToken, ip, method: 'PATCH', body }),
          { params: Promise.resolve({ id }) });
      assert.equal((await patch(card.id, { name: '改名' }, readOnly)).status, 403);

      const disabled = await patch(card.id, { isActive: false });
      assert.equal(disabled.status, 200);
      const disabledBody = (await disabled.json()).account;
      assert.equal(disabledBody.isActive, false);
      assert.equal(disabledBody.name, '信用卡', '未提供欄位沿用現值');
      assert.equal(disabledBody.linkedBankId, bank.id);

      // 非信用卡不可停用（站內語意：強制啟用）
      const bankPatch = await patch(bank.id, { isActive: false, initialBalance: 2000 });
      assert.equal((await bankPatch.json()).account.isActive, true);

      // 有交易時不可變更幣別、不可刪除
      getDB().run(
        'INSERT INTO transactions (id, user_id, type, amount, date, account_id, note) VALUES (?,?,?,?,?,?,?)',
        [uid(), userId, 'expense', 100, '2026-11-20', bank.id, '支出'],
      );
      const currencyLocked = await patch(bank.id, { currency: 'USD' });
      assert.equal(currencyLocked.status, 422);
      assert.equal((await currencyLocked.json()).code, 'CurrencyLocked');
      const deleteBlocked = await accountRoute.DELETE(
        buildRequest('/api/v1/accounts/' + bank.id, { token, ip, method: 'DELETE' }),
        { params: Promise.resolve({ id: bank.id }) },
      );
      assert.equal(deleteBlocked.status, 422);
      assert.equal((await deleteBlocked.json()).code, 'AccountInUse');

      // 刪除銀行帳戶後信用卡扣款連結解除
      getDB().run('DELETE FROM transactions WHERE user_id = ?', [userId]);
      const deleted = await accountRoute.DELETE(
        buildRequest('/api/v1/accounts/' + bank.id, { token, ip, method: 'DELETE' }),
        { params: Promise.resolve({ id: bank.id }) },
      );
      assert.equal(deleted.status, 200);
      const list = await (await accountsRoute.GET(buildRequest('/api/v1/accounts', { token, ip }))).json();
      assert.equal(list.accounts.length, 1);
      assert.equal(list.accounts[0].linkedBankId, null);

      // 至少保留一個帳戶
      const lastDelete = await accountRoute.DELETE(
        buildRequest('/api/v1/accounts/' + card.id, { token, ip, method: 'DELETE' }),
        { params: Promise.resolve({ id: card.id }) },
      );
      assert.equal(lastDelete.status, 400);
    } finally {
      cleanupUser(userId);
    }
  });

  test('標籤 v1：CRUD、重複名稱 409、刪除僅移除關聯、scope 403', async () => {
    const userId = 'test_v1tags_' + uid();
    createTestUser(userId);
    try {
      const token = createApiToken(userId, '交易讀寫', ['transactions:read', 'transactions:write']).token;
      const readOnly = createApiToken(userId, '交易唯讀', ['transactions:read']).token;
      const noScope = createApiToken(userId, '無交易權限', ['accounts:read']).token;
      const ip = '198.51.100.53';

      assert.equal((await tagsRoute.GET(buildRequest('/api/v1/tags', { token: noScope, ip }))).status, 403);
      assert.equal((await tagsRoute.POST(buildRequest('/api/v1/tags', {
        token: readOnly, ip, body: { name: '出差' },
      }))).status, 403);

      const created = await tagsRoute.POST(buildRequest('/api/v1/tags', {
        token, ip, body: { name: '出差', color: '#123456' },
      }));
      assert.equal(created.status, 201);
      const tag = (await created.json()).tag;
      assert.equal(tag.isActive, true);

      const duplicate = await tagsRoute.POST(buildRequest('/api/v1/tags', {
        token, ip, body: { name: '出差' },
      }));
      assert.equal(duplicate.status, 409);

      const list = await (await tagsRoute.GET(buildRequest('/api/v1/tags', { token: readOnly, ip }))).json();
      assert.equal(list.tags.length, 1);
      assert.equal(list.tags[0].usageCount, 0);

      const patched = await tagRoute.PATCH(
        buildRequest('/api/v1/tags/' + tag.id, { token, ip, method: 'PATCH', body: { isActive: false } }),
        { params: Promise.resolve({ id: tag.id }) },
      );
      assert.equal(patched.status, 200);
      assert.equal((await patched.json()).tag.isActive, false);

      const deleted = await tagRoute.DELETE(
        buildRequest('/api/v1/tags/' + tag.id, { token, ip, method: 'DELETE' }),
        { params: Promise.resolve({ id: tag.id }) },
      );
      assert.equal(deleted.status, 200);
      assert.equal((await deleted.json()).unlinked, 0);
      const missing = await tagRoute.DELETE(
        buildRequest('/api/v1/tags/' + tag.id, { token, ip, method: 'DELETE' }),
        { params: Promise.resolve({ id: tag.id }) },
      );
      assert.equal(missing.status, 404);
    } finally {
      cleanupUser(userId);
    }
  });

  test('預算／固定收支／統計摘要 v1：唯讀、口徑與帳本隔離', async () => {
    const userId = 'test_v1stats_' + uid();
    const otherId = 'test_v1stats_other_' + uid();
    createTestUser(userId);
    createTestUser(otherId);
    try {
      const token = createApiToken(userId, '交易讀取', ['transactions:read']).token;
      const noScope = createApiToken(userId, '無權限', ['accounts:read']).token;
      const ip = '198.51.100.54';
      const parent = uid();
      const child = uid();
      getDB().run('INSERT INTO categories (id, user_id, name, type, color, parent_id) VALUES (?,?,?,?,?,?)',
        [parent, userId, '餐飲', 'expense', '#112233', '']);
      getDB().run('INSERT INTO categories (id, user_id, name, type, color, parent_id) VALUES (?,?,?,?,?,?)',
        [child, userId, '午餐', 'expense', '#445566', parent]);
      const tx = (type: string, amount: number, categoryId: string | null, exclude = 0) =>
        getDB().run(
          'INSERT INTO transactions (id, user_id, type, amount, twd_amount, date, category_id, note, exclude_from_stats) VALUES (?,?,?,?,?,?,?,?,?)',
          [uid(), userId, type, amount, amount, '2026-11-15', categoryId, '', exclude],
        );
      tx('expense', 300, child);
      tx('expense', 999, child, 1);
      tx('income', 5000, null);
      getDB().run(
        'INSERT INTO budgets (id, user_id, category_id, amount, year_month, created_at, updated_at) VALUES (?,?,?,?,?,?,?)',
        [uid(), userId, parent, 1000, '2026-11', Date.now(), Date.now()],
      );
      getDB().run(
        `INSERT INTO recurring (id, user_id, type, amount, category_id, account_id, frequency, start_date, note, is_active, last_generated, currency, fx_rate, fx_fee, exclude_from_stats, needs_attention, updated_at)
         VALUES (?,?,?,?,?,?,?,?,?,1,NULL,'TWD','1',0,0,0,?)`,
        [uid(), userId, 'expense', 500, child, null, 'monthly', '2026-11-01', '房租', Date.now()],
      );

      assert.equal((await budgetsRoute.GET(buildRequest('/api/v1/budgets', { token: noScope, ip }))).status, 403);
      const budgets = await (await budgetsRoute.GET(buildRequest('/api/v1/budgets?yearMonth=2026-11', { token, ip }))).json();
      assert.equal(budgets.budgets.length, 1);
      assert.equal(Number(budgets.budgets[0].used), 300, '父分類預算涵蓋子分類且排除 exclude_from_stats');
      assert.equal((await budgetsRoute.GET(buildRequest('/api/v1/budgets?yearMonth=2026-13', { token, ip }))).status, 400);

      const recurring = await (await recurringRoute.GET(buildRequest('/api/v1/recurring', { token, ip }))).json();
      assert.equal(recurring.recurring.length, 1);
      assert.equal(recurring.recurring[0].note, '房租');
      assert.equal(recurring.recurring[0].nextDate, '2026-11-01');

      const stats = await (await statsRoute.GET(
        buildRequest('/api/v1/stats/summary?from=2026-11-01&to=2026-11-30', { token, ip }),
      )).json();
      assert.equal(stats.periodStart, '2026-11-01');
      assert.equal(stats.expense.total, 300);
      assert.equal(stats.income.total, 5000);
      assert.equal(stats.netTotal, 4700);
      assert.ok(stats.expense.categoryBreakdown.some((n: { total: number }) => n.total === 300));
      assert.equal((await statsRoute.GET(
        buildRequest('/api/v1/stats/summary?from=2026-12-01&to=2026-11-01', { token, ip }),
      )).status, 400);
      assert.equal((await statsRoute.GET(
        buildRequest('/api/v1/stats/summary?from=not-a-date', { token, ip }),
      )).status, 400);

      // 個人帳本省略期間時以使用者時區決定當月（非帳本預設 Asia/Taipei）
      getDB().run("UPDATE users SET timezone = 'Pacific/Kiritimati' WHERE id = ?", [userId]);
      const tzStats = await (await statsRoute.GET(
        buildRequest('/api/v1/stats/summary', { token, ip }),
      )).json();
      const expectedMonth = new Intl.DateTimeFormat('en-CA', {
        timeZone: 'Pacific/Kiritimati', year: 'numeric', month: '2-digit',
      }).format(new Date());
      assert.equal(tzStats.periodStart, `${expectedMonth}-01`);

      // 帳本隔離：他人 token 看不到本人的預算／統計
      const otherToken = createApiToken(otherId, '他人', ['transactions:read']).token;
      const otherBudgets = await (await budgetsRoute.GET(buildRequest('/api/v1/budgets', { token: otherToken, ip }))).json();
      assert.equal(otherBudgets.budgets.length, 0);
      const otherStats = await (await statsRoute.GET(
        buildRequest('/api/v1/stats/summary?from=2026-11-01&to=2026-11-30', { token: otherToken, ip }),
      )).json();
      assert.equal(otherStats.expense.total, 0);
    } finally {
      cleanupUser(userId);
      cleanupUser(otherId);
    }
  });

  test('帳本清單與 /me v1：任一有效 Token、不洩漏敏感欄位', async () => {
    const userId = 'test_v1me_' + uid();
    createTestUser(userId);
    try {
      const token = createApiToken(userId, '探索', ['accounts:read']).token;
      const ip = '198.51.100.55';
      const me = await (await meRoute.GET(buildRequest('/api/v1/me', { token, ip }))).json();
      assert.equal(me.user.id, userId);
      assert.equal(me.user.email, `${userId}@test.local`);
      assert.deepEqual(me.token.scopes, ['accounts:read']);
      assert.equal('password_hash' in me.user, false);
      assert.equal('is_admin' in me.user, false);
      assert.equal((await meRoute.GET(buildRequest('/api/v1/me', { token: null, ip }))).status, 401);

      const ledgers = await (await ledgersRoute.GET(buildRequest('/api/v1/ledgers', { token, ip }))).json();
      assert.ok(ledgers.ledgers.length >= 1);
      const personal = ledgers.ledgers.find((l: { isPersonal: boolean }) => l.isPersonal);
      assert.ok(personal);
      assert.equal(personal.role, 'owner');
    } finally {
      cleanupUser(userId);
    }
  });

  test('Webhook 管理 v1：secret 僅建立時回傳、列表不外洩、SSRF 與 scope 403', async () => {
    const userId = 'test_v1webhook_' + uid();
    const otherId = 'test_v1webhook_other_' + uid();
    createTestUser(userId);
    createTestUser(otherId);
    try {
      const token = createApiToken(userId, 'Webhook 管理', ['webhooks:manage']).token;
      const noScope = createApiToken(userId, '無權限', ['transactions:read']).token;
      const ip = '198.51.100.56';

      assert.equal((await webhooksRoute.GET(buildRequest('/api/v1/webhooks', { token: noScope, ip }))).status, 403);
      const ssrf = await webhooksRoute.POST(buildRequest('/api/v1/webhooks', {
        token, ip, body: { url: 'https://127.0.0.1/hook', events: ['transaction.created'] },
      }));
      assert.equal(ssrf.status, 400);

      const created = await webhooksRoute.POST(buildRequest('/api/v1/webhooks', {
        token, ip, body: { url: 'https://example.com/hooks/assetpilot', events: ['transaction.created'] },
      }));
      assert.equal(created.status, 201);
      const createdBody = await created.json();
      assert.ok(String(createdBody.secret).startsWith('whsec_'));
      const subId = createdBody.subscription.id;
      assert.equal('secret' in createdBody.subscription, false);

      const list = await (await webhooksRoute.GET(buildRequest('/api/v1/webhooks', { token, ip }))).json();
      assert.equal(list.subscriptions.length, 1);
      assert.equal(JSON.stringify(list).includes(createdBody.secret), false, '列表不得含 secret 明文');
      assert.ok(list.subscriptions[0].secretPrefix);

      const patched = await webhookRoute.PATCH(
        buildRequest('/api/v1/webhooks/' + subId, { token, ip, method: 'PATCH', body: { active: false } }),
        { params: Promise.resolve({ id: subId }) },
      );
      assert.equal(patched.status, 200);
      assert.equal((await patched.json()).subscription.active, false);

      // 他人訂閱不可見
      const otherToken = createApiToken(otherId, '他人', ['webhooks:manage']).token;
      const otherPatch = await webhookRoute.PATCH(
        buildRequest('/api/v1/webhooks/' + subId, { token: otherToken, ip, method: 'PATCH', body: { active: true } }),
        { params: Promise.resolve({ id: subId }) },
      );
      assert.equal(otherPatch.status, 404);

      const deliveries = await (await deliveriesRoute.GET(
        buildRequest('/api/v1/webhooks/deliveries', { token, ip }),
      )).json();
      assert.deepEqual(deliveries.deliveries, []);
      assert.equal((await deliveriesRoute.GET(
        buildRequest('/api/v1/webhooks/deliveries?limit=0', { token, ip }),
      )).status, 400);

      const deleted = await webhookRoute.DELETE(
        buildRequest('/api/v1/webhooks/' + subId, { token, ip, method: 'DELETE' }),
        { params: Promise.resolve({ id: subId }) },
      );
      assert.equal(deleted.status, 200);
      const after = await (await webhooksRoute.GET(buildRequest('/api/v1/webhooks', { token, ip }))).json();
      assert.equal(after.subscriptions.length, 0);
    } finally {
      cleanupUser(userId);
      cleanupUser(otherId);
    }
  });

  test('Token 預設到期 90 天、明示到期沿用、既有無到期 Token 不失效', async () => {
    const userId = 'test_v1tokenexp_' + uid();
    createTestUser(userId);
    try {
      const before = Date.now();
      const created = createApiToken(userId, '預設到期', ['transactions:read']);
      const ninetyDays = 90 * 24 * 60 * 60 * 1000;
      assert.ok(created.expiresAt >= before + ninetyDays);
      assert.ok(created.expiresAt <= Date.now() + ninetyDays);

      const explicit = Date.now() + 7 * 24 * 60 * 60 * 1000;
      const explicitToken = createApiToken(userId, '明示到期', ['transactions:read'], explicit);
      assert.equal(explicitToken.expiresAt, explicit);
      assert.throws(
        () => createApiToken(userId, '過去到期', ['transactions:read'], Date.now() - 1000),
        /到期時間必須為未來時間/,
      );

      // 既有無到期（expires_at=0）Token 仍可使用，不回溯強制
      const legacy = createApiToken(userId, '舊 Token', ['accounts:read']);
      getDB().run('UPDATE api_tokens SET expires_at = 0 WHERE id = ?', [legacy.id]);
      const me = await meRoute.GET(buildRequest('/api/v1/me', {
        token: legacy.token, ip: '198.51.100.57',
      }));
      assert.equal(me.status, 200);
    } finally {
      cleanupUser(userId);
    }
  });

  test('共享帳本新端點防護：viewer 寫入 403、非成員 404、viewer 可讀', async () => {
    const owner = 'test_v1res_led_owner_' + uid();
    const viewer = 'test_v1res_led_viewer_' + uid();
    const outsider = 'test_v1res_led_out_' + uid();
    createTestUser(owner);
    createTestUser(viewer);
    createTestUser(outsider);
    const ledgerId = 'test_res_ledger_' + uid();
    try {
      getDB().run(
        'INSERT INTO financial_ledgers (id, name, owner_user_id, data_owner_id, is_shared, created_at, updated_at) VALUES (?,?,?,?,?,?,?)',
        [ledgerId, '資源共享帳本', owner, owner, 1, Date.now(), Date.now()],
      );
      getDB().run("INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES (?,?,'owner',?)",
        [ledgerId, owner, Date.now()]);
      getDB().run("INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES (?,?,'viewer',?)",
        [ledgerId, viewer, Date.now()]);

      const scopes = ['categories:read', 'categories:write', 'transactions:read', 'transactions:write'];
      const ownerToken = createApiToken(owner, 'Owner', scopes).token;
      const viewerToken = createApiToken(viewer, 'Viewer', scopes).token;
      const outsiderToken = createApiToken(outsider, 'Outsider', scopes).token;
      const ip = '198.51.100.58';

      const created = await categoriesRoute.POST(buildRequest('/api/v1/categories', {
        token: ownerToken, ip, ledgerId, body: { name: '共享分類', type: 'expense', color: '#112233' },
      }));
      assert.equal(created.status, 201);
      const categoryId = (await created.json()).category.id;

      const viewerWrite = await categoryRoute.PATCH(
        buildRequest('/api/v1/categories/' + categoryId, {
          token: viewerToken, ip, ledgerId, method: 'PATCH', body: { name: '竄改' },
        }),
        { params: Promise.resolve({ id: categoryId }) },
      );
      assert.equal(viewerWrite.status, 403);
      const viewerTag = await tagsRoute.POST(buildRequest('/api/v1/tags', {
        token: viewerToken, ip, ledgerId, body: { name: '共享標籤' },
      }));
      assert.equal(viewerTag.status, 403);

      const viewerRead = await budgetsRoute.GET(buildRequest('/api/v1/budgets', {
        token: viewerToken, ip, ledgerId,
      }));
      assert.equal(viewerRead.status, 200);
      const viewerLedgers = await (await ledgersRoute.GET(buildRequest('/api/v1/ledgers', {
        token: viewerToken, ip,
      }))).json();
      const shared = viewerLedgers.ledgers.find((l: { id: string }) => l.id === ledgerId);
      assert.equal(shared.role, 'viewer');

      const outsiderRead = await statsRoute.GET(buildRequest('/api/v1/stats/summary', {
        token: outsiderToken, ip, ledgerId,
      }));
      assert.equal(outsiderRead.status, 404);
      const outsiderWrite = await categoriesRoute.POST(buildRequest('/api/v1/categories', {
        token: outsiderToken, ip, ledgerId, body: { name: '入侵', type: 'expense', color: '#112233' },
      }));
      assert.equal(outsiderWrite.status, 404);
    } finally {
      cleanupUser(owner);
      cleanupUser(viewer);
      cleanupUser(outsider);
    }
  });
}
