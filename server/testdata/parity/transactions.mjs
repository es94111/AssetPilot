async function photo(field) {
  // A self-contained 1x1 PNG, no files read from the checkout or the host.
  const pixel = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=', 'base64');
  const form = new FormData();
  form.append(field, new Blob([pixel], { type: 'image/png' }), 'receipt.png');
  const upload = new Response(form);
  return { contentType: upload.headers.get('content-type'), data: Buffer.from(await upload.arrayBuffer()).toString('base64') };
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
