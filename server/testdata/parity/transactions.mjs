async function photo(field) {
  // A self-contained 1x1 PNG, no files read from the checkout or the host.
  const pixel = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=', 'base64');
  const form = new FormData();
  form.append(field, new Blob([pixel], { type: 'image/png' }), 'receipt.png');
  const upload = new Response(form);
  return { contentType: upload.headers.get('content-type'), data: Buffer.from(await upload.arrayBuffer()).toString('base64') };
}

// TXN-01: the card charges 1.5% on the converted amount before whole-dollar rounding.
// Read both rows after each change so matching bugs in two servers cannot cancel out.
export function withForeignExpense(request) {
  const { headers, path } = request;
  const main = '{{fxMain}}';
  const fee = '{{fxFee}}';
  const newFee = '{{fxNewFee}}';
  const expense = { type: 'expense', categoryId: '', accountId: '{{card}}', date: '2026-11-16', currency: 'USD',
    amount: 12.34, originalAmount: 12.34, fxRate: 32.125, note: 'TXN-01' };
  const edited = { ...expense, date: '2026-11-17', amount: 0.29, originalAmount: 0.29, fxRate: 50, fxFee: 3 };
  const restored = { ...expense, amount: 1.67, originalAmount: 1.67, fxRate: 20 };
  const update = (step, body, fxFee) => ({
    name: 'updateTransaction/txn01-' + step, method: 'PUT', path: path + '/' + main, headers, body,
    expectStatus: 200, expect: { '/ok': true, '/fxFee': fxFee }, timestamps: ['/updatedAt'],
  });
  const get = (step, id) => ({
    name: 'getTransactionsTxid/txn01-' + step, method: 'GET', path: path + '/' + id, headers,
  });
  const readMain = (step, body, twd, linkedId) => ({
    ...get(step, main), expectStatus: 200, timestamps: ['/createdAt', '/updatedAt'],
    expect: { '/id': main, '/type': 'expense', '/accountId': '{{card}}', '/date': body.date,
      '/currency': 'USD', '/originalAmount': body.originalAmount, '/fxRate': String(body.fxRate),
      '/amount': twd, '/twdAmount': twd, '/fxFee': 0, '/isFxFee': false,
      ...(linkedId === undefined ? {} : { '/linkedId': linkedId }) },
  });
  const readFee = (step, id, date, amount) => ({
    ...get(step, id), expectStatus: 200, timestamps: ['/createdAt', '/updatedAt'],
    expect: { '/id': id, '/type': 'expense', '/accountId': '{{card}}', '/date': date, '/linkedId': main,
      '/currency': 'TWD', '/originalAmount': amount, '/fxRate': '1', '/amount': amount,
      '/twdAmount': amount, '/fxFee': 0, '/isFxFee': true },
  });
  const missing = (step, id) => ({ ...get(step, id), expectStatus: 404, expect: { '/error': 'NotFound' } });
  return [
    request,
    { ...request, name: 'createTransaction/txn01-auto', body: expense, save: { fxMain: '/id', fxFee: '/feeId' },
      expect: { '/inserted': true, '/twdAmount': 396, '/fxFee': 6 } },
    readMain('main', expense, 396, fee),
    readFee('fee', fee, expense.date, 6),
    update('manual', edited, 3),
    readMain('edited', edited, 15, fee),
    readFee('changed', fee, edited.date, 3),
    update('clear', { ...expense, fxFee: 0 }, 0),
    readMain('unlinked', expense, 396, ''),
    missing('old-fee', fee),
    // 33.40 × 1.5% rounds to 1. Rounding the principal to 33 first would give 0.
    update('restore', restored, 1),
    { ...readMain('relinked', restored, 33), save: { fxNewFee: '/linkedId' } },
    readFee('replacement', newFee, restored.date, 1),
    { name: 'deleteTransaction/txn01-cascade', method: 'DELETE', path: path + '/' + main, headers,
      expectStatus: 200, expect: { '/ok': true } },
    missing('deleted-main', main),
    missing('deleted-fee', newFee),
  ];
}

