import { providers, withProviderState } from './providers.mjs';
import { setup } from './setup.mjs';
import { recovery } from './recovery.mjs';
import { passkeys, withChallenge } from './passkeys.mjs';
import { recognition } from './recognition.mjs';
import { storage } from './storage.mjs';
import { identity } from './identity.mjs';
import { oauth } from './oauth.mjs';
import { withMCPTools } from './mcp.mjs';
import { admin } from './admin.mjs';
import { credentials } from './credentials.mjs';
import { invoices, withInvoiceBindings } from './invoices.mjs';
import { publicApi, withPublicApiChecks } from './public-api.mjs';
import { withTransactionImports } from './transaction-imports.mjs';
import { withCSVImports } from './csv-imports.mjs';
import { ofxRequests } from './ofx-imports.mjs';
import { investments, withPerformanceExports, withStockDeletionChecks } from './investments.mjs';
import { withRecurringTrades } from './stock-recurring.mjs';
import { withDividendBuys } from './dividends.mjs';
import { stockFileSteps } from './stock-files.mjs';
import { profile } from './profile.mjs';
import { transactions, transactionBoundaries, withForeignExpense, withTransferChecks } from './transactions.mjs';
import { ledgers } from './ledgers.mjs';
import { finance } from './finance.mjs';
import { withReportChecks } from './reports.mjs';
// Only explicit operation definitions produce cases. Missing groups fail coverage.mjs.
const core = [];
const sessions = {
  owner: 'authToken={{ownerToken}}', admin: 'authToken={{adminToken}}', viewer: 'authToken={{viewerToken}}',
  guest: 'authToken={{guestToken}}', disposable: 'authToken={{disposableToken}}',
};

function addGroup(cases, operation, method, path, options) {
  const write = !['GET', 'HEAD', 'OPTIONS'].includes(method);
  function add(kind, role, expectStatus, variant = {}) {
    const headers = { ...options.headers };
    if (operation === 'createAppNotificationCaptureParse' && role) headers.Authorization = 'Bearer {{' + role + 'Notice}}';
    const api = path.startsWith('/api/v1/');
    if (api && role) {
      headers.Authorization = variant.invalidSession ? 'Bearer invalid-test-token' : 'Bearer {{' + role + 'ApiToken}}';
    } else if (role) {
      headers.Cookie = variant.invalidSession ? 'authToken=invalid-test-session' : sessions[role];
    }
    if (write && !api) headers.Origin = '{{base}}';
    if ((variant.shared ?? options.shared) || role === 'viewer') headers['X-Ledger-Id'] = variant.ledger ?? options.ledger ?? '{{ledger}}';
    const c = { name: operation + '/' + kind, operation, kind, method,
      path: variant.path ?? path, headers, expectStatus };
    if (variant.body !== undefined || options.body !== undefined) c.body = variant.body ?? options.body;
    if (variant.messages) c.messages = variant.messages;
    if (kind !== 'invalid' && options.replay) c.replay = options.replay;
    const upload = variant.upload ?? options.upload;
    if (upload) {
      headers['Content-Type'] = upload.contentType;
      c.raw = upload.data;
    }
    if (kind === 'success' && options.sheet) c.sheet = options.sheet;
    if (kind === 'success' && options.workbook) c.workbook = true;
    if (kind === 'success' && options.expect) c.expect = options.expect;
    if (kind === 'success' && options.save) c.save = options.save;
    if (kind === 'viewer' && api && expectStatus === 403) c.expect = { '/code': 'Forbidden' };
    if (kind === 'viewer' && options.viewerSave) c.save = options.viewerSave;
    if (kind === 'success' || (kind === 'viewer' && expectStatus < 300)) {
      if (options.timestamps) c.timestamps = options.timestamps;
      if (options.issued) c.issued = options.issued;
    }
    cases.push(c);
  }
  const role = options.role ?? 'owner';
  // Test authorization and invalid input while the target still exists.
  add('anonymous', null, options.anonymous);
  if (write) add('viewer', 'viewer', options.viewer);
  add('invalid', role, options.invalid.status, options.invalid);
  add('success', role, options.status);
}

