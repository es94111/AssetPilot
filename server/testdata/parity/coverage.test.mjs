import test from 'node:test';
import assert from 'node:assert/strict';
import { coverage, operations } from './coverage.mjs';
import { requestsFor, runsFor, scenarios, suites } from './scenarios.mjs';

test('count the actual API operations and require four cases for every write', () => {
  const missing = coverage([]);
  assert.equal(operations.length, 354);
  assert.equal(missing.length, 1282);
  assert.ok(missing.includes('createAccount/viewer'));
  assert.ok(!missing.includes('getAccounts/viewer'));
});

test('an incomplete group reports each missing scenario by name', () => {
  const sample = scenarios.filter((c) => c.operation === 'createCategory');
  assert.equal(sample.length, 4);
  const missing = coverage(sample.filter((c) => c.kind !== 'viewer'));
  assert.deepEqual(missing.filter((s) => s.startsWith('createCategory/')), ['createCategory/viewer']);
});

test('bad route, duplicate, anonymous cookie, fake viewer and duplicate invalid input are rejected', () => {
  const group = scenarios.filter((c) => c.operation === 'createCategory');
  const ok = group.find((c) => c.kind === 'success');
  assert.throws(() => coverage([...group, ok]), /duplicate/);
  for (const [kind, patch] of [
    ['success', { operation: 'madeUp' }], ['success', { method: 'GET' }],
    ['success', { expectStatus: 501 }], ['success', { path: '/api/health' }], ['success', { expectStatus: 500 }], ['success', { expectStatus: 401 }],
    ['anonymous', { headers: ok.headers }], ['viewer', { headers: ok.headers }],
    ['viewer', { expectStatus: 200 }], ['viewer', { body: {} }], ['invalid', { body: ok.body }],
  ]) {
    assert.throws(() => coverage(group.map((c) => c.kind === kind ? { ...c, ...patch } : c)));
  }
});

test('viewer OAuth and MCP requests must use the viewer grant', () => {
  for (const [operation, slot, key, value] of [
    ['createOauthToken', 'form', 'code', '{{ownerCode}}'],
    ['createOauthRevoke', 'form', 'token', '{{ownerAccess}}'],
    ['createMcp', 'headers', 'Authorization', 'Bearer {{ownerAccess}}'],
  ]) {
    const group = scenarios.filter((c) => c.operation === operation);
    assert.throws(() => coverage(group.map((c) => c.kind === 'viewer'
      ? { ...c, [slot]: { ...c[slot], [key]: value } } : c)), /viewer/);
  }
});

test('App exchange must use a ticket from the same member', () => {
  const group = scenarios.filter((c) => c.operation === 'createAppAuthTicketExchange');
  const owner = group.find((c) => c.kind === 'success');
  assert.throws(() => coverage(group.map((c) => c.kind === 'viewer' ? { ...c, body: owner.body } : c)), /viewer/);
});

test('recovery verification is bound to the right member and code', () => {
  const cases = scenarios.filter((c) => c.operation === 'verifyRecoveryCode');
  for (const patch of [{ email: 'owner@example.test' }, { code: '{{ownerCode}}' }]) {
    assert.throws(() => coverage(cases.map((c) => c.kind === 'viewer' ? { ...c, body: { ...c.body, ...patch } } : c)), /viewer/);
  }
});

test('the recovery challenge, cookies and new credential belong to the same member', () => {
  const cases = suites.get('recovery');
  const requests = requestsFor(cases);
  const viewer = cases.find((c) => c.operation === 'completeRecovery' && c.kind === 'viewer');
  const index = requests.findIndex((r) => r.name === viewer.name);
  assert.equal(requests[index - 1].save.viewerChallenge, '/challenge');
  assert.equal(requests[index - 1].headers.Cookie, viewer.headers.Cookie);
  assert.throws(() => coverage(cases.map((c) => c !== viewer ? c : { ...c,
    headers: { ...c.headers, Cookie: 'authToken={{viewerToken}}; recoveryToken={{ownerRecovery}}' } })), /read-only/);
});

test('only the local restore routes can receive the corresponding archive', () => {
  for (const op of ['createDatabaseImport', 'createAccountDataBundle']) {
    const group = scenarios.filter((c) => c.operation === op);
    const replay = op === 'createDatabaseImport' ? 'bundle' : 'apb';
    assert.throws(() => coverage(group.map((c) => c.kind === 'viewer' ? { ...c, replay } : c)), /archive/);
  }
});