// TXN-02: keep the existing successful transfer for later balance checks.
// Only the extra pair is deleted. The two aliases resolve different ledgers.
export function withTransferChecks(operation, request) {
  const { headers, path, body: { fromAccountId: fromId, toAccountId: toId } } = request;
  const shared = operation === 'createTransfer';
  const prefix = shared ? 'shared' : 'personal';
  const out = '{{' + prefix + 'Out}}';
  const incoming = '{{' + prefix + 'In}}';
  const name = (op, step) => op + '/txn02-' + prefix + '-' + step;
  const body = { fromId, toId, amount: 81, date: '2026-11-09', note: 'TXN-02' };
  const pair = { method: 'POST', headers, path, expectStatus: 201,
    body: { ...body, clientRef: (shared ? 'ab' : 'cd').repeat(16) }, timestamps: request.timestamps };
  const get = (step, id) => ({
    name: name('getTransactionsTxid', step), headers, method: 'GET', path: '/api/transactions/' + id,
  });
  const read = (side, id, linkedId, account, other) => ({
    ...get(side, id), expectStatus: 200, timestamps: ['/createdAt', '/updatedAt'],
    expect: { '/type': 'transfer_' + side, '/id': id, '/linkedId': linkedId, '/accountId': account,
      '/toAccountId': other, '/amount': 81, '/twdAmount': 81, '/currency': 'TWD', '/date': body.date },
  });
  const missing = (step, id) => ({ ...get(step, id), expectStatus: 404, expect: { '/error': 'NotFound' } });
  return [
    request,
    { name: name(operation, 'cross'), method: 'POST', headers, path, expectStatus: 422,
      body: { ...body, toId: shared ? '{{ledgerUsd}}' : '{{personalUsd}}' },
      expect: { '/error': 'CrossCurrencyTransfer', '/message': '跨幣別請分開記一筆支出 + 一筆收入' } },
    { ...pair, name: name(operation, 'pair'), expect: { '/ok': true },
      save: { [prefix + 'Out']: '/transferOut/id', [prefix + 'In']: '/transferIn/id' } },
    { ...pair, name: name(operation, 'retry'), expect: { '/ok': true,
      '/transferOut/id': out, '/transferIn/id': incoming, '/transferOut/linkedId': incoming, '/transferIn/linkedId': out } },
    read('out', out, incoming, fromId, toId),
    read('in', incoming, out, toId, fromId),
    { name: name('deleteTransaction', 'delete'), headers, method: 'DELETE', expectStatus: 200,
      path: '/api/transactions/' + (shared ? out : incoming), expect: { '/ok': true } },
    missing('gone-out', out),
    missing('gone-in', incoming),
  ];
}