const group = addGroup.bind(null, core);

// Public GET routes deliberately ignore malformed optional query values.
for (const [operation, path] of [
  ['getHealth', '/api/health'], ['getConfig', '/api/config'], ['getSentryConfig', '/api/sentry-config'],
]) {
  group(operation, 'GET', path, { status: 200, anonymous: 200, invalid: { path: path + '?locale=invalid!', status: 200 } });
}
group('getExternalApis', 'GET', '/api/external-apis', {
  status: 200, anonymous: 401, invalid: { path: '/api/external-apis?category=%00', status: 200 },
});
group('getChangelog', 'GET', '/api/changelog?local=1', {
  status: 200, anonymous: 401, invalid: { path: '/api/changelog?local=1&refresh=invalid', status: 200 },
});
group('createI18nLocale', 'POST', '/api/i18n/locale', {
  body: { locale: 'en' }, status: 200, anonymous: 200, viewer: 200,
  invalid: { body: { locale: ['en'] }, status: 400 },
});
// A super administrator is still told to use Docker or PM2. No update runs.
group('createSystemUpdateApp', 'POST', '/api/system/update-app', {
  role: 'admin', body: {}, status: 501, anonymous: 401, viewer: 403,
  invalid: { body: { version: [] }, status: 501 },
});

// Keep retired login and LINE checks, and the disabled Apple configuration, with identity.
// Neither group needs the core ledger fixtures. Both suites stay below the per-IP request budget.
const accounts = [];
const authGroup = addGroup.bind(null, accounts);
for (const [operation, method, path, body] of [
  ['createAccountLinkLine', 'POST', '/api/account/link-line', { code: 'fixture' }],
  ['deleteAccountSettingsLine', 'DELETE', '/api/account/settings/line'],
  ['createAuthLine', 'POST', '/api/auth/line', { code: 'fixture', state: 'fixture' }],
  ['getAuthLineAuthorize', 'GET', '/api/auth/line/authorize'],
  ['getAuthLineState', 'GET', '/api/auth/line/state'],
  ['createAuthApple', 'POST', '/api/auth/apple', { identityToken: 'fixture', state: 'fixture' }],
  ['getAuthAppleState', 'GET', '/api/auth/apple/state'],
  ['createAccountLinkApple', 'POST', '/api/account/link-apple', { identityToken: 'fixture', state: 'fixture' }],
  ['createAuthLogin', 'POST', '/api/auth/login', { email: 'fixture@example.test', password: 'test-only' }],
  ['createAuthRegister', 'POST', '/api/auth/register', { email: 'fixture@example.test', password: 'test-only' }],
  ['createLineWebhook', 'POST', '/api/line/webhook', { events: [] }],
  ['getAdminLineExpenseReminders', 'GET', '/api/admin/line-expense-reminders'],
  ['createAdminLineExpenseReminders', 'POST', '/api/admin/line-expense-reminders', { enabled: true }],
  ['deleteAdminLineExpenseRemindersId', 'DELETE', '/api/admin/line-expense-reminders/fixture'],
  ['updateAdminLineExpenseRemindersId', 'PUT', '/api/admin/line-expense-reminders/fixture', { enabled: false }],
  ['createAdminLineExpenseRemindersIdRunNow', 'POST', '/api/admin/line-expense-reminders/fixture/run-now'],
]) {
  const malformed = method === 'GET' ? { path: path + '?state=%00' } : { body: ['invalid'] };
  authGroup(operation, method, path, { role: path.startsWith('/api/admin/') ? 'admin' : 'owner', body,
    status: 410, anonymous: 410, viewer: 410, invalid: { ...malformed, status: 410 } });
}

profile(group);

ledgers(group);