test('the checked-in cases validate and use unambiguous method and path pairs', () => {
  assert.ok(scenarios.length > 0);
  assert.equal(coverage(scenarios).length, coverage([]).length - scenarios.length);
});

test('every operation belongs to one suite within the request limit', () => {
  const owners = new Map();
  for (const [name, cases] of suites) {
    assert.ok(cases.length > 0 && requestsFor(cases).length <= 590, name);
    for (const c of cases) {
      if (!owners.has(c.operation)) owners.set(c.operation, name);
      assert.equal(owners.get(c.operation), name, c.operation);
    }
  }
  assert.deepEqual([...suites.values()].flat(), scenarios);
});

for (const [suite, cases] of suites) test(suite + ' uses only local fixtures and earlier saved IDs', () => {
  const known = new Set(['base', 'ownerToken', 'adminToken', 'viewerToken', 'ledger', 'card', 'guestToken', 'handoff', 'invitationToken',
    'extraSession', 'photoRoot', 'bank', 'personalFrom', 'personalTo', 'noteTx', 'aiTx', 'batchTx']);
  if (suite === 'core') for (const name of ['ledgerUsd', 'personalUsd']) known.add(name);
  if (suite === 'recognition') known.add('revision');
  if (suite === 'setup') known.add('setupToken');
  if (suite === 'storage') known.add('backupPhrase');
  if (suite === 'identity') known.add('disposableToken');
  if (['passkeys', 'admin', 'storage'].includes(suite)) known.add('staleToken');
  if (suite === 'api') for (const name of ['ownerApiToken', 'viewerApiToken', 'parent', 'invoiceTx', 'invoiceOther']) known.add(name);
  // Check the actual wire order, including requests generated from a base case.
  // Values captured in one database run are unavailable in the next.
  for (const run of runsFor(suite)) {
    const available = new Set(known);
    for (const step of requestsFor(run)) {
      for (const [, name] of JSON.stringify(step).matchAll(/\{\{(\w+)\}\}/g)) {
        assert.ok(available.has(name), step.name + ' missing variable ' + name);
      }
      for (const name of Object.keys(step.save ?? {})) available.add(name);
    }
  }
  for (const c of cases) {
    for (const name of Object.keys(c.save || {})) {
      const grant = suite === 'oauth' && (c.operation === 'createOauthRegister' ||
        (c.kind === 'viewer' && ['createOauthAuthorize', 'createOauthToken'].includes(c.operation)));
      const handoff = suite === 'identity' && c.kind === 'viewer' && ['createAppAuthTicket', 'createAppAuthTicketExchange', 'createPushSubscriptions'].includes(c.operation);
      const consent = suite === 'recognition' && c.kind === 'viewer' && c.operation === 'updateAppNotificationCapture';
      assert.ok(c.kind === 'success' || (['passkeys', 'recovery', 'providers'].includes(suite) && c.kind === 'viewer') || consent || handoff || grant || (c.kind === 'viewer' && c.expectStatus === 201));
      assert.ok(!known.has(name), 'duplicate variable ' + name);
      known.add(name);
    }
  }
  if (suite === 'core') for (const name of ['budget', 'goal', 'plan', 'recurring']) assert.ok(known.has(name), name);
});

test('public API viewer must authenticate by token and fail specifically on the ledger role', () => {
  const viewer = scenarios.find((c) => c.operation === 'createV1Account' && c.kind === 'viewer');
  for (const patch of [
    { headers: { ...viewer.headers, Authorization: 'Bearer {{ownerApiToken}}' } },
    { headers: { ...viewer.headers, Cookie: 'authToken={{viewerToken}}' } },
    { headers: { ...viewer.headers, 'X-Ledger-Id': 'other' } },
    { expect: { '/code': 'InsufficientScope' } }, { expectStatus: 200 },
  ]) assert.throws(() => coverage([{ ...viewer, ...patch }]), /read-only member/);
});

test('third-party bindings and logins require the correct member and independent states', () => {
  const cases = suites.get('providers');
  const expanded = requestsFor(cases);
  for (const [i, c] of expanded.entries()) {
    if (!c.provider || c.path === '/api/account/link-google') continue;
    const state = expanded[i - 1];
    assert.equal(state.name, c.name + '/state');
    assert.equal(state.headers.Cookie, c.headers.Cookie);
  }
  assert.throws(() => coverage(cases.map((c) => c.kind === 'viewer' ? { ...c, provider: 'owner' } : c)), /provider member/);
});

