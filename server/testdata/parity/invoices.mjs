// The browser links an expense. The token API sees the same invoice, then unlinks it.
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
      expect: { '/candidates/0/amount': 100, '/candidates/0/id': '{{invoiceTx}}' },
    });
    group(op('patchInvoice'), 'PATCH', detail, {
      ...write, body: { transactionId: api ? null : '{{invoiceTx}}' },
      invalid: bad({ transactionId: null, allocationMethod: 'manual' }),
      expect: { '/bindingStatus': api ? 'unlinked' : 'linked', '/transactionId': api ? null : '{{invoiceTx}}' },
    });
    group(api ? 'deleteV1InvoiceSettings' : 'deleteInvoiceConnection', 'DELETE', settings, {
      ...write, invalid: { invalidSession: true, status: 401 }, expect: { '/connected': false },
    });
  }
}
