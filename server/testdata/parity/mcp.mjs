// 用 OAuth 授權的 AI 工具走一遍 Node 與 Go 共有的 17 個工具。接在 createMcp 之後、撤銷授權之前。
// tools/list 中 Go 新增的三個唯讀工具及說明調整由 parity.MCPToolStream 逐字驗證，呼叫見 TestOverviewTools。
//
// 比對的是完整的事件串流，欄位順序、數字寫法與錯誤文字都要相同。更多輸入的組合在
// internal/mcpserver 的 TestSameAsNode，標頭與格式錯誤在 cases/mcp.mjs（API 文件還沒有列出這些狀態碼）。新增的識別碼兩站不同，出現在工具的文字結果裡，要先存成變數。
export function withMCPTools(request) {
  const { Cookie, ...owner } = request.headers;
  const viewer = { ...owner, Authorization: 'Bearer {{viewerAccess}}' };
  const step = (name, body, more = {}) => ({ ...request, name: 'createMcp/mcp01-' + name, headers: owner, body, expect: { '/id': 1 }, ...more });
  const rpc = (method, params) => ({ jsonrpc: '2.0', id: 1, method, ...(params ? { params } : {}) });
  const call = (name, tool, args, more) => step(name, rpc('tools/call', { name: tool, arguments: args }), more);
  const refused = (name, tool, args, message, more) => call(name, tool, args, { ...more, expect: { '/result/isError': true, '/result/content/0/text': message } });
  const allow = (name, permissions, cookie = Cookie) => ({
    name: 'setMcpOAuthConnectionPermissions/mcp01-' + name, method: 'PATCH', path: '/api/user/mcp-oauth-connections/{{client}}',
    headers: { Origin: '{{base}}', Cookie: cookie }, body: permissions, expectStatus: 200,
  });
  const saved = (name, path) => ({ [name]: '/result/content/0/text|' + path });
  const initialize = (version) => step('initialize-' + version, rpc('initialize', { protocolVersion: version, capabilities: {}, clientInfo: { name: 'parity', version: '1' } }));
  const shared = { ledgerId: '{{ledger}}' };
  const entry = { type: 'expense', amount: '123.45', accountId: '{{personalFrom}}', date: '2026-08-15', note: '午餐 <&> "引號"', idempotencyKey: 'parity' };
  const income = { type: 'income', amount: 10, date: '2026-08-16', accountId: '{{bank}}', ...shared };
  const repayment = { fromAccountId: '{{bank}}', totalAmount: 200, date: '2026-08-17', idempotencyKey: 'repay', ...shared };
  const notFound = (tool) => 'MCP error -32602: Tool ' + tool + ' not found';
  const reads = [
    'list_ledgers', 'list_transactions', 'get_transactions_summary', 'list_accounts', 'list_categories', 'list_budgets', 'list_recurring', 'list_stock_holdings',
    'list_stock_transactions', 'list_stock_dividends', 'list_stock_recurring', 'get_stock_realized_pl', 'list_credit_card_repayments',
  ];
  const plain = { expect: undefined };
  return [
    request,
    ...['2025-11-25', '2025-06-18', '2024-11-05', '2024-10-07', '2026-07-28'].map(initialize),
    step('ping', rpc('ping')),
    step('unknown-method', rpc('resources/list')),
    step('list-read-only', rpc('tools/list')),
    step('batch', [rpc('ping'), { ...rpc('tools/list'), id: 'two' }, { ...rpc('tools/call', { name: 'list_accounts' }), id: 3 }], plain),
    step('bad-token', rpc('ping'), { headers: { ...owner, Authorization: 'Bearer ap_mcp_wrong' }, expectStatus: 401, expect: { '/error': 'invalid_token' } }),
    refused('hidden-create', 'create_transaction', entry, notFound('create_transaction')),
    refused('hidden-note', 'update_transaction_note', { transactionId: '{{noteTx}}', note: 'x', ...shared }, notFound('update_transaction_note')),
    ...reads.flatMap((tool) => [call(tool, tool, {}), call(tool + '-shared', tool, { pageSize: 5, ...shared }), refused(tool + '-outsider', tool, { ledgerId: 'personal:owner' }, '找不到帳本或沒有存取權', { headers: viewer })])
      .filter((s) => s.name !== 'createMcp/mcp01-list_ledgers-outsider'),
    call('preview', 'get_credit_card_repayment_preview', { fromAccountId: '{{bank}}', totalAmount: 900, ...shared }),
    refused('page-size', 'list_accounts', { pageSize: 201 }, 'pageSize 不可超過 200'),
    call('bad-arguments', 'list_transactions', { page: 0, type: 'x', dateFrom: 5 }),

    allow('allow-create', { allowCreate: true }),
    step('list-create', rpc('tools/list')),
    call('expense', 'create_transaction', entry, { save: saved('mcpExpense', '/id') }),
    call('expense-replayed', 'create_transaction', { ...entry, amount: -1 }),
    call('income-shared', 'create_transaction', income, { save: saved('mcpIncome', '/id') }),
    call('transfer', 'create_transaction', { type: 'transfer', amount: 50, fromAccountId: '{{personalFrom}}', toAccountId: '{{personalTo}}', date: '2026-08-18' },
      { save: { ...saved('mcpOut', '/transferOut/id'), ...saved('mcpIn', '/transferIn/id') } }),
    refused('no-account', 'create_transaction', { type: 'income', amount: 1 }, '使用者名下有多個帳戶，請指定 accountId'),
    refused('foreign-account', 'create_transaction', { ...entry, accountId: '{{bank}}', idempotencyKey: 'other' }, '帳戶不存在或無權限'),
    refused('bad-date', 'create_transaction', { ...income, date: '2026-02-30' }, '日期格式無效'),
    call('repay', 'create_credit_card_repayment', repayment, { save: saved('mcpRepayment', '/summaryId') }),
    call('repay-replayed', 'create_credit_card_repayment', repayment),
    refused('repay-decimal', 'create_credit_card_repayment', { ...repayment, totalAmount: 1.5, idempotencyKey: 'x' }, '還款總金額須為大於 0 的整數'),
    call('repayments', 'list_credit_card_repayments', shared),
    call('created', 'list_transactions', { dateFrom: '2026-08-15', dateTo: '2026-08-15' }),
    call('created-shared', 'list_transactions', { dateFrom: '2026-08-16', dateTo: '2026-08-16', ...shared }),
    refused('still-hidden-note', 'update_transaction_note', { transactionId: '{{mcpExpense}}', note: 'x' }, notFound('update_transaction_note')),

    allow('allow-note', { allowUpdateNote: true }),
    step('list-all', rpc('tools/list')),
    call('note', 'update_transaction_note', { transactionId: '{{mcpExpense}}', note: '改過的備註' }),
    refused('note-foreign', 'update_transaction_note', { transactionId: '{{noteTx}}', note: 'x' }, '交易不存在或無權限'),
    refused('note-long', 'update_transaction_note', { transactionId: '{{mcpExpense}}', note: '字'.repeat(201) }, '備註長度不可超過 200 字'),

    // 檢視者開了全部權限，仍然不能寫入共用帳本。
    allow('viewer', { allowCreate: true, allowUpdateNote: true }, 'authToken={{viewerToken}}'),
    ...[['create_transaction', income], ['create_credit_card_repayment', repayment], ['update_transaction_note', { transactionId: '{{mcpIncome}}', note: 'x', ...shared }]]
      .map(([tool, args]) => refused('viewer-' + tool, tool, args, '此帳本為唯讀，你的角色為檢視者，無法新增或修改資料', { headers: viewer })),
    call('viewer-read', 'list_transactions', { dateFrom: '2026-08-16', dateTo: '2026-08-16', ...shared }, { headers: viewer }),

    allow('close', { allowCreate: false, allowUpdateNote: false }),
    refused('closed', 'create_transaction', entry, notFound('create_transaction')),
  ];
}