// Read the shared ledger before any mutations. Conflicting ledger selectors must be rejected.
for (const [operation, path] of [
  ['getAccounts', '/api/accounts'], ['getTags', '/api/tags'], ['getCategories', '/api/categories'],
]) {
  group(operation, 'GET', path, { shared: true, status: 200, anonymous: 401,
    invalid: { path: path + '?ledgerId=other', status: 400 } });
}
group('createCategory', 'POST', '/api/categories', {
  shared: true, status: 200, anonymous: 401, viewer: 403, save: { category: '/id' },
  body: { name: '交通測試', type: 'expense', color: '#447799' },
  invalid: { body: { name: '交通測試', type: 'transfer', color: '#447799' }, status: 400 },
});
group('createTags', 'POST', '/api/tags', {
  shared: true, status: 201, anonymous: 401, viewer: 403, save: { tag: '/id' },
  body: { name: '公車測試', color: '#335577' },
  invalid: { body: { name: '公車測試', color: 'invalid' }, status: 400 },
});
group('createAccount', 'POST', '/api/accounts', {
  shared: true, status: 201, anonymous: 401, viewer: 403, save: { account: '/id' }, timestamps: ['/updatedAt'],
  body: { name: '現金測試', category: 'cash', currency: 'TWD', initialBalance: '1000' },
  invalid: { body: { name: '現金測試', currency: 'TWD', initialBalance: 'invalid' }, status: 400 },
});

const read = { shared: true, status: 200, anonymous: 401 };
const write = { ...read, viewer: 403 };
group('getCategoriesId', 'GET', '/api/categories/{{category}}', {
  ...read, invalid: { path: '/api/categories/missing', status: 404 },
});
group('updateCategory', 'PUT', '/api/categories/{{category}}', {
  ...write, body: { name: '交通費', type: 'expense', color: '#885544' },
  invalid: { body: { name: '', type: 'expense', color: '#885544' }, status: 400 },
});
group('createCategoriesReorder', 'POST', '/api/categories/reorder', {
  ...write, body: { scope: 'parents:expense', items: [{ id: '{{category}}', sortOrder: 5 }] },
  invalid: { body: { scope: 'parents:income', items: [{ id: '{{category}}', sortOrder: 5 }] }, status: 400 },
});
group('getTagsStats', 'GET', '/api/tags/stats?tagIds={{tag}}', {
  ...read, invalid: { path: '/api/tags/stats?tagIds=missing', status: 400 },
});
group('patchTagsId', 'PATCH', '/api/tags/{{tag}}', {
  ...write, body: { color: '#AAAAFF' }, invalid: { body: { color: 'bad' }, status: 400 },
});
group('updateTagsId', 'PUT', '/api/tags/{{tag}}', {
  ...write, body: { name: '通勤', color: '#336655' }, invalid: { body: { name: '' }, status: 400 },
});
group('getAccountsId', 'GET', '/api/accounts/{{account}}', {
  ...read, timestamps: ['/updatedAt'], invalid: { path: '/api/accounts/missing', status: 404 },
});
group('updateAccount', 'PUT', '/api/accounts/{{account}}', {
  ...write, body: { name: '零用金', initialBalance: 1234 }, timestamps: ['/updatedAt'],
  invalid: { body: { name: '' }, status: 400 },
});
group('patchAccountsId', 'PATCH', '/api/accounts/{{account}}', {
  ...write, body: { excludeFromTotal: true }, timestamps: ['/updatedAt'],
  invalid: { body: { name: '  ' }, status: 400 },
});
group('getRepaymentCards', 'GET', '/api/accounts/{{account}}/repayment-cards', {
  ...read, timestamps: ['/snapshotAt'], invalid: { path: '/api/accounts/missing/repayment-cards', status: 404 },
});
group('getAccountsIdCycles', 'GET', '/api/accounts/{{card}}/cycles?count=2', {
  ...read, invalid: { path: '/api/accounts/{{account}}/cycles?count=2', status: 400 },
});

finance(group, read, write);

await transactions(group, read, write);