// TXN-03/04 exercise the existing Node routes, including values a browser form
// would not normally submit. Keep these rows separate from the main transaction.
export function transactionBoundaries({ headers, path }) {
  const post = (name, amount, note) => ({
    name: 'createTransaction/' + name, method: 'POST', headers, path,
    body: { type: 'expense', categoryId: '', accountId: '{{bank}}', date: '2026-11-16', currency: 'TWD', amount, note },
  });
  function lifecycle(prefix, key, amount, note, twd, changes) {
    const id = '{{' + key + '}}';
    const item = path + '/' + id;
    const start = post(prefix + '-create', amount, note);
    const get = (step) => ({
      name: 'getTransactionsTxid/' + prefix + '-' + step, method: 'GET', headers, path: item,
    });
    const check = (step, original, value, text) => ({
      ...get(step), expectStatus: 200, timestamps: ['/createdAt', '/updatedAt'],
      expect: { '/id': id, '/accountId': '{{bank}}', '/currency': 'TWD', '/originalAmount': original,
        '/amount': value, '/twdAmount': value, '/note': text },
    });
    return [
      { ...start, expectStatus: 201, save: { [key]: '/id' }, timestamps: ['/updatedAt'],
        expect: { '/inserted': true, '/twdAmount': twd, '/fxFee': 0 } },
      check('initial', twd, twd, note),
      ...changes.flatMap(({ method, patch, original, value }) => {
        const op = method === 'PUT' ? 'updateTransaction' : 'patchTransactionsTxid';
        const body = { ...start.body, ...patch };
        return [
          { name: op + '/' + prefix + '-edit', path: item, method, headers, body, expectStatus: 200,
            timestamps: ['/updatedAt'], expect: { '/ok': true, '/fxFee': 0 } },
          check('after-' + method.toLowerCase(), original, value, body.note),
        ];
      }),
      { name: 'deleteTransaction/' + prefix + '-delete', method: 'DELETE', headers, path: item,
        expectStatus: 200, expect: { '/ok': true } },
      { ...get('deleted'), expectStatus: 404, expect: { '/error': 'NotFound' } },
    ];
  }
  const limit = 'TXN-04' + '字'.repeat(192) + '🌕';
  return [
    ...[['zero', 0], ['negative', -1], ['text', '文字']].map(([step, amount]) => ({
      ...post('txn03-' + step, amount, 'TXN-03'), expectStatus: 400,
      expect: { '/error': '金額必須大於 0', '/code': 'ValidationError', '/field': 'amount' },
    })),
    // Node converts the string to a Number before rounding the TWD amount.
    ...lifecycle('txn03', 'amountTx', '100', 'TXN-03', 100, [
      { method: 'PUT', patch: { amount: '12.49' + '9'.repeat(60) }, original: 12.5, value: 13 },
    ]),
    ...lifecycle('txn04', 'noteLimitTx', 25, limit, 25, [
      { method: 'PATCH', patch: { note: limit + '字' }, original: 25, value: 25 },
      { method: 'PUT', patch: { note: limit }, original: 25, value: 25 },
    ]),
  ];
}