test('setup partitions the empty and initialized instances without dropping a write', () => {
  const [empty, initialized] = runsFor('setup');
  assert.deepEqual([...empty, ...initialized], suites.get('setup'));
  assert.equal(empty.length, 6);
  assert.equal(initialized.length, 2);
  assert.ok(initialized.every((c) => c.kind === 'viewer' && c.expectStatus === 404));
  assert.ok(empty.every((c) => !c.headers.Cookie));
  assert.equal(requestsFor(initialized)[1].path, '/api/account/passkey/challenge');
});

test('each Passkey ceremony uses a fresh challenge and its own member', () => {
  const cases = suites.get('passkeys');
  const requests = requestsFor(cases);
  for (const [i, c] of requests.entries()) {
    if (!c.passkey) continue;
    const challenge = requests[i - 1];
    assert.equal(challenge.name, c.name + '/challenge');
    assert.equal(challenge.headers.Cookie, c.headers.Cookie);
    assert.equal(challenge.save[c.passkey + 'Challenge'], '/challenge');
    assert.equal(challenge.save[c.passkey + 'ChallengeKey'], '/key');
  }
  assert.throws(() => coverage(cases.map((c) => c.kind === 'viewer' ? { ...c, passkey: 'owner' } : c)), /passkey member/);
});

test('stock performance exports use the same portfolio and dates as the JSON report', () => {
  const cases = suites.get('investments').filter((c) => c.operation === 'getStockPerformance');
  const requests = requestsFor(cases);
  assert.deepEqual(requests.map((c) => c.name), [
    'getStockPerformance/anonymous', 'getStockPerformance/invalid', 'getStockPerformance/success',
    'getStockPerformance/csv', 'getStockPerformance/xlsx',
  ]);
  const [, , report, csv, xlsx] = requests;
  assert.equal(report.sheet, undefined);
  assert.equal(report.expect['/summary/totalGain'], '40.00');
  for (const [c, format] of [[csv, 'csv'], [xlsx, 'xlsx']]) {
    assert.equal(c.method, 'GET');
    assert.equal(c.expectStatus, 200);
    assert.equal(c.sheet, format);
    assert.equal(c.path, report.path + '&format=' + format);
    assert.deepEqual(c.headers, report.headers);
    assert.equal(c.expect['/rows/1/2'], '2026-01-12');
    assert.equal(c.expect['/rows/2/2'], '2026-01-15');
    assert.equal(c.expect['/rows/7/5'], '400');
    assert.equal(c.expect['/rows/8/5'], '440');
    assert.equal(c.expect['/rows/12/5'], '40');
    assert.equal(c.expect['/rows/19/5'], '0.03333333');
  }
  assert.equal(xlsx.expect['/types/7/5'], 'number');
  assert.equal(xlsx.expect['/display/12/5'], '40.00');
  assert.equal(xlsx.expect['/display/19/5'], '0.03333333');
});

