import assert from 'node:assert/strict';

const first = '{{invoiceTx}}';
const other = '{{invoiceOther}}';

function linked(id, amount) {
  return {
    '/bindingStatus': 'linked', '/transactionId': id, '/invoiceTotal': 120, '/paidAmount': amount,
    '/allocationStatus': 'ready', '/items/0/netAmount': amount, '/matchReason': null,
  };
}

const released = {
  '/bindingStatus': 'unlinked', '/transactionId': null, '/paidAmount': null, '/matchReason': 'released',
  '/allocationStatus': 'unlinked', '/items/0/netAmount': null,
};

export function withInvoiceBindings(unlink) {
  const { headers, path } = unlink;
  const bind = (name, id, amount) => ({
    ...unlink, name: 'patchV1Invoice/' + name, body: { transactionId: id }, expect: linked(id, amount),
  });
  const detail = (name, expect) => ({
    headers, path, name: 'getV1Invoice/' + name, method: 'GET', expectStatus: 200, expect,
  });
  const update = (type) => ({
    headers, path: '/api/v1/transactions/' + other, name: 'updateV1Transaction/inv02-' + type,
    method: 'PATCH', expectStatus: 200, timestamps: ['/transaction/updatedAt'],
    body: { type, amount: 25, currency: 'TWD', date: '2026-11-05', accountId: '{{personalFrom}}' },
    expect: { '/transaction/id': other, '/transaction/type': type, '/transaction/amount': 25 },
  });
  return [
    { ...unlink, name: 'patchV1Invoice/inv01-pair', body: { transactionId: [first, other] },
      expectStatus: 400, expect: { '/code': 'ValidationError', '/error': '交易編號無效' } },
    detail('inv01-unchanged', linked(first, 100)),
    bind('inv01-replace', other, 20),
    unlink,

    // INV-02: a new payment amount needs confirmation. Becoming income invalidates
    // the binding at commit. Deleting a different linked expense exercises the FK.
    bind('inv02-bind', other, 20),
    update('expense'),
    detail('inv02-pending', { ...linked(other, 25), '/allocationStatus': 'pending', '/items/0/netAmount': null }),
    bind('inv02-confirm', other, 25),
    update('income'),
    detail('inv02-income', released),
    bind('inv02-rebind', first, 100),
    { headers, name: 'deleteV1Transaction/inv02-bound', method: 'DELETE', path: '/api/v1/transactions/' + first,
      expectStatus: 200, expect: { '/ok': true, '/id': first } },
    detail('inv02-deleted', released),
    { headers, name: 'getV1InvoiceCandidates/inv02-none', method: 'GET', path: path + '/candidates',
      expectStatus: 200, expect: { '/candidates': [] } },
  ];
}

export async function verifyInvoiceBindings(db, { invoiceTx, invoiceOther }) {
  const { rows } = await db.query(`
    SELECT invoice_number, invoice_total::text, transaction_id, bound_amount::text, auto_match_blocked
    FROM expense_invoices WHERE user_id = 'owner'`);
  // ON DELETE SET NULL drops the link but retains the last confirmed amount.
  // The API must no longer show that amount as paid or allocated.
  assert.deepEqual(rows, [{
    invoice_number: 'AB00000042', invoice_total: '120', transaction_id: null,
    bound_amount: '100', auto_match_blocked: true,
  }]);
  const remaining = await db.query(`
    SELECT id, type, amount::text FROM transactions WHERE id IN ($1, $2)`, [invoiceTx, invoiceOther]);
  assert.deepEqual(remaining.rows, [{ id: invoiceOther, type: 'income', amount: '25' }]);
}

// The browser links one partial payment. The token API can replace it, never add the two payments.
// The two synchronizations fetch the same synthetic feed through offline.mjs.
export function invoices(group) {
  const read = { status: 200, anonymous: 401 };
  const write = { ...read, viewer: 403 };
  const bad = (body) => ({ body, status: 400 });
  for (const api of [false, true]) {
    const base = api ? '/api/v1/invoices' : '/api/invoices';
    const op = (name) => api ? name.replace('Invoice', 'V1Invoice') : name;
    const settings = base + '/settings';
    const detail = base + '/{{invoice}}';
    group(op('getInvoiceSettings'), 'GET', settings, {
      ...read, invalid: { invalidSession: true, status: 401 }, expect: { '/connected': false, '/configured': true },
    });
    group(op('putInvoiceSettings'), 'PUT', settings, {
      ...write, body: { allocationMethod: 'proportional', token: 'inv_fixture_token' },
      invalid: bad({ allocationMethod: 'invalid' }), expect: { '/connected': true },
    });
    group(op('syncInvoices'), 'POST', base + '/sync', {
      ...write, body: { period: '11512' }, invalid: bad({ period: '11513' }),
      expect: { '/imported': api ? 0 : 1, '/alreadyImported': api ? 1 : 0, '/period': '11512' },
    });
    group(op('getInvoices'), 'GET', base, {
      ...read, invalid: { path: base + '?page=0', status: 400 },
      save: api ? undefined : { invoice: '/invoices/0/id' },
      expect: { '/counts/total': 1, '/counts/linked': api ? 1 : 0, '/invoices/0/invoiceTotal': 120 },
    });
    group(op('getInvoice'), 'GET', detail, {
      ...read, invalid: { path: base + '/missing', status: 404 },
      save: api ? undefined : { invoiceItem: '/items/0/id' },
      expect: { '/id': '{{invoice}}', '/items/0/name': '食材', '/bindingStatus': api ? 'linked' : 'unlinked' },
    });
    group(op('getInvoiceCandidates'), 'GET', detail + '/candidates', {
      ...read, invalid: { path: detail + '/candidates?date=bad', status: 400 },
      expect: { '/candidates/0/amount': 100, '/candidates/0/id': first,
        '/candidates/1/amount': 20, '/candidates/1/id': other },
    });
    group(op('patchInvoice'), 'PATCH', detail, {
      ...write, body: { transactionId: api ? null : first },
      invalid: bad({ transactionId: null, allocationMethod: 'manual' }),
      expect: api ? released : linked(first, 100),
    });
    group(api ? 'deleteV1InvoiceSettings' : 'deleteInvoiceConnection', 'DELETE', settings, {
      ...write, invalid: { invalidSession: true, status: 401 }, expect: { '/connected': false },
    });
  }
}