export async function transactions(group, read, write) {
  const base = '/api/transactions';
  const tx = base + '/{{tx}}';
  const updated = ['/updatedAt'];
  const item = { type: 'expense', date: '2026-11-18', currency: 'TWD', amount: 135, accountId: '{{account}}', note: '午餐' };
  group('createTransaction', 'POST', base, {
    ...write, status: 201, body: item, save: { tx: '/id' }, timestamps: updated,
    invalid: { body: { ...item, categoryId: '{{category}}' }, status: 400 },
    expect: { '/inserted': true, '/twdAmount': 135 },
  });
  group('getTransactionsTxid', 'GET', tx, {
    ...read, timestamps: ['/createdAt', '/updatedAt'], expect: { '/note': '午餐', '/type': 'expense', '/categoryId': null, '/fxRate': '1' },
    invalid: { path: base + '/missing', status: 404 },
  });
  for (const [id, method, amount, bad] of [
    ['updateTransaction', 'PUT', 155, { date: 'invalid' }],
    ['patchTransactionsTxid', 'PATCH', 175, { note: [] }],
  ]) {
    group(id, method, tx, {
      ...write, body: { ...item, amount }, timestamps: updated, expect: { '/ok': true },
      invalid: { body: { ...item, ...bad }, status: 400 },
    });
  }
  const attachments = tx + '/attachments';
  group('createTransactionsTxidAttachments', 'POST', attachments, {
    ...write, status: 201, upload: await photo('photos'), invalid: { upload: await photo('other'), status: 400 },
    save: { attachment: '/attachments/0/id' }, expect: { '/attachments/0/storage': 'local', '/attachments/0/mimeType': 'image/png' },
  });
  group('getTransactionsTxidAttachments', 'GET', attachments, {
    ...read, invalid: { path: base + '/missing/attachments', status: 404 },
    timestamps: ['/attachments/0/createdAt'], expect: { '/attachments/0/filename': 'receipt.png' },
  });
  group('getTransactionsTxidAttachmentsAttachmentidFile', 'GET', attachments + '/{{attachment}}/file', {
    ...read, invalid: { path: attachments + '/missing/file', status: 404 },
  });
  group('deleteTransactionsTxidAttachmentsAttachmentid', 'DELETE', attachments + '/{{attachment}}', {
    ...write, invalid: { path: attachments + '/missing', status: 404 },
  });

  const ids = ['{{tx}}', '{{batchTx}}'];
  group('createTransactionsBatchTags', 'POST', base + '/batch-tags', {
    ...write, body: { ids, action: 'add', tagIds: ['{{tag}}'] }, expect: { '/changed': 2 },
    invalid: { body: { ids, action: 'bad' }, status: 400 },
  });
  group('batchUpdateTransactions', 'POST', base + '/batch-update', {
    ...write, body: { ids, patch: { date: '2026-11-20' } }, timestamps: updated, expect: { '/updated': 2 },
    invalid: { body: { ids, patch: { date: 'bad' } }, status: 400 },
  });
  const note = base + '/{{noteTx}}/restore-ai-note';
  group('previewAiNoteRestore', 'GET', note, {
    ...read, invalid: { path: base + '/missing/restore-ai-note', status: 404 },
    expect: { '/restorable': true, '/preAiNote': '原備註' },
  });
  group('restoreAiNote', 'POST', note, {
    ...write, body: { expectedUpdatedAt: 1795000000000 }, timestamps: updated, expect: { '/note': '原備註' },
    invalid: { body: { expectedUpdatedAt: 1795000000001 }, status: 409 },
  });
  group('restoreAiCreatedTransaction', 'POST', base + '/{{aiTx}}/restore-ai-created', {
    ...write, invalid: { path: tx + '/restore-ai-created', status: 409 }, expect: { '/ok': true },
  });
  group('batchDeleteTransactions', 'POST', base + '/batch-delete', {
    ...write, body: { ids: ['{{batchTx}}', '{{noteTx}}'] }, invalid: { body: { ids: [] }, status: 400 },
    expect: { '/deleted': 2 },
  });
  group('deleteTransaction', 'DELETE', tx, {
    ...write, invalid: { path: base + '/missing', status: 404 }, expect: { '/ok': true },
  });

  for (const [op, path, from, to, shared] of [
    ['createTransfer', base + '/transfer', '{{bank}}', '{{card}}', true],
    // The older /transfers alias resolves personal accounts even with a ledger header.
    ['createTransfers', '/api/transfers', '{{personalFrom}}', '{{personalTo}}', false],
  ]) {
    const body = { fromAccountId: from, toAccountId: to, amount: 80, date: '2026-11-19' };
    group(op, 'POST', path, {
      ...write, shared, viewer: shared ? 403 : 404, status: 201, body,
      invalid: { body: { ...body, toAccountId: from }, status: 400 },
      save: { [op + 'Out']: '/transferOut/id', [op + 'In']: '/transferIn/id' },
      timestamps: ['/transferOut/updatedAt', '/transferIn/updatedAt'], expect: { '/ok': true },
    });
  }
  group('creditCardRepayment', 'POST', '/api/accounts/credit-card-repayment', {
    ...write, body: { fromAccountId: '{{bank}}', totalAmount: 120, date: '2026-11-20' },
    invalid: { body: { fromAccountId: '{{card}}', totalAmount: 120 }, status: 400 },
    save: { summary: '/summaryId' }, expect: { '/totalAmount': 120 },
  });
  group('getCreditCardRepaymentSummary', 'GET', '/api/credit-card-repayment-summaries/{{summary}}', {
    ...read, invalid: { path: '/api/credit-card-repayment-summaries/missing', status: 404 },
    timestamps: ['/createdAt'], expect: { '/totalAmount': 120, '/stale': false },
  });

  for (const [op, resource, rows] of [
    ['createAccountsImport', 'accounts', [{ name: '小額現金', category: 'cash', currency: 'TWD', initialBalance: '300' }]],
    ['createCategoriesImport', 'categories', [
      { name: '雜支', type: 'expense' }, { name: '文具', type: 'expense', parent: '雜支' },
    ]],
    ['importTransactions', 'transactions', [
      { type: '支出', date: '2026-11-20', amount: 30, account: '小額現金', category: '雜支 > 文具', note: '鉛筆' },
    ]],
  ]) {
    group(op, 'POST', '/api/' + resource + '/import', {
      ...write, body: { rows }, invalid: { body: { rows: [] }, status: 400 },
      expect: { '/imported': rows.length, '/skipped': 0 },
    });
  }
}
