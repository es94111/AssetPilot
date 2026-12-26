// Run after creating the shared cash account and expense category.
export function finance(group, read, write) {
  const dates = ['/createdAt', '/updatedAt'];
  // Ledger selectors disagree on invalid requests unless a route has a stricter input check.
  for (const [op, path, invalid] of [
    ['getBudgets', 'budgets?yearMonth=2026-11'],
    ['getSavingsGoals', 'goals'],
    ['getRepaymentPlans', 'repayment-plans'],
    ['getRecurring', 'recurring'],
    ['getRecurringSuggestions', 'recurring/suggestions'],
    ['getCalendar', 'calendar?view=month&date=2026-11-01', 'calendar?view=unknown'],
    ['getDashboard', 'dashboard?yearMonth=2026-11'],
    ['getReports', 'reports?type=expense&from=2026-11-01&to=2026-11-30', 'reports?baseCurrency=not-a-currency'],
    ['getTransactions', 'transactions?page=1&pageSize=15'],
    ['getTransactionCategorySuggestions', 'transactions/suggestions?type=expense&note=bus'],

    ['getImportsProgress', 'imports/progress'],
    ['getReconciliationProfiles', 'reconciliation/profiles'],
    ['getReconciliationSessions', 'reconciliation/sessions?limit=5'],
    ['getStocks', 'stocks'],
    ['getStockSettings', 'stock-settings'],
    ['getStockRealized', 'stock-realized'],
    ['getStockRealizedPl', 'stock-realized-pl'],
    ['getStockTransactions', 'stock-transactions?page=1&pageSize=10'],
    ['getStockDividends', 'stock-dividends?page=1&pageSize=10'],
    ['getStockRecurring', 'stock-recurring'],
  ]) {
    const bad = invalid ?? path + (path.includes('?') ? '&' : '?') + 'ledgerId=other';
    group(op, 'GET', '/api/' + path, { ...read, invalid: { path: '/api/' + bad, status: 400 },
      timestamps: op === 'getDashboard' ? ['/dataStatus/generatedAt'] : undefined });
  }

  group('getTransactionsAttachmentsStorage', 'GET', '/api/transactions/attachments/storage', {
    // Go 只給管理員看伺服器的路徑，所以用管理員的個人帳本比對。
    ...read, shared: false, role: 'admin', expect: { '/local/directory': '{{photoRoot}}' }, save: { checkedRoot: '/local/directory' },
    invalid: { path: '/api/transactions/attachments/storage?ledgerId=other', status: 404 },
  });

  for (const entry of [
    {
      path: 'budgets', id: 'budget', operations: ['createBudget', 'getBudgetsId', 'updateBudgetsId', 'deleteBudget'],
      create: { categoryId: '{{category}}', amount: 1500, yearMonth: '2026-11' },
      change: { amount: 2100 }, badCreate: { yearMonth: '2026-13' }, badChange: { amount: 0 },
      status: 200, createDates: undefined, updateDates: ['/updatedAt'],
    },
    {
      path: 'goals', id: 'goal', operations: ['createSavingsGoal', 'getSavingsGoal', 'updateSavingsGoal', 'deleteSavingsGoal'],
      create: { name: '旅行', accountId: '{{account}}', targetAmount: 50000, targetDate: '2030-01-01' },
      change: { targetAmount: 66000 }, badCreate: { targetAmount: -1 }, badChange: { categoryId: '{{category}}' },
      status: 201, createDates: dates, updateDates: dates,
    },
    {
      path: 'repayment-plans', id: 'plan',
      operations: ['createRepaymentPlan', 'getRepaymentPlan', 'updateRepaymentPlan', 'deleteRepaymentPlan'],
      create: { name: '分期', principal: 36000, annualRatePercent: 2.35, periods: 12,
        startDate: '2027-01-31', accountId: '{{account}}' },
      change: { periods: 18 }, badCreate: { annualRatePercent: 101 }, badChange: { periods: 0 },
      status: 201, createDates: ['/createdAt'], updateDates: dates,
    },
  ]) {
    const [create, get, update, remove] = entry.operations;
    const base = '/api/' + entry.path;
    const detail = base + '/{{' + entry.id + '}}';
    // 還款計畫的說法改成「貸款」，見 PARITY.md。
    const missing = { path: base + '/missing', status: 404, ...(entry.id === 'plan' && { messages: ['/error'] }) };
    group(create, 'POST', base, {
      ...write, status: entry.status, save: { [entry.id]: '/id' }, timestamps: entry.createDates,
      body: entry.create, invalid: { body: { ...entry.create, ...entry.badCreate }, status: 400 },
    });
    group(get, 'GET', detail, { ...read, timestamps: dates, invalid: missing });
    group(update, 'PUT', detail, {
      ...write, body: { ...entry.create, ...entry.change }, timestamps: entry.updateDates,
      invalid: { body: { ...entry.create, ...entry.badChange }, status: 400 },
    });
    group(remove, 'DELETE', detail, { ...write, invalid: missing });
  }

  const rule = { type: 'expense', accountId: '{{account}}', categoryId: '{{category}}', amount: 280,
    frequency: 'monthly', startDate: '2030-01-31', currency: 'TWD', note: '公車月票' };
  group('createRecurring', 'POST', '/api/recurring', {
    ...write, body: rule, save: { recurring: '/id' }, invalid: { body: { ...rule, frequency: 'never' }, status: 400 },
  });
  group('updateRecurring', 'PUT', '/api/recurring/{{recurring}}', {
    ...write, body: { ...rule, amount: 310 }, invalid: { body: { ...rule, amount: 0 }, status: 400 },
  });
  group('toggleRecurring', 'PATCH', '/api/recurring/{{recurring}}/toggle', {
    ...write, invalid: { path: '/api/recurring/missing/toggle', status: 404 },
  });
  group('toggleRecurringFromApp', 'POST', '/api/recurring/{{recurring}}/toggle', {
    ...write, invalid: { path: '/api/recurring/missing/toggle', status: 404 },
  });
  group('processRecurring', 'POST', '/api/recurring/process', {
    ...write, invalid: { path: '/api/recurring/process?ledgerId=other', status: 400 },
  });
  group('dismissRecurringSuggestion', 'POST', '/api/recurring/suggestions/dismiss', {
    ...write, body: { signature: 'expense|{{category}}|{{account}}|310' },
    invalid: { body: { signature: '' }, status: 400 },
  });
  group('deleteRecurring', 'DELETE', '/api/recurring/{{recurring}}', {
    // The current DELETE is idempotent, even a missing ID returns { ok: true }.
    ...write, invalid: { path: '/api/recurring/missing', status: 200 },
  });
}