test('extra requests are unique and do not double count coverage, including multi-format exports', () => {
  const expanded = requestsFor(scenarios);
  assert.equal(new Set(expanded.map((c) => c.name)).size, expanded.length);
  const books = expanded.filter((c) => c.sheet === 'xlsx' && !c.name.includes('/file-'));
  assert.equal(books.length, 6);
  const performanceCSV = expanded.filter((c) => c.name === 'getStockPerformance/csv');
  assert.equal(performanceCSV.length, 1);
  const challenges = expanded.filter((c) => c.name.endsWith('/challenge'));
  assert.equal(challenges.length, 6);
  const states = expanded.filter((c) => c.name.endsWith('/state'));
  assert.equal(states.length, 6);
  const probes = expanded.filter((c) => /\/(not-found|at-limit|too-large)$/.test(c.name));
  assert.equal(probes.length, 5);
  const deletions = expanded.filter((c) => c.name.includes('/stk04-'));
  assert.equal(deletions.length, 5);
  const imports = expanded.filter((c) => c.name.includes('/imp01-'));
  assert.equal(imports.length, 4);
  const transactions = expanded.filter((c) => c.name.startsWith('importTransactions/imp'));
  assert.equal(transactions.length, 4);
  const ofx = expanded.filter((c) => c.name.startsWith('createReconciliationImport/ofx-'));
  assert.equal(ofx.length, 6);
  const bindings = expanded.filter((c) => /\/inv0[12]-/.test(c.name));
  assert.equal(bindings.length, 13);
  const foreign = expanded.filter((c) => c.name.includes('/txn01-'));
  assert.equal(foreign.length, 15);
  const transfers = expanded.filter((c) => c.name.includes('/txn02-'));
  assert.equal(transfers.length, 16);
  const boundaries = expanded.filter((c) => /\/txn0[34]-/.test(c.name));
  assert.equal(boundaries.length, 17);
  const boards = expanded.filter((c) => c.name === 'getReports/info-board');
  assert.equal(boards.length, 1);
  const posts = expanded.filter((c) => c.name.includes('/post-'));
  assert.equal(posts.length, 15);
  const recurring = expanded.filter((c) => c.name.startsWith('processStockRecurring/') && !scenarios.some((base) => base.name === c.name));
  assert.equal(recurring.length, 30);
  const dividends = expanded.filter((c) => c.name.includes('/div-'));
  assert.equal(dividends.length, 14);
  const files = expanded.filter((c) => c.name.includes('/file-'));
  assert.equal(files.length, 11);
  const reports = expanded.filter((c) => c.name.startsWith('reports/'));
  assert.equal(reports.length, 57);
  const api = expanded.filter((c) => c.name.includes('/api01-'));
  assert.equal(api.length, 32);
  const mcp = expanded.filter((c) => c.name.includes('/mcp01-'));
  assert.equal(mcp.length, 81);
  const mismatch = expanded.filter((c) => /\/(mismatch|login-state|already-linked)$/.test(c.name));
  assert.equal(mismatch.length, 3);
  const stale = expanded.filter((c) => c.name.includes('/stale-'));
  assert.equal(stale.length, 9);
  const extras = [stale, mismatch, books, performanceCSV, challenges, states, probes, deletions, imports, transactions, ofx, bindings, foreign, transfers, boundaries, boards, posts, recurring, dividends, reports, api, mcp, files];
  assert.equal(expanded.length, scenarios.length + extras.flat().length);
  for (const c of books) {
    if (c.name !== 'getStockPerformance/xlsx') assert.match(c.path, /\/export\?format=xlsx$/);
    assert.ok(Object.keys(c.expect).some((key) => key.startsWith('/rows/1/')));
  }
});

test('IMP-01 exercises decoded statements, a missing header and a bad final row', () => {
  const requests = requestsFor(suites.get('investments')).filter((c) => c.name.includes('/imp01-'));
  assert.equal(requests.length, 4);
  const [bulk, short, missing, big5] = requests;
  for (const req of requests) {
    assert.equal(req.path, '/api/reconciliation/import');
    assert.equal(req.method, 'POST');
    assert.equal(req.body.profileId, undefined);
    assert.ok(req.body.profile.columns.date);
  }
  assert.deepEqual(requests.map((c) => c.expectStatus), [200, 400, 400, 200]);
  assert.equal(bulk.body.content.charCodeAt(0), 0xfeff);
  assert.equal(bulk.body.content.split('\r\n').length, 10001);
  assert.equal(bulk.expect['/counts/statement_only'], 10000);
  assert.equal(short.body.content, bulk.body.content + '\r\n2026/09/21');
  assert.equal(short.expect['/errors/0/line'], 10002);
  assert.equal(missing.body.content.split('\r\n')[0], '日期');
  assert.equal(missing.expect['/failedAt'], 'parsing');
  assert.match(big5.body.content, /中文\r\n2026\/09\/21,.5,中文$/);
  assert.equal(big5.expect['/statementTotal'], 2);
  assert.equal(new Set(requests.map((c) => c.name)).size, 4);
});