const recSteps = [];
{
  const headers = { Cookie: sessions.owner, Origin: '{{base}}' };
  // 前面的步驟已經把使用者的時區改成東京。用台北的日期，每晚 11 點到 12 點之間會差一天。
  const day = (n) => new Date(Date.now() + 9 * 3600000 - n * 86400000).toISOString().slice(0, 10);
  let n = 0;
  const send = (operation, method, path, body, more = {}) => recSteps.push({
    name: operation + '/post-' + ++n, method, path, headers, ...(body ? { body } : {}), expectStatus: 200, ...more });
  const process = (generated) => send('processRecurring', 'POST', '/api/recurring/process', {}, { expect: { '/generated': generated } });
  send('createAccount', 'POST', '/api/accounts', { name: 'REC 卡', category: 'credit_card', currency: 'TWD', overseasFeeRate: 1.5 }, { expectStatus: 201, save: { recCard: '/id' }, timestamps: ['/updatedAt'] });
  send('createCategory', 'POST', '/api/categories', { name: 'REC 分類', type: 'expense', color: '#112233' }, { save: { recCat: '/id' } });
  send('createCategory', 'POST', '/api/categories', { name: 'REC 會刪除', type: 'expense', color: '#112233' }, { save: { recGone: '/id' } });
  const usd = { type: 'expense', accountId: '{{recCard}}', categoryId: '{{recCat}}', amount: 12.34, currency: 'USD', fxRate: 32.125, frequency: 'weekly', startDate: day(20), note: '訂閱' };
  send('createRecurring', 'POST', '/api/recurring', usd, { save: { recUsd: '/id' } });
  // 舊結構的交易一定要有帳戶，Node 沒有指定帳戶就無法入帳。Go 可以，由 internal/recurring 的測試檢查。
  const place = globalThis.process.env.TEST_SCHEMA === 'legacy' ? { accountId: '{{recCard}}' } : {};
  send('createRecurring', 'POST', '/api/recurring', { type: 'income', amount: '99.5', frequency: 'daily', startDate: day(40), includeInStats: false, ...place }, { save: { recDaily: '/id' } });
  send('createRecurring', 'POST', '/api/recurring', { ...usd, categoryId: '{{recGone}}' }, { save: { recBad: '/id' } });
  send('deleteCategory', 'DELETE', '/api/categories/{{recGone}}');
  process(44);
  process(0);
  send('getRecurring', 'GET', '/api/recurring');
  send('updateRecurring', 'PUT', '/api/recurring/{{recBad}}', { ...usd, frequency: 'yearly', startDate: day(400), fxRate: 7, fxFee: 2.5, note: '' });
  send('toggleRecurring', 'PATCH', '/api/recurring/{{recDaily}}/toggle');
  send('updateRecurring', 'PUT', '/api/recurring/{{recUsd}}', { ...usd, startDate: day(6) }); // 改起始日，這一週入帳過就不再入帳
  process(2); // 只有改成年繳的那一筆
  send('getRecurring', 'GET', '/api/recurring');
}

// These run after all scenarios that rely on the fixture IDs.
group('deleteTagsId', 'DELETE', '/api/tags/{{tag}}', {
  ...write, invalid: { path: '/api/tags/missing', status: 404 },
});
group('deleteCategory', 'DELETE', '/api/categories/{{category}}', {
  ...write, invalid: { path: '/api/categories/missing', status: 404 },
});
group('deleteAccountEntry', 'DELETE', '/api/accounts/{{account}}', {
  ...write, invalid: { path: '/api/accounts/missing', status: 404 },
});
// 共用帳本補回的是另一組，見 PARITY.md 與 internal/userdefaults 的測試，這裡比對個人帳本。
group('createCategoriesRestoreDefaults', 'POST', '/api/categories/restore-defaults', {
  ...write, shared: false, invalid: { shared: true, path: '/api/categories/restore-defaults?ledgerId=other', status: 400 },
});

