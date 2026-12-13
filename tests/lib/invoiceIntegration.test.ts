import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import test, { after } from 'node:test';

if (!process.env.DATABASE_URL) {
  test('invoice integration requires PostgreSQL', { skip: true }, () => {});
} else {
  process.env.INVOS_CONNECTION_ENCRYPTION_KEY = Buffer.alloc(32, 7).toString('base64');

  const { NextRequest } = await import('next/server');
  const { Client } = await import('pg');
  const { initDB, getDB, queryOne } = await import('../../lib/db.ts');
  const { uid } = await import('../../lib/userDefaults.ts');
  const { createApiToken } = await import('../../lib/apiTokenAuth.ts');
  const { createLoginSession } = await import('../../lib/sessionHelpers.ts');
  const { exportUserBundle, restoreUserBundle } = await import('../../lib/userDataBundle.ts');
  const { getInvoiceDetail, importInvoices, listInvoices, retryPendingInvoiceMatches, updateInvoiceAllocation, writeInvoices } = await import('../../lib/invoiceStore.ts');
  const { default: JSZip } = await import('jszip');
  const settingsRoute = await import('../../app/api/invoices/settings/route.ts');
  const webSyncRoute = await import('../../app/api/invoices/sync/route.ts');
  const listRoute = await import('../../app/api/v1/invoices/route.ts');
  const detailRoute = await import('../../app/api/v1/invoices/[id]/route.ts');
  const publicCandidatesRoute = await import('../../app/api/v1/invoices/[id]/candidates/route.ts');
  const publicSettingsRoute = await import('../../app/api/v1/invoices/settings/route.ts');
  const syncRoute = await import('../../app/api/v1/invoices/sync/route.ts');
  const invoiceRoute = await import('../../app/api/invoices/[id]/route.ts');
  const candidatesRoute = await import('../../app/api/invoices/[id]/candidates/route.ts');
  const statsRoute = await import('../../app/api/v1/stats/summary/route.ts');
  const transactionsRoute = await import('../../app/api/transactions/route.ts');
  const ledgersRoute = await import('../../app/api/ledgers/route.ts');
  const dashboardRoute = await import('../../app/api/dashboard/route.ts');
  const categoryRoute = await import('../../app/api/categories/[id]/route.ts');

  await initDB();
  const db = getDB();
  after(() => db.close());

  function user() {
    const id = uid();
    db.run('INSERT INTO users (id, email, password_hash, display_name, created_at) VALUES (?, ?, ?, ?, ?)',
      [id, id + '@test.local', 'test', 'Invoice fixture', '2026-11-01']);
    return id;
  }

  function expense(userId: string, date: string, amount: number, categoryId: string, currency = 'TWD') {
    const id = uid();
    db.run(`
      INSERT INTO transactions (id, user_id, type, date, currency, amount, twd_amount, original_amount, category_id, note)
      VALUES (?, ?, 'expense', ?, ?, ?, ?, ?, ?, '測試支出')
    `, [id, userId, date, currency, amount, amount, amount, categoryId]);
    return id;
  }

  function writeInAnotherSession(sql: string, values: string[]) {
    const script = `
      const { Client } = require('pg');
      (async () => {
        const client = new Client({ connectionString: process.env.DATABASE_URL });
        try {
          const { sql, values } = JSON.parse(require('fs').readFileSync(0, 'utf8'));
          await client.connect();
          await client.query(sql, values);
        } finally {
          await client.end();
        }
      })().catch(error => { console.error(error.message); process.exitCode = 1; });
    `;
    const child = spawnSync(process.execPath, ['-e', script], {
      input: JSON.stringify({ sql, values }), encoding: 'utf8', timeout: 5000,
    });
    assert.equal(child.status, 0, child.error?.message ?? child.stderr);
  }

  async function json(response: Response, expectedStatus = 200) {
    const data = await response.json();
    assert.equal(response.status, expectedStatus, JSON.stringify(data));
    return data;
  }

  test('transaction invoice summaries are opt-in and scoped to a personal ledger', async () => {
    const owner = user();
    const outsider = user();
    const ownerSession = createLoginSession(owner, 0, {}).token;
    const outsiderSession = createLoginSession(outsider, 0, {}).token;
    const issueDate = '2026-11-20';
    const txId = expense(owner, issueDate, 120, '');
    const unlinkedExpense = expense(owner, issueDate, 50, '');
    const importedInvoice = {
      invoiceNumber: 'AB00000177', issueDate, issuedAt: issueDate,
      sellerName: '測試店家', sellerId: '', invoiceTotal: 120, detailsDiscountTotal: '0', items: [],
    };
    writeInvoices(owner, () => importInvoices(owner, '11512', [importedInvoice]));
    const invoice = listInvoices(owner, null, 1, 10).invoices[0];
    assert.equal(invoice.transactionId, txId);

    function web(path: string, options: { token?: string; ledgerId?: string; method?: string; body?: unknown } = {}) {
      return new NextRequest('http://localhost' + path, {
        method: options.method ?? 'GET',
        headers: {
          Cookie: 'authToken=' + (options.token ?? ownerSession),
          Origin: 'http://localhost',
          'Content-Type': 'application/json',
          ...(options.ledgerId && { 'x-ledger-id': options.ledgerId }),
        },
        body: options.body === undefined ? undefined : JSON.stringify(options.body),
      });
    }

    const listPath = '/api/transactions?includeLinkedInvoice=1';
    const listed = await json(await transactionsRoute.GET(web(listPath)));
    assert.equal(listed.total, 2);
    assert.deepEqual(listed.items.find((row: { id: string }) => row.id === txId).linkedInvoice, {
      id: invoice.id, invoiceNumber: importedInvoice.invoiceNumber, sellerName: importedInvoice.sellerName,
    });
    assert.equal(listed.data.find((row: { id: string }) => row.id === unlinkedExpense).linkedInvoice, null);
    const legacy = await json(await transactionsRoute.GET(web('/api/transactions')));
    assert.equal(Object.hasOwn(legacy.data[0], 'linkedInvoice'), false);

    const outsiderTx = expense(outsider, issueDate, 120, '');
    const other = await json(await transactionsRoute.GET(web(listPath, { token: outsiderSession })));
    assert.deepEqual(other.data.map((row: { id: string; linkedInvoice: unknown }) => [row.id, row.linkedInvoice]), [[outsiderTx, null]]);

    const shared = await json(await ledgersRoute.POST(web('/api/ledgers', { method: 'POST', body: { name: '發票驗證共享帳本' } })), 201);
    const sharedOwner = String(queryOne('SELECT data_owner_id FROM financial_ledgers WHERE id = ?', [shared.id])?.data_owner_id);
    const sharedTx = expense(sharedOwner, issueDate, 120, '');
    const sharedRows = await json(await transactionsRoute.GET(web(listPath, { ledgerId: shared.id })));
    assert.deepEqual(sharedRows.data.map((row: { id: string; linkedInvoice: unknown }) => [row.id, row.linkedInvoice]), [[sharedTx, null]]);

    const detailPath = '/api/invoices/' + invoice.id;
    const context = { params: Promise.resolve({ id: invoice.id }) };
    await json(await invoiceRoute.GET(web(detailPath, { ledgerId: shared.id }), context), 403);
    await json(await invoiceRoute.GET(web(detailPath, { token: outsiderSession }), context), 404);
    await json(await invoiceRoute.PATCH(web(detailPath, { method: 'PATCH', body: { transactionId: null } }), context));
    const after = await json(await transactionsRoute.GET(web(listPath)));
    assert.ok(after.data.every((row: { linkedInvoice: unknown }) => row.linkedInvoice === null));
    assert.equal((await json(await invoiceRoute.GET(web(detailPath), context))).transactionId, null);
  });

  test('re-sync combines observable item discounts within the receipt discount total', () => {
    const owner = user();
    const issueDate = '2026-11-03';
    const base = { invoiceNumber: 'AB00000115', issueDate, issuedAt: issueDate + 'T12:00:00+08:00', sellerName: '測試店家', sellerId: '' };
    const item = (name: string, subtotal: string, adjustedSubtotal = subtotal) => ({
      name, subtotal, adjustedSubtotal, quantity: null, unitPrice: null,
    });
    expense(owner, issueDate, 110, '');
    writeInvoices(owner, () => importInvoices(owner, '11512', [{
      ...base, invoiceTotal: 110, detailsDiscountTotal: '40', items: [item('食材', '100', '80'), item('紙巾', '50')],
    }]));
    const listed = listInvoices(owner, null, 1, 10).invoices[0];
    assert.deepEqual(getInvoiceDetail(owner, listed.id).items.map(({ netAmount }) => netAmount), [68, 42]);
    writeInvoices(owner, () => importInvoices(owner, '11512', [{
      ...base, invoiceTotal: 110, detailsDiscountTotal: '40', items: [item('食材', '100'), item('紙巾', '50', '30')],
    }]));
    assert.deepEqual(getInvoiceDetail(owner, listed.id).items.map(({ netAmount }) => netAmount), [80, 30]);
    writeInvoices(owner, () => importInvoices(owner, '11512', [{
      ...base, invoiceTotal: 110, detailsDiscountTotal: '60', items: [item('食材', '120', '60'), item('紙巾', '50')],
    }]));
    assert.deepEqual(getInvoiceDetail(owner, listed.id).items.map(({ netAmount }) => netAmount), [80, 30]);

    const incomplete = { ...base, invoiceNumber: 'AB00000116', invoiceTotal: 120 };
    expense(owner, issueDate, 120, '');
    writeInvoices(owner, () => importInvoices(owner, '11512', [{
      ...incomplete, detailsDiscountTotal: '30', items: [],
    }]));
    writeInvoices(owner, () => importInvoices(owner, '11512', [{
      ...incomplete, detailsDiscountTotal: '0', items: [item('食材', '100'), item('紙巾', '40')],
    }]));
    const pending = listInvoices(owner, null, 1, 10).invoices.find((entry) => entry.invoiceNumber === incomplete.invoiceNumber)!;
    const partialDetail = getInvoiceDetail(owner, pending.id);
    assert.equal(partialDetail.allocationStatus, 'pending');
    const manuallyAssigned = updateInvoiceAllocation(owner, pending.id, {
      allocationMethod: 'manual', voucherAmount: null,
      items: partialDetail.items.map((line, index) => ({
        id: line.id, categoryId: null, manualAmount: index === 0 ? 120 : 0,
      })),
    });
    assert.equal(manuallyAssigned.items[0].manualAmount, 120);
    assert.equal(manuallyAssigned.allocationStatus, 'pending');
  });

  test('invoice endpoints import, expose unlinked records, bind uniquely, preserve edits and report the payment once', async (t) => {
    const owner = user();
    const outsider = user();
    const token = createApiToken(owner, 'Invoice fixture', ['invoices:read', 'invoices:sync', 'transactions:read']).token;
    const readOnly = createApiToken(owner, 'Read invoices', ['invoices:read']).token;
    const syncOnly = createApiToken(owner, 'Sync invoices', ['invoices:sync']).token;
    const editOnly = createApiToken(owner, 'Edit invoices', ['invoices:write']).token;
    const settingsOnly = createApiToken(owner, 'Manage invoice settings', ['invoices:settings:write']).token;
    const transactionsOnly = createApiToken(owner, 'Read transactions', ['transactions:read']).token;
    const outsiderToken = createApiToken(outsider, 'Invoices and transactions', ['invoices:read', 'invoices:write', 'transactions:read']).token;
    const session = createLoginSession(owner, 0, {}).token;
    const category = (name: string) => {
      const id = uid();
      db.run("INSERT INTO categories (id, user_id, name, type) VALUES (?, ?, ?, 'expense')", [id, owner, name]);
      return id;
    };
    const receiptCategory = category('原始分類');
    const grocery = category('食品');
    const household = category('家用品');
    const inputItems = [{ name: '食材', subtotal: 100 }, { name: '紙巾', subtotal: 50 }];
    const invoice = (index: number, date: string, total: number, items: Array<{ name: string; subtotal?: number; id?: string; applies_to_item_id?: string }> = inputItems) => ({
      invoice_number: 'AB' + String(index).padStart(8, '0'),
      invoice_datetime: date + ' 14:00:00 +0800',
      price: total.toFixed(2),
      local_price: total.toFixed(2),
      currency: 'TWD',
      seller: { name: '測試店家' },
      items: items.map(({ subtotal, ...item }) => ({ ...item, total_price: subtotal?.toFixed(2) })),
    });
    const normal = invoice(1, '2026-11-05', 120);
    const unmatched = invoice(2, '2026-11-06', 120, [{ name: '食材', subtotal: 100 }]);
    const ambiguous = invoice(3, '2026-11-07', 150);
    const voucher = invoice(4, '2026-11-08', 150);
    const pairedExpense = expense(owner, '2026-11-05', 120, receiptCategory);
    const originalCandidate = expense(owner, '2026-11-07', 150, receiptCategory);
    const movedCandidate = expense(owner, '2026-11-07', 150, receiptCategory);
    const voucherExpense = expense(owner, '2026-11-08', 120, receiptCategory);
    const foreignExpense = expense(outsider, '2026-11-08', 120, receiptCategory);
    let pages = [[invoice(1, '2026-11-05', 120, [{ name: '食材' }, inputItems[1]]), unmatched], [ambiguous, voucher, invoice(5, '2026-11-09', 0, [])]];
    let failPage = 2;
    let currentPeriodCalls = 0;

    const originalFetch = globalThis.fetch;
    globalThis.fetch = async (input, init) => {
      assert.equal(String(input), 'https://mdata-mcp.invos.com.tw/invoice/mcp');
      assert.equal(init?.redirect, 'error');
      assert.equal(new Headers(init?.headers).get('authorization'), 'Bearer inv_fixture_token');
      if (init?.method !== 'POST') return new Response(null, { status: 405 });
      const message = JSON.parse(String(init.body));
      if (message.id === undefined) return new Response(null, { status: 202 });
      const params = message.params;
      let result: unknown;
      if (message.method === 'initialize') {
        result = { protocolVersion: params.protocolVersion, capabilities: { tools: {} }, serverInfo: { name: 'fixture', version: '1.0' } };
      } else if (params.name === 'get_current_invoice_period') {
        currentPeriodCalls += 1;
        result = { content: [], structuredContent: { period: '11512' } };
      } else {
        assert.equal(params.name, 'list_invoices');
        assert.equal(params.arguments.period, '11512');
        const page = params.arguments.page;
        if (page === failPage) return new Response(null, { status: 503 });
        const data = {
          invoices: pages[page - 1],
          paging: { current_page: page, total_pages: pages.length, total_count: pages.flat().length },
        };
        result = { content: [{ type: 'text', text: JSON.stringify(data) }] };
      }
      return Response.json({ jsonrpc: '2.0', id: message.id, result });
    };

    const request = (path: string, options: { method?: string; body?: unknown; bearer?: string; browser?: boolean } = {}) =>
      new NextRequest('http://localhost' + path, {
        method: options.method ?? 'GET',
        headers: {
          authorization: 'Bearer ' + (options.bearer ?? token),
          'content-type': 'application/json',
          ...(options.browser ? { Cookie: 'authToken=' + session, Origin: 'http://localhost', authorization: '' } : {}),
        },
        body: options.body === undefined ? undefined : JSON.stringify(options.body),
      });
    const ctx = (id: string) => ({ params: Promise.resolve({ id }) });
    const web = (path: string, method = 'GET', body?: unknown) => request(path, { method, body, browser: true });
    const sync = (bearer = token, body?: { period: string }) =>
      syncRoute.POST(request('/api/v1/invoices/sync', { method: 'POST', bearer, body }));
    const detail = (id: string) => detailRoute.GET(request('/api/v1/invoices/' + id), ctx(id));
    const edit = (id: string, body: unknown) => invoiceRoute.PATCH(web('/api/invoices/' + id, 'PATCH', body), ctx(id));
    const editViaApi = (id: string, body: unknown, bearer = editOnly) =>
      detailRoute.PATCH(request('/api/v1/invoices/' + id, { method: 'PATCH', bearer, body }), ctx(id));
    const settingsPath = '/api/v1/invoices/settings';
    const putSettings = (body: unknown, bearer = settingsOnly) =>
      publicSettingsRoute.PUT(request(settingsPath, { method: 'PUT', bearer, body }));
    const disconnect = (bearer = settingsOnly, body?: unknown) =>
      publicSettingsRoute.DELETE(request(settingsPath, { method: 'DELETE', bearer, body }));

    try {
      const connection = {
        allocationMethod: 'proportional', token: 'inv_fixture_token',
      };
      await json(await publicSettingsRoute.GET(request(settingsPath, { bearer: '' })), 401);
      await json(await putSettings(connection, readOnly), 403);
      await json(await disconnect(editOnly), 403);
      await json(await sync(settingsOnly), 403);
      await json(await publicSettingsRoute.GET(request(settingsPath, { bearer: settingsOnly })), 403);
      assert.deepEqual(await json(await publicSettingsRoute.GET(request(settingsPath, { bearer: readOnly }))),
        { configured: true, connected: false, allocationMethod: 'proportional' });
      const settingsResponse = await putSettings(connection);
      assert.equal(settingsResponse.headers.get('cache-control'), 'no-store');
      const settings = await json(settingsResponse);
      assert.deepEqual(settings, { configured: true, connected: true, allocationMethod: 'proportional' });
      const stored = queryOne('SELECT token_ciphertext FROM invos_connections WHERE user_id = ?', [owner]);
      assert.ok(typeof stored?.token_ciphertext === 'string' && !stored.token_ciphertext.includes(connection.token));
      const shared = await json(await ledgersRoute.POST(web('/api/ledgers', 'POST', { name: '發票 API 共享帳本' })), 201);
      assert.equal((await json(await publicSettingsRoute.GET(request(settingsPath + '?ledgerId=' + shared.id)), 403)).code,
        'PersonalLedgerRequired');
      assert.equal((await json(await putSettings({ allocationMethod: 'manual', ledgerId: shared.id }), 403)).code,
        'PersonalLedgerRequired');
      assert.equal((await json(await disconnect(settingsOnly, { ledgerId: shared.id }), 403)).code,
        'PersonalLedgerRequired');
      assert.equal((await json(await putSettings({ allocationMethod: 'manual', ledgerId: [] }), 400)).code,
        'ValidationError');
      assert.equal((await json(await disconnect(settingsOnly, { ledgerId: 1 }), 400)).code, 'ValidationError');
      await json(await publicSettingsRoute.GET(request(settingsPath + '?ledgerId=' + shared.id, { bearer: outsiderToken })), 404);
      assert.deepEqual(await json(await settingsRoute.GET(web('/api/invoices/settings'))), settings);
      await json(await sync(readOnly), 403);
      await json(await listRoute.GET(request('/api/v1/invoices', { bearer: syncOnly })), 403);
      await json(await sync(), 502);
      assert.equal((await json(await listRoute.GET(request('/api/v1/invoices')))).counts.total, 0);

      failPage = 0;
      assert.equal((await json(await webSyncRoute.POST(web('/api/invoices/sync', 'POST')))).imported, 5);
      const all = await json(await listRoute.GET(request('/api/v1/invoices')));
      assert.deepEqual(all.counts, { total: 5, linked: 1, unlinked: 4 });
      const byNumber = new Map<string, any>(all.invoices.map((row: any) => [row.invoiceNumber, row]));
      assert.equal(byNumber.get(normal.invoice_number).transactionId, pairedExpense);
      const initialNormal = await json(await detail(byNumber.get(normal.invoice_number).id));
      assert.equal(initialNormal.allocationStatus, 'pending');
      const unmatchedId = byNumber.get(unmatched.invoice_number).id;
      const voucherId = byNumber.get(voucher.invoice_number).id;
      const unlinked = await json(await listRoute.GET(request('/api/v1/invoices?bindingStatus=unlinked')));
      assert.equal(unlinked.invoices.length, 4);
      const prepare = db.prepare.bind(db);
      const unlinkDuringList = t.mock.method(db, 'prepare', (sql: string) => {
        if (sql.includes('ORDER BY i.issue_date DESC')) {
          writeInAnotherSession('UPDATE expense_invoices SET transaction_id = NULL, bound_amount = NULL WHERE id = $1',
            [initialNormal.id]);
        }
        return prepare(sql);
      });
      try {
        const linked = await json(await listRoute.GET(request('/api/v1/invoices?bindingStatus=linked')));
        assert.equal(linked.counts.linked, 1);
        assert.deepEqual(linked.invoices.map((row: any) => row.id), [initialNormal.id]);
      } finally {
        unlinkDuringList.mock.restore();
      }
      assert.equal((await json(await detail(initialNormal.id))).bindingStatus, 'unlinked');
      // Mixed edit kinds are rejected instead of silently dropping fields.
      await json(await edit(initialNormal.id, {
        transactionId: pairedExpense, items: [],
      }), 400);
      assert.equal((await json(await detail(initialNormal.id))).bindingStatus, 'unlinked');
      assert.equal((await json(await edit(initialNormal.id, {
        transactionId: pairedExpense,
      }))).transactionId, pairedExpense);
      assert.equal(byNumber.get(ambiguous.invoice_number).matchReason, 'multiple_matches');
      assert.equal(byNumber.get(unmatched.invoice_number).matchReason, 'no_match');
      assert.equal((await json(await detail(unmatchedId))).items.length, 1);
      const fullyCovered = await json(await detail(byNumber.get('AB00000005').id));
      assert.equal(fullyCovered.paidAmount, 0);
      assert.equal(fullyCovered.bindingStatus, 'unlinked');
      assert.deepEqual(fullyCovered.items, []);
      await json(await detailRoute.GET(request('/api/v1/invoices/' + unmatchedId, { bearer: outsiderToken }), ctx(unmatchedId)), 404);

      const earlier = await json(await detail(unmatchedId));
      const possibleVoucher = {
        allocationMethod: 'proportional',
        voucherAmount: 120,
        items: [{ id: earlier.items[0].id, categoryId: grocery, manualAmount: null }],
      };
      await json(await edit(unmatchedId, possibleVoucher));
      assert.equal((await json(await detail(unmatchedId))).paidAmount, null);
      await json(await edit(unmatchedId, { ...possibleVoucher, voucherAmount: 119, fullyVoucherCovered: true }), 400);
      const covered = await json(await edit(unmatchedId, { ...possibleVoucher, fullyVoucherCovered: true }));
      assert.equal(covered.invoiceTotal, 120);
      assert.equal(covered.paidAmount, 0);
      assert.equal(covered.voucherAmount, 120);
      assert.equal(covered.bindingStatus, 'unlinked');
      assert.equal(covered.matchReason, 'fully_covered');
      assert.equal(covered.items[0].netAmount, 0);
      db.run('BEGIN');
      const lateExpense = expense(owner, '2026-11-06', 120, receiptCategory);
      const duplicate = expense(owner, '2026-11-06', 120, receiptCategory);
      db.run('COMMIT');
      assert.equal((await json(await detail(unmatchedId))).matchReason, 'fully_covered');
      await json(await edit(unmatchedId, { transactionId: lateExpense }), 409);
      assert.deepEqual((await json(await candidatesRoute.GET(web('/api/invoices/' + unmatchedId + '/candidates'), ctx(unmatchedId)))).candidates, []);
      await json(await edit(unmatchedId, { ...possibleVoucher, fullyVoucherCovered: false }));
      assert.equal((await json(await detail(unmatchedId))).matchReason, 'multiple_matches');
      db.run('DELETE FROM transactions WHERE user_id = ? AND id = ?', [owner, duplicate]);
      const linkedPartial = await json(await detail(unmatchedId));
      assert.equal(linkedPartial.transactionId, lateExpense);
      assert.equal(linkedPartial.allocationStatus, 'pending');
      const removing = new Client({ connectionString: process.env.DATABASE_URL });
      const concurrent = new Client({ connectionString: process.env.DATABASE_URL });
      await removing.connect();
      await concurrent.connect();
      try {
        await removing.query('BEGIN');
        await removing.query('DELETE FROM transactions WHERE id = $1', [lateExpense]);
        await concurrent.query('BEGIN');
        const lock = await concurrent.query(
          "SELECT pg_try_advisory_xact_lock(hashtextextended('assetpilot:expense-invoices:' || $1, 0)) AS available",
          [owner],
        );
        assert.equal(lock.rows[0].available, false, 'Deletion locks the ledger before its FK action');
      } finally {
        await Promise.all([removing.end(), concurrent.end()]);
      }
      const originalClassification = await json(await statsRoute.GET(request('/api/v1/stats/summary?from=2026-11-06&to=2026-11-06')));
      assert.deepEqual(originalClassification.expense.categoryBreakdown.map((row: any) => [row.parentName, row.total]),
        [['原始分類', 120]]);
      db.run('UPDATE transactions SET amount = ? WHERE id = ?', [149, movedCandidate]);
      assert.equal((await json(await detail(byNumber.get(ambiguous.invoice_number).id))).transactionId, originalCandidate);
      db.run("UPDATE transactions SET type = 'income' WHERE id = ?", [originalCandidate]);
      assert.equal((await json(await detail(byNumber.get(ambiguous.invoice_number).id))).bindingStatus, 'unlinked');
      const candidates = await json(await candidatesRoute.GET(web('/api/invoices/' + voucherId + '/candidates'), ctx(voucherId)));
      assert.deepEqual(candidates.candidates.map((row: any) => row.id), [voucherExpense]);
      const candidatePath = '/api/v1/invoices/' + voucherId + '/candidates';
      const apiCandidates = (query = '', bearer = token) =>
        publicCandidatesRoute.GET(request(candidatePath + query, { bearer }), ctx(voucherId));
      assert.deepEqual(await json(await apiCandidates()), {
        candidates: [{ id: voucherExpense, date: '2026-11-08', amount: 120, note: '測試支出' }],
      });
      assert.deepEqual((await json(await apiCandidates('?date=2026-11-05'))).candidates, []);
      await json(await apiCandidates('?date=2026-11-31'), 400);
      assert.equal((await json(await apiCandidates('', readOnly), 403)).code, 'InsufficientScope');
      assert.equal((await json(await apiCandidates('', transactionsOnly), 403)).code, 'InsufficientScope');
      await json(await apiCandidates('', editOnly), 403);
      await json(await apiCandidates('', outsiderToken), 404);
      await json(await editViaApi(voucherId, { transactionId: voucherExpense }, readOnly), 403);
      await json(await editViaApi(voucherId, { transactionId: voucherExpense }, syncOnly), 403);
      await json(await editViaApi(voucherId, { transactionId: voucherExpense }, settingsOnly), 403);
      await json(await editViaApi(voucherId, { transactionId: foreignExpense }, outsiderToken), 404);
      await json(await editViaApi(voucherId, { transactionId: foreignExpense }), 404);
      await json(await editViaApi(voucherId, { transactionId: voucherExpense, ledgerId: shared.id }), 403);
      await json(await editViaApi(voucherId, { transactionId: voucherExpense, ledgerId: null }), 400);
      await json(await editViaApi(voucherId, { transactionId: voucherExpense, voucherAmount: 30 }), 400);
      const bound = await json(await editViaApi(voucherId, { transactionId: voucherExpense }));
      assert.deepEqual(bound.items.map((item: any) => item.netAmount), [80, 40]);
      db.run('UPDATE transactions SET amount = 151 WHERE id = ?', [voucherExpense]);
      const withExtraPayment = await json(await edit(voucherId, { transactionId: voucherExpense }));
      assert.equal(withExtraPayment.allocationStatus, 'ready');
      assert.deepEqual(withExtraPayment.items.map((item: any) => item.netAmount), [101, 50]);
      db.run('UPDATE transactions SET amount = 120 WHERE id = ?', [voucherExpense]);
      await json(await edit(voucherId, { transactionId: voucherExpense }));

      const manual = {
        allocationMethod: 'manual',
        voucherAmount: 30,
        items: [
          { id: bound.items[0].id, categoryId: grocery, manualAmount: 90 },
          { id: bound.items[1].id, categoryId: household, manualAmount: 30 },
        ],
      };
      assert.equal((await json(await editViaApi(voucherId, {
        ...manual, items: [{ ...manual.items[0], manualAmount: 99 }, manual.items[1]],
      }), 400)).code, 'InvoiceAllocationTotal');
      const edited = await json(await editViaApi(voucherId, manual));
      assert.equal(edited.paidAmount, 120);
      assert.equal(edited.invoiceTotal, 150);
      assert.equal(edited.voucherAmount, 30);
      assert.deepEqual(edited.items.map((item: any) => item.netAmount), [90, 30]);

      // A single item's category can be adjusted on its own, from either the
      // web or the public API, without rewriting the allocation around it.
      const recategorized = await json(await edit(voucherId, {
        itemCategories: [{ id: edited.items[0].id, categoryId: receiptCategory }],
      }));
      assert.deepEqual(recategorized.items.map((item: any) => item.categoryId), [receiptCategory, household]);
      assert.deepEqual(recategorized.items.map((item: any) => item.manualAmount), [90, 30]);
      assert.deepEqual(recategorized.items.map((item: any) => item.netAmount), [90, 30]);
      assert.equal(recategorized.allocationMethod, 'manual');
      assert.equal(recategorized.voucherAmount, 30);
      assert.equal(recategorized.allocationStatus, 'ready');
      const restoredCategory = await json(await editViaApi(voucherId, {
        itemCategories: [{ id: edited.items[0].id, categoryId: grocery }],
      }));
      assert.deepEqual(restoredCategory.items.map((item: any) => item.categoryId), [grocery, household]);

      // Category-only edits must not re-accept a changed payment amount:
      // the allocation stays pending until it is explicitly re-saved.
      db.run('UPDATE transactions SET amount = 151 WHERE id = ?', [voucherExpense]);
      const pendingRecategorized = await json(await edit(voucherId, {
        itemCategories: [{ id: edited.items[1].id, categoryId: grocery }],
      }));
      assert.equal(pendingRecategorized.allocationStatus, 'pending');
      assert.deepEqual(pendingRecategorized.items.map((item: any) => item.netAmount), [null, null]);
      await json(await edit(voucherId, {
        itemCategories: [{ id: edited.items[1].id, categoryId: household }],
      }));
      db.run('UPDATE transactions SET amount = 120 WHERE id = ?', [voucherExpense]);
      assert.equal((await json(await detail(voucherId))).allocationStatus, 'ready');

      // Malformed or mixed category-only edits are rejected, never partially applied.
      const incomeCategory = uid();
      db.run("INSERT INTO categories (id, user_id, name, type) VALUES (?, ?, '薪資', 'income')", [incomeCategory, owner]);
      const outsiderCategory = uid();
      db.run("INSERT INTO categories (id, user_id, name, type) VALUES (?, ?, '他人分類', 'expense')",
        [outsiderCategory, outsider]);
      await json(await edit(voucherId, { itemCategories: [] }), 400);
      await json(await edit(voucherId, {
        itemCategories: [
          { id: edited.items[0].id, categoryId: grocery },
          { id: edited.items[0].id, categoryId: household },
        ],
      }), 400);
      await json(await edit(voucherId, {
        itemCategories: [{ id: edited.items[0].id }],
      }), 400);
      await json(await edit(voucherId, {
        itemCategories: [{ id: edited.items[0].id, categoryId: grocery, manualAmount: 1 }],
      }), 400);
      await json(await edit(voucherId, {
        itemCategories: [{ id: edited.items[0].id, categoryId: incomeCategory }],
      }), 400);
      await json(await edit(voucherId, {
        itemCategories: [{ id: edited.items[0].id, categoryId: outsiderCategory }],
      }), 400);
      await json(await edit(voucherId, {
        itemCategories: [{ id: edited.items[0].id, categoryId: grocery }],
        voucherAmount: 0,
      }), 400);
      await json(await editViaApi(voucherId, {
        itemCategories: [{ id: edited.items[0].id, categoryId: grocery }],
        transactionId: null,
      }), 400);
      assert.equal((await json(await edit(voucherId, {
        itemCategories: [{ id: 'missing-item', categoryId: grocery }],
      }), 409)).code, 'InvoiceItemsChanged');
      await json(await editViaApi(voucherId, {
        itemCategories: [{ id: edited.items[0].id, categoryId: household }],
      }, readOnly), 403);
      const afterRejectedEdits = await json(await detail(voucherId));
      assert.deepEqual(afterRejectedEdits.items.map((item: any) => item.categoryId), [grocery, household]);
      assert.deepEqual(afterRejectedEdits.items.map((item: any) => item.manualAmount), [90, 30]);
      assert.equal(afterRejectedEdits.voucherAmount, 30);
      const stats = await json(await statsRoute.GET(request('/api/v1/stats/summary?from=2026-11-08&to=2026-11-08')));
      assert.equal(stats.expense.total, 120);
      assert.deepEqual(stats.expense.categoryBreakdown.map((row: any) => [row.parentName, row.total]), [['食品', 90], ['家用品', 30]]);
      const dashboard = await json(await dashboardRoute.GET(web('/api/dashboard?yearMonth=2026-11')));
      assert.deepEqual(dashboard.catBreakdown.filter((row: any) => [grocery, household].includes(row.parentId))
        .map((row: any) => [row.parentName, row.total]), [['食品', 90], ['家用品', 30]]);
      assert.equal(dashboard.comparison.drivers.find((row: any) => row.categoryId === grocery)?.current, 90);
      assert.equal(dashboard.comparison.currentTransactionCount, 5);

      const drilldown = (categoryId: string, fromReport = true) => transactionsRoute.GET(web(
        '/api/transactions?type=expense&includedInStats=1&dateFrom=2026-11-08&dateTo=2026-11-08&categoryMatch=exact&categoryId='
          + categoryId + (fromReport ? '&categorySource=report' : ''),
      ));
      const groceryDrilldown = await json(await drilldown(grocery));
      assert.deepEqual(groceryDrilldown.items.map((row: any) => [row.id, Number(row.amount), row.reportCategoryAmount]),
        [[voucherExpense, 120, 90]]);
      assert.equal((await json(await drilldown(household))).items[0].reportCategoryAmount, 30);
      assert.equal((await json(await drilldown(grocery, false))).total, 0);
      assert.equal((await json(await drilldown(receiptCategory))).total, 0);
      assert.equal((await json(await drilldown(receiptCategory, false))).total, 1);
      assert.equal((await json(await drilldown(receiptCategory, false))).items[0].reportCategoryAmount, undefined);

      const moveCategory = category('暫用品項分類');
      const alternate = { ...manual, items: [manual.items[0], { ...manual.items[1], categoryId: moveCategory }] };
      await json(await edit(voucherId, alternate));
      const changeAllocationDuringDetail = t.mock.method(db, 'prepare', (sql: string) => {
        if (sql.startsWith('SELECT * FROM expense_invoice_items WHERE user_id')) {
          writeInAnotherSession(`
            WITH changed AS (
              UPDATE expense_invoices SET voucher_amount = 25 WHERE id = $1 RETURNING id
            )
            UPDATE expense_invoice_items i SET manual_amount = CASE WHEN i.position = 0 THEN 85 ELSE 35 END
            FROM changed WHERE i.invoice_id = changed.id
          `, [voucherId]);
        }
        return prepare(sql);
      });
      try {
        const beforeChange = await json(await detail(voucherId));
        assert.equal(beforeChange.voucherAmount, 30);
        assert.deepEqual(beforeChange.items.map((item: any) => item.netAmount), [90, 30]);
      } finally {
        changeAllocationDuringDetail.mock.restore();
      }
      const changed = await json(await detail(voucherId));
      assert.equal(changed.voucherAmount, 25);
      assert.deepEqual(changed.items.map((item: any) => item.netAmount), [85, 35]);
      await json(await categoryRoute.PUT(web('/api/categories/' + moveCategory, 'PUT', {
        name: '暫用品項分類', type: 'income', color: '#94a3b8',
      }), ctx(moveCategory)));
      const afterTypeChange = await json(await detail(voucherId));
      assert.equal(afterTypeChange.items[1].categoryId, null);
      assert.equal(afterTypeChange.items[1].netAmount, 35);
      assert.equal((await json(await drilldown(receiptCategory))).items[0].reportCategoryAmount, 35);
      await json(await edit(voucherId, manual));

      db.run('UPDATE transactions SET amount = 100 WHERE id = ?', [voucherExpense]);
      const snapshotChange = t.mock.method(db, 'prepare', (sql: string) => {
        if (sql.includes('JOIN expense_invoice_items item')) {
          writeInAnotherSession('UPDATE transactions SET amount = 120 WHERE id = $1', [voucherExpense]);
        }
        return prepare(sql);
      });
      try {
        const changing = await json(await statsRoute.GET(request('/api/v1/stats/summary?from=2026-11-08&to=2026-11-08')));
        assert.equal(changing.expense.total, 100);
        assert.deepEqual(changing.expense.categoryBreakdown.map((row: any) => [row.parentName, row.total]), [['原始分類', 100]]);
      } finally {
        snapshotChange.mock.restore();
      }

      assert.deepEqual(await json(await putSettings({ allocationMethod: 'manual' })),
        { configured: true, connected: true, allocationMethod: 'manual' });
      const newInvoice = invoice(6, '2026-11-11', 120);
      const competitorA = invoice(7, '2026-11-12', 120);
      const competitorB = invoice(8, '2026-11-12', 120);
      const freedCandidate = invoice(9, '2026-11-08', 120);
      const manualA = invoice(10, '2026-11-14', 150);
      const manualB = invoice(11, '2026-11-14', 150);
      const afterCurrencyChange = invoice(12, '2026-11-15', 100, [
        { name: '食材', subtotal: 60 }, { name: '紙巾', subtotal: 40 },
      ]);
      const notInSnapshot = invoice(13, '2026-11-16', 80);
      const retryAfterRollback = invoice(14, '2026-11-17', 120);
      const manuallySelectedExpense = expense(owner, '2026-11-14', 120, receiptCategory);
      const remainingExpense = expense(owner, '2026-11-14', 150, receiptCategory);
      const convertedExpense = expense(owner, '2026-11-15', 100, receiptCategory, 'USD');
      expense(owner, '2026-11-12', 120, receiptCategory);
      const noteExpense = expense(owner, '2026-11-11', 120, receiptCategory);
      const rollbackExpense = expense(owner, '2026-11-17', 120, receiptCategory);
      pages = [
        [normal, invoice(2, '2026-11-06', 120), competitorA],
        [...pages[1], newInvoice, competitorB, freedCandidate, manualA, manualB, afterCurrencyChange, notInSnapshot, retryAfterRollback],
      ];
      const previousPeriodCalls = currentPeriodCalls;
      const noteEditor = new Client({ connectionString: process.env.DATABASE_URL });
      const abandonedEditor = new Client({ connectionString: process.env.DATABASE_URL });
      await Promise.all([noteEditor.connect(), abandonedEditor.connect()]);
      try {
        await noteEditor.query('BEGIN');
        await noteEditor.query('UPDATE transactions SET note = $1 WHERE id = $2', ['修改備註', noteExpense]);
        await abandonedEditor.query('BEGIN');
        await abandonedEditor.query('SELECT id FROM transactions WHERE id = $1 FOR UPDATE', [rollbackExpense]);
        const resync = await json(await sync(token, { period: '11512' }));
        assert.equal(resync.imported, 9);
        assert.equal(resync.alreadyImported, 5);
        const preUnlock = (await json(await listRoute.GET(request('/api/v1/invoices')))).invoices;
        assert.equal(preUnlock.find((row: any) => row.invoiceNumber === newInvoice.invoice_number).transactionId, null);
        assert.equal(preUnlock.find((row: any) => row.invoiceNumber === retryAfterRollback.invoice_number).matchReason, 'pending');
        await noteEditor.query('COMMIT');
        await abandonedEditor.query('ROLLBACK');
        const pendingRetry = await json(await listRoute.GET(request('/api/v1/invoices', { bearer: readOnly })));
        const pendingReceipt = pendingRetry.invoices.find((row: any) => row.invoiceNumber === retryAfterRollback.invoice_number);
        assert.equal(pendingReceipt.matchReason, 'pending', 'A read-only request must leave the binding unchanged');
        retryPendingInvoiceMatches();
      } finally {
        await Promise.all([noteEditor.end(), abandonedEditor.end()]);
      }
      assert.equal(currentPeriodCalls, previousPeriodCalls + 1);
      const after = await json(await listRoute.GET(request('/api/v1/invoices')));
      const entry = (number: string) => after.invoices.find((row: any) => row.invoiceNumber === number);
      assert.equal(entry(normal.invoice_number).allocationMethod, 'proportional');
      const refreshedNormal = await json(await detail(initialNormal.id));
      assert.equal(refreshedNormal.items[0].id, initialNormal.items[0].id);
      assert.equal(refreshedNormal.items[0].subtotal, '100');
      assert.equal(refreshedNormal.allocationStatus, 'ready');
      const filled = await json(await detail(unmatchedId));
      assert.equal(filled.allocationStatus, 'ready');
      assert.equal(filled.items[0].id, earlier.items[0].id);
      assert.equal(filled.items[0].categoryId, grocery);
      assert.deepEqual(filled.items.map((item: any) => item.netAmount), [80, 40]);
      assert.equal(entry(newInvoice.invoice_number).allocationMethod, 'manual');
      assert.equal(entry(newInvoice.invoice_number).transactionId, noteExpense);
      assert.equal(entry(retryAfterRollback.invoice_number).transactionId, rollbackExpense);
      assert.equal(entry(freedCandidate.invoice_number).transactionId, null);
      assert.equal(entry(manualA.invoice_number).matchReason, 'multiple_matches');
      await json(await edit(entry(manualA.invoice_number).id, { transactionId: manuallySelectedExpense }));
      assert.equal((await json(await detail(entry(manualB.invoice_number).id))).transactionId, remainingExpense);

      const beforeConversion = await json(await detail(entry(afterCurrencyChange.invoice_number).id));
      await json(await edit(beforeConversion.id, {
        allocationMethod: 'proportional', voucherAmount: null,
        items: beforeConversion.items.map((item: any, index: number) => ({
          id: item.id, categoryId: index === 0 ? grocery : null, manualAmount: null,
        })),
      }));
      const changeCurrency = t.mock.method(db, 'prepare', (sql: string) => {
        if (sql.includes('JOIN expense_invoice_items item')) {
          writeInAnotherSession("UPDATE transactions SET currency = 'TWD', category_id = $1 WHERE id = $2",
            [household, convertedExpense]);
        }
        return prepare(sql);
      });
      const oneDay = '/api/v1/stats/summary?from=2026-11-15&to=2026-11-15';
      try {
        const before = await json(await statsRoute.GET(request(oneDay)));
        assert.deepEqual(before.expense.categoryBreakdown.map((row: any) => [row.parentName, row.total]),
          [['原始分類', 100]]);
      } finally {
        changeCurrency.mock.restore();
      }
      const afterConversion = await json(await statsRoute.GET(request(oneDay)));
      assert.deepEqual(afterConversion.expense.categoryBreakdown.map((row: any) => [row.parentName, row.total]),
        [['食品', 60], ['家用品', 40]]);
      assert.equal(entry(competitorA.invoice_number).matchReason, 'multiple_matches');
      assert.equal(entry(competitorB.invoice_number).matchReason, 'multiple_matches');
      assert.equal((await json(await detail(voucherId))).items[0].manualAmount, 90);

      assert.equal((await json(await editViaApi(voucherId, { transactionId: null }))).matchReason, 'released');
      assert.equal((await json(await detail(entry(freedCandidate.invoice_number).id))).transactionId, voucherExpense);
      pages[0][0] = invoice(1, '2026-11-05', 120, [
        { ...inputItems[0], id: 'food' },
        inputItems[1],
        { name: '食材折扣', subtotal: -30, applies_to_item_id: 'food' },
      ]);
      await json(await sync());
      const refreshedDiscount = await json(await detail(initialNormal.id));
      assert.equal(refreshedDiscount.items[0].id, initialNormal.items[0].id);
      assert.deepEqual(refreshedDiscount.items.map((item: any) => item.netAmount), [70, 50]);
      pages[0][0] = normal;
      await json(await sync());
      const discountWithIncompleteResync = await json(await detail(initialNormal.id));
      assert.deepEqual(discountWithIncompleteResync.items.map((item: any) => item.netAmount), [70, 50]);
      const released = await json(await detail(voucherId));
      assert.equal(released.bindingStatus, 'unlinked');
      assert.equal(released.items[0].manualAmount, 90);
      const fallback = await json(await statsRoute.GET(request('/api/v1/stats/summary?from=2026-11-08&to=2026-11-08')));
      assert.equal(fallback.expense.total, 120);
      assert.equal(fallback.expense.categoryBreakdown[0].parentName, '原始分類');

      const concurrentExpense = uid();
      const bindDuringExport = t.mock.method(db, 'prepare', (sql: string) => {
        if (sql.startsWith('SELECT * FROM expense_invoices WHERE user_id')) {
          writeInAnotherSession(`
            INSERT INTO transactions (id, user_id, type, currency, date, amount)
            VALUES ($1, $2, 'expense', 'TWD', '2026-11-16', 80)
          `, [concurrentExpense, owner]);
        }
        return prepare(sql);
      });
      const bundle = await exportUserBundle(owner).finally(() => bindDuringExport.mock.restore());
      const zip = await JSZip.loadAsync(bundle.buffer);
      const invoiceRows = JSON.parse(await zip.file('data/expense_invoices.json')!.async('string'));
      const transactionRows = JSON.parse(await zip.file('data/transactions.json')!.async('string'));
      const exported = invoiceRows.find((row: any) => row.invoice_number === notInSnapshot.invoice_number);
      assert.equal(exported.transaction_id, null);
      assert.ok(!transactionRows.some((row: any) => row.id === concurrentExpense));
      assert.equal((await json(await detail(exported.id))).transactionId, concurrentExpense);
      assert.equal(zip.file('data/invos_connections.json'), null);
      assert.ok(zip.file('data/expense_invoices.json'));
      assert.deepEqual(await json(await disconnect()), { configured: true, connected: false, allocationMethod: 'manual' });
      assert.deepEqual(await json(await disconnect()), { configured: true, connected: false, allocationMethod: 'manual' });
      assert.equal((await json(await sync(), 409)).code, 'InvoiceConnectionRequired');
      assert.equal((await json(await listRoute.GET(request('/api/v1/invoices')))).counts.total, 14);
      db.run('DELETE FROM expense_invoices WHERE user_id = ?', [owner]);
      const restored = await restoreUserBundle(owner, bundle.buffer);
      assert.equal(restored.perTable.expense_invoices.inserted, 14);
      const restoredVoucher = await json(await detail(voucherId));
      assert.equal(restoredVoucher.matchReason, 'released');
      assert.equal(restoredVoucher.voucherAmount, 30);
      assert.equal(restoredVoucher.items[0].manualAmount, 90);
    } finally {
      globalThis.fetch = originalFetch;
    }
  });
}