test('OFX imports cover bank, card, investments, mixed statements and two distinct rejections', () => {
  const imports = requestsFor(suites.get('investments')).filter((c) => c.body?.format === 'ofx');
  assert.equal(imports.length, 6);
  assert.equal(new Set(imports.map((c) => c.name)).size, 6);
  for (const req of imports) {
    assert.equal(req.method, 'POST');
    assert.equal(req.path, '/api/reconciliation/import');
    assert.equal(req.body.accountId, '{{bank}}');
    assert.equal(req.body.profileId, undefined);
    assert.equal(req.body.profile, undefined);
    assert.equal(req.body.sourceKind, undefined);
  }
  const [bank, card, broker, mixed, invalid, missing] = imports;
  assert.deepEqual(imports.map((c) => c.expectStatus), [200, 200, 200, 200, 400, 400]);
  assert.deepEqual(imports.slice(0, 4).map((c) => c.expect['/sourceKind']), [
    'bank', 'credit_card', 'investment', 'credit_card',
  ]);
  assert.equal(new Set(imports.slice(0, 4).flatMap((c) => Object.keys(c.save))).size, 4);
  assert.match(bank.body.content, /<NAME>中文/);
  assert.equal(bank.expect['/currency'], 'USD');
  assert.equal(card.body.content.charCodeAt(0), 0xfeff);
  assert.deepEqual(broker.expect['/skippedTypes'], { TRANSFER: 2, MARGININTEREST: 1, CLOSUREOPT: 1 });
  assert.equal(mixed.expect['/counts/statement_only'], 6);
  assert.deepEqual(invalid.expect[''], { error: '對帳檔中沒有可匯入的交易' });
  assert.equal(missing.expect[''].failedAt, 'parsing');
  assert.equal(missing.expect[''].message, missing.expect[''].error);
});

test('IMP-02 retries the interrupted batch, IMP-03 resends duplicates and a bad row', () => {
  const probes = requestsFor(suites.get('core')).filter((c) => c.name.startsWith('importTransactions/imp'));
  assert.deepEqual(probes.map((c) => c.expectStatus), [500, 200, 200, 200]);
  const [failure, retry, mixed, replay] = probes;
  assert.equal(failure.expect['/failedAt'], 'writing');
  assert.deepEqual(failure.body, retry.body);
  assert.equal(retry.expect['/imported'], retry.body.rows.length);
  assert.equal(retry.body.rows[1].note, 'imp02-second');
  assert.deepEqual(mixed.body, replay.body);
  assert.deepEqual(mixed.body.rows[0], mixed.body.rows[1]);
  assert.equal(mixed.body.rows[2].amount, '-1');
  assert.equal(mixed.expect['/errors/0/row'], 4);
  assert.equal(replay.expect['/skipped'], mixed.body.rows.length);
  assert.equal(replay.expect['/imported'], 0);
});

test('TXN-01 follows both IDs through fee overrides, removal, recreation and cascade deletion', () => {
  const cases = scenarios.filter((c) => c.operation === 'createTransaction');
  const owner = cases.find((c) => c.kind === 'success');
  const others = cases.filter((c) => c !== owner);
  assert.equal(requestsFor(others).length, others.length);
  const [original, ...extra] = requestsFor([owner]);
  const steps = extra.filter((c) => c.name.includes('/txn01-'));
  assert.deepEqual(original.save, { tx: '/id' });
  assert.equal(steps.length, 15);
  for (const step of steps) {
    assert.ok(step.name.includes('/txn01-'));
    assert.deepEqual(step.headers, owner.headers);
  }
  const [post, main, fee, edit, edited, changed, clear, bare, gone, restore, linked, replacement, remove, a, b] = steps;
  assert.deepEqual(post.save, { fxMain: '/id', fxFee: '/feeId' });
  assert.equal(post.body.fxFee, undefined);
  assert.equal(main.expect['/linkedId'], '{{fxFee}}');
  assert.equal(fee.expect['/linkedId'], '{{fxMain}}');
  assert.deepEqual([main.expect['/twdAmount'], fee.expect['/amount']], [396, 6]);
  assert.equal(edit.body.fxFee, 3);
  assert.equal(changed.path, fee.path);
  assert.deepEqual([edited.expect['/twdAmount'], changed.expect['/amount']], [15, 3]);
  assert.equal(clear.body.fxFee, 0);
  assert.equal(bare.expect['/linkedId'], '');
  assert.equal(gone.path, fee.path);
  assert.equal(restore.body.fxFee, undefined);
  assert.deepEqual(linked.save, { fxNewFee: '/linkedId' });
  assert.equal(replacement.expect['/linkedId'], '{{fxMain}}');
  assert.equal(replacement.expect['/amount'], 1);
  assert.equal(remove.method, 'DELETE');
  assert.equal(remove.path, main.path);
  assert.deepEqual([a.path, b.path], [main.path, '/api/transactions/{{fxNewFee}}']);
  for (const missing of [gone, a, b]) {
    assert.equal(missing.method, 'GET');
    assert.equal(missing.expectStatus, 404);
    assert.equal(missing.expect['/error'], 'NotFound');
  }
});