const portfolio = [];
investments(addGroup.bind(null, portfolio), read, write);
const api = [];
publicApi(addGroup.bind(null, api), read, write);
invoices(addGroup.bind(null, api));
credentials(addGroup.bind(null, api));
const management = [];
admin(addGroup.bind(null, management));
const grants = [];
oauth(grants);
identity(accounts, authGroup);
const backups = [];
storage(addGroup.bind(null, backups));
const notices = [];
recognition(addGroup.bind(null, notices));
const devices = [];
passkeys(devices);
const recoveries = [];
recovery(recoveries, addGroup.bind(null, recoveries));
const initial = [];
setup(initial);
const federated = [];
providers(federated);
export const suites = new Map([['core', core], ['investments', portfolio], ['api', api], ['admin', management], ['oauth', grants], ['identity', accounts], ['storage', backups], ['recognition', notices], ['passkeys', devices], ['recovery', recoveries], ['setup', initial], ['providers', federated]]);
export const scenarios = [...suites.values()].flat();

export function runsFor(name) {
  const cases = suites.get(name);
  if (name !== 'setup') return [cases];
  return [cases.filter((c) => c.kind !== 'viewer'), cases.filter((c) => c.kind === 'viewer')];
}

// 超級管理員登入超過五分鐘時，這些操作要先確認身分。降級和只改前綴不用。
const staleAdmin = {
  updateAdminUsersId: [['promote', '/api/admin/users/guest', { isAdmin: true, adminRole: 'super' }], ['readonly', '/api/admin/users/guest', { isAdmin: true }]],
  updateDatabaseMegaS4: [['bucket', '/api/database/mega-s4', { bucket: 'other' }]],
  createDatabaseExport: [['export', '/api/database/export', { passphrase: '{{backupPhrase}}' }], ['restore', '/api/database/import', {}]],
};

// 2026-12-24 起 Go 的持股清單多了每日漲跌與總報酬，見 PARITY.md。內容由 internal/stocks/stockapi 的 day_test.go 核對。
const dayChange = [
  ...['previousClose', 'dayChange', 'dayChangePercent', 'dayGainTwd', 'quoteDate', 'realizedPLTwd', 'fxRateMissing'].map((name) => '/stocks/*/' + name),
  ...['dayChangeTwd', 'dayChangePercent', 'dayChangeComplete', 'dayDate', 'dayChangePending', 'bookProfitTwd', 'realizedTwd', 'totalReturnTwd'].map((name) => '/portfolioSummary/' + name),
];

// 新介面需要、Node 沒有的欄位，見 PARITY.md。每個劇本裡符合的請求都標示，不分方法。
const additions = [
  [/^\/api\/stocks$/, dayChange],
  [/^\/api\/recurring$/, ['/*/originalAmount']],
  [/^\/api\/external-apis$/, ['/apis/+']],
  [/^\/api\/v1\/recurring$/, ['/recurring/*/originalAmount']],
  [/^\/api\/reports$/, ['/infoBoard/incompleteMonths', '/infoBoard/pricesPending', '/infoBoard/missingRates', '/infoBoard/unpricedStocks']],
  [/^\/api\/goals(\/|$)/, ['/*/savedAtStart', '/savedAtStart']],
  [/^\/api\/(v1\/)?invoices$/, ['/invoices/*/ignored', '/counts/pending']],
  [/^\/api\/(v1\/)?invoices\/[^/]+$/, ['/ignored']],
  [/^\/api\/database\/restic$/, ['/secretsSealed']],
  [/^\/api\/admin\/users$/, ['/*/appleLinked']],
  [/^\/api\/admin\/system-settings$/, ['/invitedRegistration']],
  [/^\/api\/admin\/users\/[^/]+$/, ['/appleLinked']],
  [/^\/api\/ledgers\/[^/]+\/members$/, ['/expiresAt', '/mailed']],
  [/^\/api\/ledgers\/[^/]+\/invitations$/, ['/*/status']],
  [/^\/api\/ledgers\/invitations\/accept$/, ['/ledgerName']],
  [/^\/api\/push\/preferences$/, ['/preferences/ledger', '/categories/+']],
];

// 刻意改變算法的金額，見 PARITY.md。年度月表的資產（0）與負債（2）和首頁的總資產相同，內容由 internal/consistency 核對。
const recalculated = [
  [/^\/api\/reports\?include=infoBoard/, ['/infoBoard/sections/0/rows/*/values/*', '/infoBoard/sections/2/rows/*/values/*']],
];