test('TXN-03 rejects invalid amounts and reads back the coerced amount and rounded TWD value', () => {
  const steps = requestsFor(suites.get('core')).filter((c) => c.name.includes('/txn03-'));
  assert.deepEqual(steps.map((c) => c.expectStatus), [400, 400, 400, 201, 200, 200, 200, 200, 404]);
  assert.deepEqual(steps.slice(0, 4).map((c) => c.body.amount), [0, -1, '文字', '100']);
  for (const bad of steps.slice(0, 3)) {
    assert.equal(bad.method, 'POST');
    assert.equal(bad.save, undefined);
    assert.equal(bad.timestamps, undefined);
    assert.deepEqual(bad.expect, { '/error': '金額必須大於 0', '/code': 'ValidationError', '/field': 'amount' });
  }
  const [post, first, put, second, del, gone] = steps.slice(3);
  assert.deepEqual(post.save, { amountTx: '/id' });
  assert.equal(first.expect['/originalAmount'], 100);
  assert.equal(first.expect['/twdAmount'], 100);
  assert.equal(put.method, 'PUT');
  assert.match(put.body.amount, /^12\.49{61}$/);
  assert.equal(second.expect['/originalAmount'], 12.5);
  assert.equal(second.expect['/twdAmount'], 13);
  assert.equal(del.method, 'DELETE');
  for (const c of [first, put, second, del, gone]) assert.equal(c.path, '/api/transactions/{{amountTx}}');
  assert.equal(gone.expect['/error'], 'NotFound');
});

test('TXN-04 keeps the complete emoji note on both sides of the 200 UTF-16 unit boundary', () => {
  const steps = requestsFor(suites.get('core')).filter((c) => c.name.includes('/txn04-'));
  assert.deepEqual(steps.map((c) => c.method), ['POST', 'GET', 'PATCH', 'GET', 'PUT', 'GET', 'DELETE', 'GET']);
  assert.deepEqual(steps.map((c) => c.expectStatus), [201, 200, 200, 200, 200, 200, 200, 404]);
  assert.deepEqual(steps[0].save, { noteLimitTx: '/id' });
  const atLimit = steps[0].body.note;
  assert.equal(atLimit.length, 200);
  assert.equal([...atLimit].length, 199);
  assert.ok(atLimit.endsWith('🌕'));
  for (const [i, expected] of [[0, atLimit], [2, atLimit + '字'], [4, atLimit]]) {
    assert.equal(steps[i].body.note, expected);
    assert.equal(steps[i + 1].expect['/note'], expected);
    assert.equal(steps[i + 1].expect['/id'], '{{noteLimitTx}}');
  }
  for (const c of steps.slice(1)) assert.equal(c.path, '/api/transactions/{{noteLimitTx}}');
  assert.equal(steps.at(-1).expect['/error'], 'NotFound');
});

test('TXN-02 rejects mixed currencies, replays a pair and deletes it from either direction', () => {
  const steps = requestsFor(suites.get('core')).filter((c) => c.name.includes('/txn02-'));
  assert.equal(new Set(steps.map((c) => c.name)).size, 16);
  for (const [operation, foreign, side] of [
    ['createTransfer', '{{ledgerUsd}}', 'out'],
    ['createTransfers', '{{personalUsd}}', 'in'],
  ]) {
    const cases = scenarios.filter((c) => c.operation === operation);
    const owner = cases.find((c) => c.kind === 'success');
    const [base, cross, post, retry, out, incoming, remove, goneOut, goneIn] = requestsFor([owner]);
    assert.deepEqual(base.save, owner.save);
    assert.equal(cross.body.toId, foreign);
    assert.equal(cross.expectStatus, 422);
    assert.equal(cross.expect['/error'], 'CrossCurrencyTransfer');
    assert.deepEqual(retry.body, post.body);
    assert.match(post.body.clientRef, /^[a-f0-9]{32}$/);
    assert.equal(retry.save, undefined);
    assert.equal(retry.expect['/transferOut/id'], incoming.expect['/linkedId']);
    assert.equal(retry.expect['/transferIn/id'], out.expect['/linkedId']);
    assert.equal(out.expect['/accountId'], owner.body.fromAccountId);
    assert.equal(incoming.expect['/accountId'], owner.body.toAccountId);
    assert.equal(remove.method, 'DELETE');
    assert.equal(remove.path, side === 'out' ? out.path : incoming.path);
    assert.deepEqual([goneOut.path, goneIn.path], [out.path, incoming.path]);
    assert.deepEqual([goneOut.expectStatus, goneIn.expectStatus], [404, 404]);
    for (const step of [cross, post, retry, out, incoming, remove, goneOut, goneIn]) {
      assert.deepEqual(step.headers, owner.headers);
    }
  }
});

test('STK-04 checks a temporary short position and a valid whole-batch delete', () => {
  const requests = requestsFor(suites.get('investments'));
  const [buy, sell, single, batch, pair] = requests.filter((c) => c.name.includes('/stk04-'));
  const later = requests.find((c) => c.name === 'createStockTransaction/success');
  assert.ok(buy.body.date < sell.body.date && sell.body.date < later.body.date);
  assert.equal(buy.body.stockId, later.body.stockId);
  assert.equal(sell.body.stockId, later.body.stockId);
  assert.deepEqual([single.expectStatus, batch.expectStatus, pair.expectStatus], [400, 400, 200]);
  assert.equal(single.path, '/api/stock-transactions/{{stk04Buy}}');
  assert.deepEqual(batch.body.ids, ['batch-buy', '{{stk04Buy}}']);
  assert.deepEqual(pair.body.ids, ['{{stk04Buy}}', '{{stk04Sell}}']);
  assert.deepEqual(pair.expect, { '/deleted': 2 });
});

test('recurring investments book real trades and stay clear of the shared request budget', () => {
  const requests = requestsFor(suites.get('investments'));
  const steps = requests.filter((c) => c.name.startsWith('processStockRecurring/') && !/\/(anonymous|viewer|invalid|success)$/.test(c.name));
  assert.equal(steps.length, 30);
  assert.equal(requests.length, 301);
  const at = (name) => requests.findIndex((c) => c.name === name);
  assert.equal(requests[at('deleteStockRecurring/success') + 1], steps[0]);
  assert.ok(at(steps.at(-1).name) < at('deleteStock/success'));
  // One run books a whole-share and a fractional trade, one cannot afford a share and one has no trades.
  const run = (name) => steps.find((c) => c.name.endsWith('/' + name)).expect;
  assert.deepEqual(run('first'), { '/generated': 2, '/skipped': 2 });
  assert.deepEqual(run('restored'), { '/generated': 0, '/skipped': 0 });
  assert.equal(new Set(steps.map((c) => c.headers['X-Ledger-Id'])).size, 1);
});

test('successful token revocations must assert a zero-length body on both stations', () => {
  const group = scenarios.filter((c) => c.operation === 'createOauthRevoke');
  for (const kind of ['viewer', 'success']) {
    const request = requestsFor(group.filter((c) => c.kind === kind))[0];
    assert.equal(request.expectEmpty, true);
    assert.throws(() => coverage(group.map((c) => c.kind === kind ? { ...c, expectEmpty: false } : c)),
      /revocation must return an empty 200/);
  }
});

test('fixed-clock timestamps must be validated and included in the comparison', () => {
  const requests = requestsFor(scenarios);
  assert.equal(requests.filter((c) => 'ignore' in c).length, 0);
  const checked = requests.filter((c) => c.timestamps);
  assert.equal(checked.length, 101);
  assert.equal(checked.flatMap((c) => c.timestamps).length, 145);
  assert.deepEqual(checked.find((c) => c.name === 'getDashboard/success').timestamps, ['/dataStatus/generatedAt']);
});

test('the quote fixture distinguishes a missing symbol from an invalid symbol', () => {
  const quotes = requestsFor(scenarios.filter((c) => c.operation === 'getTwseStock'));
  const missing = quotes.find((c) => c.name.endsWith('/not-found'));
  assert.equal(missing?.expectStatus, 200);
  assert.equal(missing.path, '/api/twse/stock/0000');
  assert.deepEqual(missing.expect, { '/found': false });
  assert.deepEqual(missing.headers, quotes.find((c) => c.name.endsWith('/success')).headers);
});