export function requestsFor(cases) {
  return expand(cases).map((request) => {
    const added = additions.find(([path]) => path.test(request.path.split('?')[0]))?.[1];
    const changed = recalculated.find(([path]) => path.test(request.path))?.[1];
    return { ...request, ...(added && { added }), ...(changed && { changed }) };
  });
}

function expand(cases) {
  return cases.flatMap(({ operation, kind, workbook, ...request }) => {
    if (request.provider) return withProviderState(operation, request);
    if (request.passkey) return withChallenge(operation, request);
    if (kind === 'success' && staleAdmin[operation]) {
      return [request, ...staleAdmin[operation].map(([name, path, body]) => ({
        name: operation + '/stale-' + name, method: request.method, path, body, expectStatus: 403,
        headers: { Origin: '{{base}}', Cookie: 'authToken={{staleToken}}' }, expect: { '/reauthRequired': true, '/reauth': 'passkey' },
      }))];
    }
    if (operation === 'createTransaction' && kind === 'success') {
      return [...withForeignExpense(request), ...transactionBoundaries(request)];
    }
    if (kind === 'success' && (operation === 'createTransfer' || operation === 'createTransfers')) {
      return withTransferChecks(operation, request);
    }
    if (operation === 'importTransactions' && kind === 'success') return withTransactionImports(request);
    if (operation === 'createReconciliationImport' && kind === 'success') {
      return [...withCSVImports(request), ...ofxRequests(request)];
    }
    if (operation === 'getStockPerformance' && kind === 'success') return withPerformanceExports(request);
    if (operation === 'createStockTransaction' && kind === 'success') return withStockDeletionChecks(request);
    if (operation === 'deleteStockRecurring' && kind === 'success') return withRecurringTrades(request);
    if (operation === 'syncStockDividends' && kind === 'success') return [...withDividendBuys(request), ...stockFileSteps(request)];
    if (operation === 'updateV1ExpenseCategory' && kind === 'success') return withPublicApiChecks(request);
    if (operation === 'createMcp' && kind === 'success') return withMCPTools(request);
    if (operation === 'patchV1Invoice' && kind === 'success') return withInvoiceBindings(request);
    if (operation === 'getReports' && kind === 'success') {
      // The board always covers the signed-in user, even with the shared ledger selected.
      return [request, { ...request, name: operation + '/info-board', path: '/api/reports?include=infoBoard',
        expect: { '/infoBoard/hasRecordedData': true } }];
    }
    if (operation === 'exportReportsCsv' && kind === 'success') return withReportChecks(request);
    if (operation === 'getTwseStock' && kind === 'success') {
      return [request, { ...request, name: operation + '/not-found', path: '/api/twse/stock/0000', expect: { '/found': false } }];
    }
    if (['patchInvoice', 'patchV1Invoice'].includes(operation) && kind === 'invalid') {
      // The fixture mixes two incompatible edits. At the limit it reaches invoice
      // validation. One byte over it must fail earlier, in the shared body reader.
      const body = { ...request.body, padding: '' };
      const available = 64 * 1024 - Buffer.byteLength(JSON.stringify(body));
      const probe = (name, extra, expectStatus, code) => ({
        ...request, name: operation + '/' + name, body: { ...body, padding: 'x'.repeat(available + extra) },
        expectStatus, expect: { '/code': code },
      });
      return [request, probe('at-limit', 0, 400, 'ValidationError'), probe('too-large', 1, 413, 'PayloadTooLarge')];
    }
    if (operation === 'deleteTagsId' && kind === 'success') return [request, ...recSteps];
    if (!workbook) return [request];
    if (kind !== 'success' || request.method !== 'GET' || request.sheet !== 'csv' || !request.path.endsWith('?format=csv')) {
      throw new Error('Expected a CSV export for ' + operation);
    }
    return [request, { ...request, name: operation + '/xlsx', sheet: 'xlsx', path: request.path.replace('format=csv', 'format=xlsx') }];
  });
}