test('INV-01 rejects a pair, preserves the partial binding, then replaces it with the other expense', () => {
  const requests = requestsFor(suites.get('api'));
  for (const op of ['getInvoiceCandidates', 'getV1InvoiceCandidates']) {
    const { expect } = requests.find((r) => r.name === op + '/success');
    assert.equal(expect['/candidates/0/id'], '{{invoiceTx}}');
    assert.equal(expect['/candidates/1/id'], '{{invoiceOther}}');
    assert.equal(expect['/candidates/0/amount'], 100);
    assert.equal(expect['/candidates/1/amount'], 20);
  }
  const start = requests.findIndex((r) => r.name === 'patchV1Invoice/inv01-pair');
  assert.ok(start > 0);
  const [pair, stillLinked, replace, unlink] = requests.slice(start, start + 4);
  assert.deepEqual(pair.body.transactionId, ['{{invoiceTx}}', '{{invoiceOther}}']);
  assert.equal(pair.expectStatus, 400);
  assert.equal(stillLinked.method, 'GET');
  assert.equal(stillLinked.expect['/transactionId'], '{{invoiceTx}}');
  assert.equal(stillLinked.expect['/paidAmount'], 100);
  assert.equal(stillLinked.expect['/items/0/netAmount'], 100);
  assert.equal(replace.body.transactionId, '{{invoiceOther}}');
  assert.equal(replace.expect['/items/0/netAmount'], 20);
  assert.equal(unlink.name, 'patchV1Invoice/success');
  assert.equal(unlink.expect['/matchReason'], 'released');
  for (const req of [pair, stillLinked, replace]) assert.deepEqual(req.headers, unlink.headers);
});

test('INV-02 changes the bound expense, reconfirms it, then checks both release paths', () => {
  const requests = requestsFor(suites.get('api'));
  const start = requests.findIndex((r) => r.name === 'patchV1Invoice/success');
  assert.ok(start > 0);
  const [bind, change, pending, confirm, income, invalidated, rebind, remove, deleted, candidates] =
    requests.slice(start + 1, start + 11);
  assert.equal(bind.name, 'patchV1Invoice/inv02-bind');
  assert.equal(bind.body.transactionId, '{{invoiceOther}}');
  assert.equal(bind.expect['/paidAmount'], 20);
  assert.equal(change.path, '/api/v1/transactions/{{invoiceOther}}');
  assert.equal(change.body.amount, 25);
  assert.equal(pending.expect['/bindingStatus'], 'linked');
  assert.equal(pending.expect['/allocationStatus'], 'pending');
  assert.equal(pending.expect['/items/0/netAmount'], null);
  assert.equal(confirm.body.transactionId, bind.body.transactionId);
  assert.equal(confirm.expect['/items/0/netAmount'], 25);
  assert.equal(income.body.type, 'income');
  assert.equal(income.path, change.path);
  assert.equal(rebind.body.transactionId, '{{invoiceTx}}');
  assert.equal(remove.method, 'DELETE');
  assert.equal(remove.path, '/api/v1/transactions/{{invoiceTx}}');
  for (const req of [invalidated, deleted]) {
    assert.equal(req.method, 'GET');
    assert.equal(req.expect['/transactionId'], null);
    assert.equal(req.expect['/matchReason'], 'released');
  }
  assert.deepEqual(candidates.expect['/candidates'], []);
  for (const req of requests.slice(start + 1, start + 11)) {
    assert.deepEqual(req.headers, requests[start].headers);
    assert.equal(req.expectStatus, 200);
  }
});

test('both invoice routes read up to 64 KiB and reject one extra byte before processing', () => {
  for (const operation of ['patchInvoice', 'patchV1Invoice']) {
    const cases = scenarios.filter((c) => c.operation === operation);
    const invalid = cases.find((c) => c.kind === 'invalid');
    const requests = requestsFor(cases);
    for (const [suffix, size, status, code] of [
      ['at-limit', 65536, 400, 'ValidationError'],
      ['too-large', 65537, 413, 'PayloadTooLarge'],
    ]) {
      const probe = requests.find((c) => c.name === operation + '/' + suffix);
      assert.equal(probe?.expectStatus, status);
      assert.deepEqual(probe.headers, invalid.headers);
      assert.equal(probe.path, invalid.path);
      assert.equal(probe.method, 'PATCH');
      assert.equal(Buffer.byteLength(JSON.stringify(probe.body)), size);
      assert.equal(probe.expect['/code'], code);
    }
  }
});
