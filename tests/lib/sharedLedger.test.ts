import assert from 'node:assert/strict';
import test from 'node:test';
import net from 'node:net';

const hasDatabase = !!(process.env.DATABASE_URL);

test('shared ledgers: real authenticated routes, invitations and ownership boundaries', { skip: !hasDatabase }, async (t) => {
  // Capture invitation emails locally; never contact a real mail provider.
  const messages: string[] = [];
  const sockets = new Set<net.Socket>();
  const smtp = net.createServer((socket) => {
    sockets.add(socket);
    socket.on('close', () => sockets.delete(socket));
    socket.write('220 localhost SMTP\r\n');
    let buffer = '';
    let content = '';
    let inData = false;
    socket.on('data', (chunk) => {
      buffer += chunk.toString();
      let index: number;
      while ((index = buffer.indexOf('\r\n')) >= 0) {
        const line = buffer.slice(0, index);
        buffer = buffer.slice(index + 2);
        if (inData) {
          if (line === '.') {
            messages.push(content);
            inData = false;
            content = '';
            socket.write('250 Message received\r\n');
          } else content += `${line}\n`;
        } else if (line.startsWith('EHLO') || line.startsWith('HELO')) {
          socket.write('250 localhost\r\n');
        } else if (line === 'DATA') {
          inData = true;
          socket.write('354 End with dot\r\n');
        } else if (line === 'QUIT') socket.end('221 Bye\r\n');
        else socket.write('250 OK\r\n');
      }
    });
  });
  await new Promise<void>((resolve) => smtp.listen(0, '127.0.0.1', resolve));
  t.after(() => {
    for (const socket of sockets) socket.destroy();
    smtp.close();
  });
  const port = (smtp.address() as net.AddressInfo).port;
  const envKeys = ['EMAIL_PROVIDER_PRIMARY', 'EMAIL_PROVIDER_FALLBACK', 'SMTP_HOST', 'SMTP_PORT', 'SMTP_SECURE', 'SMTP_USER', 'SMTP_FROM', 'APP_URL'];
  const originalEnv = envKeys.map((key) => [key, process.env[key]] as const);
  Object.assign(process.env, {
    EMAIL_PROVIDER_PRIMARY: 'smtp', EMAIL_PROVIDER_FALLBACK: '', SMTP_HOST: '127.0.0.1', SMTP_PORT: String(port),
    SMTP_SECURE: 'false', SMTP_USER: '', SMTP_FROM: 'test@example.com', APP_URL: 'http://localhost',
  });

  const { initDB, getDB, queryAll, queryOne } = await import('../../lib/db.ts');
  const { uid } = await import('../../lib/userDefaults.ts');
  const { createLoginSession } = await import('../../lib/sessionHelpers.ts');
  const { requireAuth } = await import('../../lib/apiHelpers.ts');
  const { todayInUserTz } = await import('../../lib/userTime.ts');
  const { processStockRecurringForLedger } = await import('../../lib/ledgerContext.ts');
  const { NextRequest } = await import('next/server');
  const ledgers = await import('../../app/api/ledgers/route.ts');
  const members = await import('../../app/api/ledgers/[ledgerId]/members/route.ts');
  const invitations = await import('../../app/api/ledgers/[ledgerId]/invitations/route.ts');
  const accept = await import('../../app/api/ledgers/invitations/accept/route.ts');
  const transfer = await import('../../app/api/ledgers/[ledgerId]/transfer/route.ts');
  const leave = await import('../../app/api/ledgers/[ledgerId]/leave/route.ts');
  const audit = await import('../../app/api/ledgers/[ledgerId]/audit/route.ts');
  const tx = await import('../../app/api/transactions/route.ts');
  const txItem = await import('../../app/api/transactions/[txId]/route.ts');
  const accounts = await import('../../app/api/accounts/route.ts');
  const categories = await import('../../app/api/categories/route.ts');
  const budgets = await import('../../app/api/budgets/route.ts');
  const recurring = await import('../../app/api/recurring/route.ts');
  const exports = await import('../../app/api/transactions/export/route.ts');
  const reports = await import('../../app/api/reports/route.ts');
  const calendar = await import('../../app/api/calendar/route.ts');
  const stocks = await import('../../app/api/stocks/route.ts');
  const stockItem = await import('../../app/api/stocks/[id]/route.ts');
  const stockTransactions = await import('../../app/api/stock-transactions/route.ts');
  const stockTransactionItem = await import('../../app/api/stock-transactions/[id]/route.ts');
  const stockDividends = await import('../../app/api/stock-dividends/route.ts');
  const stockDividendItem = await import('../../app/api/stock-dividends/[id]/route.ts');
  const stockRecurring = await import('../../app/api/stock-recurring/route.ts');
  const stockRecurringItem = await import('../../app/api/stock-recurring/[id]/toggle/route.ts');
  const stockRecurringProcess = await import('../../app/api/stock-recurring/process/route.ts');
  const stockSettings = await import('../../app/api/stock-settings/route.ts');
  const stockRealized = await import('../../app/api/stock-realized/route.ts');
  const stockRealizedPl = await import('../../app/api/stock-realized-pl/route.ts');
  const exchangeRates = await import('../../app/api/exchange-rates/route.ts');
  const exchangeRate = await import('../../app/api/exchange-rates/[currency]/route.ts');
  const exchangeRateSettings = await import('../../app/api/exchange-rates/settings/route.ts');
  const dashboard = await import('../../app/api/dashboard/route.ts');
  const dashboardSettings = await import('../../app/api/user/settings/dashboard/route.ts');
  const { deleteUserCompletely, LedgerOwnershipTransferRequiredError } = await import('../../lib/userDeletion.ts');
  await initDB();
  const db = getDB();
  const stockSetting = Number(queryOne("SELECT stock_auto_update_enabled FROM system_settings WHERE id = 1")?.stock_auto_update_enabled);
  db.run("UPDATE system_settings SET stock_auto_update_enabled = 0 WHERE id = 1");
  const owner = uid(), editor = uid(), viewer = uid(), outsider = uid();
  const people = [owner, editor, viewer, outsider];
  const tokens = new Map<string, string>();
  let ledgerId = '', dataOwner = '', transactionId = '', sharedAccountId = '';
  let secondaryLedgerId = '', secondaryDataOwner = '';
  const privateTx = uid();
  const privateStockId = uid();
  const privateStockTxId = uid();
  const ctx = () => ({ params: Promise.resolve({ ledgerId }) });
  const request = (userId: string, path: string, method = 'GET', body?: unknown, ledger = ledgerId) => new NextRequest(`http://localhost${path}`, {
    method,
    headers: { Cookie: `authToken=${tokens.get(userId)}`, Origin: 'http://localhost', 'Content-Type': 'application/json', ...(ledger ? { 'x-ledger-id': ledger } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const invite = async (person: string, role: 'editor' | 'viewer') => {
    const res = await members.POST(request(owner, `/api/ledgers/${ledgerId}/members`, 'POST', { email: `${person}@example.com`, role }), ctx());
    assert.equal(res.status, 201, await res.text());
    const token = messages.at(-1)?.replace(/=\n/g, '').replace(/=3D/gi, '=').match(/invite=([a-f0-9]{64})/)?.[1];
    assert.ok(token, 'SMTP email must contain an invitation link');
    return token;
  };

  try {
    for (const person of people) {
      db.run('INSERT INTO users (id,email,password_hash,display_name,created_at) VALUES (?,?,?,?,?)', [person, `${person}@example.com`, 'disabled', person, new Date().toISOString()]);
      tokens.set(person, createLoginSession(person, 0, {}).token);
    }
    db.run('INSERT INTO transactions (id,user_id,type,amount,date,note) VALUES (?,?,?,?,?,?)', [privateTx, owner, 'expense', 77, '2026-10-01', 'private']);
    db.run('INSERT INTO stocks (id,user_id,symbol,market,name,current_price,stock_type,currency,updated_at) VALUES (?,?,?,?,?,?,?,?,?)',
      [privateStockId, owner, 'PRIVATE', 'US', 'Private holding', 110, 'stock', 'USD', Date.now()]);
    db.run('INSERT INTO stock_transactions (id,user_id,stock_id,type,shares,price,fee,tax,date,note,created_at) VALUES (?,?,?,?,?,?,?,?,?,?,?)',
      [privateStockTxId, owner, privateStockId, 'buy', 5, 100, 0, 0, '2026-10-01', '', Date.now()]);

    await t.test('new shared ledger starts empty and existing personal data remains private', async () => {
      const personal = await ledgers.GET(request(owner, '/api/ledgers', 'GET', undefined, ''));
      assert.equal((await personal.json()).length, 1);
      const created = await ledgers.POST(request(owner, '/api/ledgers', 'POST', { name: 'Family ledger' }, ''));
      assert.equal(created.status, 201);
      ledgerId = (await created.json()).id;
      dataOwner = String(queryOne('SELECT data_owner_id FROM financial_ledgers WHERE id = ?', [ledgerId])?.data_owner_id);
      assert.notEqual(dataOwner, owner);
      const shared = await tx.GET(request(owner, '/api/transactions'));
      assert.equal((await shared.json()).total, 0);
      const sharedStocks = await stocks.GET(request(owner, '/api/stocks'));
      assert.deepEqual((await sharedStocks.json()).stocks, []);
      const personalRes = await tx.GET(request(owner, '/api/transactions', 'GET', undefined, ''));
      assert.equal((await personalRes.json()).total, 1);
      const personalStocks = await stocks.GET(request(owner, '/api/stocks', 'GET', undefined, ''));
      assert.equal((await personalStocks.json()).stocks[0].id, privateStockId);
      const forged = await tx.GET(request(outsider, '/api/transactions'));
      assert.equal(forged.status, 404);
    });

    await t.test('dashboard preferences follow the signed-in account in a shared ledger', async () => {
      const actorLayout = JSON.stringify({
        moduleOrder: ['assets', 'incomeRecent', 'spending'],
        hiddenModules: ['incomeRecent'],
      });
      const dataOwnerLayout = JSON.stringify({ moduleOrder: ['recent', 'summary'], hiddenModules: ['heatmap'] });
      db.run(
        'INSERT INTO user_settings (user_id, dashboard_layout, dashboard_layout_updated_at, updated_at) VALUES (?,?,?,?) ON CONFLICT (user_id) DO UPDATE SET dashboard_layout = EXCLUDED.dashboard_layout, dashboard_layout_updated_at = EXCLUDED.dashboard_layout_updated_at, updated_at = EXCLUDED.updated_at',
        [owner, actorLayout, 101, Date.now()],
      );
      db.run(
        'INSERT INTO user_settings (user_id, dashboard_layout, dashboard_layout_updated_at, updated_at) VALUES (?,?,?,?) ON CONFLICT (user_id) DO UPDATE SET dashboard_layout = EXCLUDED.dashboard_layout, dashboard_layout_updated_at = EXCLUDED.dashboard_layout_updated_at, updated_at = EXCLUDED.updated_at',
        [dataOwner, dataOwnerLayout, 202, Date.now()],
      );

      const settings = await dashboardSettings.GET(request(owner, '/api/user/settings/dashboard'));
      const dashboardResponse = await dashboard.GET(request(owner, '/api/dashboard?yearMonth=2026-11'));
      assert.equal(settings.status, 200);
      assert.equal(dashboardResponse.status, 200);
      const settingsBody = await settings.json();
      const dashboardBody = await dashboardResponse.json();
      assert.deepEqual(settingsBody.layout.moduleOrder.slice(0, 4), [
        'summary', 'assets', 'incomeRecent', 'recent',
      ]);
      assert.equal(settingsBody.layout.hiddenModules.includes('recent'), true);
      assert.deepEqual(dashboardBody.preferences.layout, settingsBody.layout);
    });

    await t.test('email invitations are hashed, bound to recipient, one-time, and revocable', async () => {
      const token = await invite(editor, 'editor');
      assert.notEqual(queryOne('SELECT token_hash FROM ledger_invitations WHERE ledger_id = ?', [ledgerId])?.token_hash, token);
      assert.equal((await accept.POST(request(outsider, '/api/ledgers/invitations/accept', 'POST', { token }))).status, 403);
      assert.equal((await accept.POST(request(editor, '/api/ledgers/invitations/accept', 'POST', { token }))).status, 200);
      assert.equal((await accept.POST(request(editor, '/api/ledgers/invitations/accept', 'POST', { token }))).status, 404);
      const revoked = await invite(viewer, 'viewer');
      const pending = await invitations.GET(request(owner, `/api/ledgers/${ledgerId}/invitations`), ctx());
      const [{ id }] = await pending.json();
      assert.equal((await invitations.DELETE(request(owner, `/api/ledgers/${ledgerId}/invitations`, 'DELETE', { invitationId: id }), ctx())).status, 200);
      assert.equal((await accept.POST(request(viewer, '/api/ledgers/invitations/accept', 'POST', { token: revoked }))).status, 404);
      const expired = await invite(viewer, 'viewer');
      db.run('UPDATE ledger_invitations SET expires_at = 1 WHERE ledger_id = ? AND accepted_at = 0 AND revoked_at = 0', [ledgerId]);
      assert.equal((await accept.POST(request(viewer, '/api/ledgers/invitations/accept', 'POST', { token: expired }))).status, 404);
      const viewerToken = await invite(viewer, 'viewer');
      assert.equal((await accept.POST(request(viewer, '/api/ledgers/invitations/accept', 'POST', { token: viewerToken }))).status, 200);
      process.env.APP_URL = 'file:///untrusted';
      try {
        const failed = await members.POST(request(owner, `/api/ledgers/${ledgerId}/members`, 'POST', { email: `${outsider}@example.com`, role: 'viewer' }), ctx());
        assert.equal(failed.status, 503);
        assert.ok(Number(queryOne('SELECT revoked_at FROM ledger_invitations WHERE ledger_id = ? AND email = ?', [ledgerId, `${outsider}@example.com`])?.revoked_at) > 0);
      } finally {
        process.env.APP_URL = 'http://localhost';
      }
    });

    await t.test('editor creates shared records; cross-ledger references and resource IDs fail closed', async () => {
      const categoryRes = await categories.POST(request(editor, '/api/categories', 'POST', { name: 'Food', type: 'expense', color: '#ff0000' }));
      assert.equal(categoryRes.status, 200);
      const parentId = (await categoryRes.json()).id;
      const childRes = await categories.POST(request(editor, '/api/categories', 'POST', { name: 'Lunch', type: 'expense', color: '#ff0000', parentId }));
      assert.equal(childRes.status, 200);
      const categoryId = (await childRes.json()).id;
      const accountRes = await accounts.POST(request(editor, '/api/accounts', 'POST', { name: 'Shared cash', category: 'cash', currency: 'TWD', initialBalance: 0 }));
      assert.equal(accountRes.status, 201);
      const accountId = (await accountRes.json()).id;
      sharedAccountId = accountId;
      const createPayload = { type: 'expense', amount: 125, date: '2026-10-01', categoryId, accountId, note: 'Shared expense', clientRef: 'c'.repeat(32) };
      const created = await tx.POST(request(editor, '/api/transactions', 'POST', createPayload));
      assert.equal(created.status, 201, await created.clone().text());
      transactionId = (await created.json()).id;
      const retried = await tx.POST(request(editor, '/api/transactions', 'POST', createPayload));
      assert.equal(retried.status, 201, await retried.clone().text());
      assert.equal((await retried.json()).id, transactionId);
      assert.equal(Number(queryOne('SELECT COUNT(*) AS count FROM transactions WHERE user_id = ? AND client_ref = ?', [dataOwner, createPayload.clientRef])?.count), 1);
      assert.equal(queryOne('SELECT user_id FROM transactions WHERE id = ?', [transactionId])?.user_id, dataOwner);
      const privateRead = await txItem.GET(request(editor, `/api/transactions/${privateTx}`), { params: Promise.resolve({ txId: privateTx }) });
      assert.equal(privateRead.status, 404);
      const personalCategory = uid();
      db.run('INSERT INTO categories (id,user_id,name,type) VALUES (?,?,?,?)', [personalCategory, owner, 'Private', 'expense']);
      assert.equal((await tx.POST(request(editor, '/api/transactions', 'POST', { type: 'expense', amount: 5, date: '2026-10-01', categoryId: personalCategory }))).status, 400);
      const log = queryOne("SELECT actor_user_id, actor_email, result FROM ledger_audit_log WHERE ledger_id = ? AND action = 'POST /api/transactions' AND result = 'success'", [ledgerId]);
      assert.equal(log?.actor_user_id, editor);
      assert.equal(log?.actor_email, `${editor}@example.com`);
    });

    await t.test('investment holdings, FX, and linked accounts stay within the selected ledger', async () => {
      const personalAccountRes = await accounts.POST(request(owner, '/api/accounts', 'POST', {
        name: 'Private cash', category: 'cash', currency: 'TWD', initialBalance: 0,
      }, ''));
      assert.equal(personalAccountRes.status, 201);
      const privateAccountId = String((await personalAccountRes.json()).id);
      db.run('INSERT INTO exchange_rates (user_id,currency,rate_to_twd,updated_at,is_manual) VALUES (?,?,?,?,1)',
        [owner, 'USD', '999', Date.now()]);
      db.run('INSERT INTO exchange_rate_settings (user_id,auto_update,last_synced_at,updated_at) VALUES (?,1,123,?)',
        [owner, Date.now()]);

      const stockRes = await stocks.POST(request(editor, '/api/stocks', 'POST', {
        market: 'US', symbol: 'AAPL', name: 'Apple',
      }));
      assert.equal(stockRes.status, 201, await stockRes.clone().text());
      const stockId = String((await stockRes.json()).id);
      assert.equal(queryOne('SELECT user_id FROM stocks WHERE id = ?', [stockId])?.user_id, dataOwner);

      const crossLedgerStock = await stockTransactions.POST(request(editor, '/api/stock-transactions', 'POST', {
        stockId: privateStockId, type: 'buy', shares: 1, price: 10, accountId: sharedAccountId, date: '2026-10-01',
      }));
      assert.equal(crossLedgerStock.status, 400);
      const crossLedgerAccount = await stockTransactions.POST(request(editor, '/api/stock-transactions', 'POST', {
        stockId, type: 'buy', shares: 1, price: 10, accountId: privateAccountId, date: '2026-10-01',
      }));
      assert.equal(crossLedgerAccount.status, 400);

      const tradeRes = await stockTransactions.POST(request(editor, '/api/stock-transactions', 'POST', {
        stockId, type: 'buy', shares: 2, price: 10, accountId: sharedAccountId, date: '2026-10-01', note: 'Shared purchase',
      }));
      assert.equal(tradeRes.status, 201, await tradeRes.clone().text());
      const tradeId = String((await tradeRes.json()).id);
      assert.equal(queryOne('SELECT user_id FROM stock_transactions WHERE id = ?', [tradeId])?.user_id, dataOwner);

      const priced = await stockItem.PUT(request(editor, `/api/stocks/${stockId}`, 'PUT', { currentPrice: 12 }), {
        params: Promise.resolve({ id: stockId }),
      });
      assert.equal(priced.status, 200);

      const crossLedgerDividend = await stockDividends.POST(request(editor, '/api/stock-dividends', 'POST', {
        stockId, date: '2026-10-02', cashDividend: 3, accountId: privateAccountId,
      }));
      assert.equal(crossLedgerDividend.status, 400);
      const dividendRes = await stockDividends.POST(request(editor, '/api/stock-dividends', 'POST', {
        stockId, date: '2026-10-02', cashDividend: 3, accountId: sharedAccountId,
      }));
      assert.equal(dividendRes.status, 201, await dividendRes.clone().text());
      const dividendId = String((await dividendRes.json()).id);
      assert.equal(queryOne('SELECT user_id FROM stock_dividends WHERE id = ?', [dividendId])?.user_id, dataOwner);

      const crossLedgerPlan = await stockRecurring.POST(request(editor, '/api/stock-recurring', 'POST', {
        stockId, amount: 50, frequency: 'monthly', startDate: '2099-01-01', accountId: privateAccountId,
      }));
      assert.equal(crossLedgerPlan.status, 400);
      const planRes = await stockRecurring.POST(request(editor, '/api/stock-recurring', 'POST', {
        stockId, amount: 50, frequency: 'monthly', startDate: '2099-01-01', accountId: sharedAccountId,
      }));
      assert.equal(planRes.status, 200, await planRes.clone().text());
      const planId = String((await planRes.json()).id);
      assert.equal(queryOne('SELECT user_id FROM stock_recurring WHERE id = ?', [planId])?.user_id, dataOwner);

      assert.equal(queryOne('SELECT rate_to_twd FROM exchange_rates WHERE user_id = ? AND currency = ?', [owner, 'USD'])?.rate_to_twd, '999');
      const sharedFx = await exchangeRates.GET(request(editor, '/api/exchange-rates'));
      const sharedFxData = await sharedFx.json();
      assert.equal(sharedFxData.settings.autoUpdate, false);
      assert.equal(sharedFxData.settings.sharedLedger, true);
      assert.notEqual(sharedFxData.rates.find((rate: any) => rate.currency === 'USD')?.rateToTwd, 999);
      assert.equal((await exchangeRateSettings.PUT(request(editor, '/api/exchange-rates/settings', 'PUT', { autoUpdate: true }))).status, 403);
      const sharedRate = await exchangeRate.PUT(request(editor, '/api/exchange-rates/USD', 'PUT', { rateToTwd: 30 }), {
        params: Promise.resolve({ currency: 'USD' }),
      });
      assert.equal(sharedRate.status, 200);
      assert.equal(queryOne('SELECT user_id FROM exchange_rates WHERE user_id = ? AND currency = ?', [dataOwner, 'USD'])?.user_id, dataOwner);

      const portfolio = await stocks.GET(request(editor, '/api/stocks'));
      const portfolioData = await portfolio.json();
      assert.equal(portfolioData.stocks[0].id, stockId);
      assert.equal(portfolioData.portfolioSummary.totalMarketValue, 720);
      assert.equal((await stockRealized.GET(request(editor, '/api/stock-realized'))).status, 200);
      assert.equal((await stockRealizedPl.GET(request(editor, '/api/stock-realized-pl'))).status, 200);
      const stillPrivate = await stocks.GET(request(owner, '/api/stocks', 'GET', undefined, ''));
      assert.equal((await stillPrivate.json()).stocks[0].id, privateStockId);

      for (const action of ['POST /api/stock-transactions', 'POST /api/stock-dividends', 'POST /api/stock-recurring']) {
        const log = queryOne('SELECT actor_user_id, result FROM ledger_audit_log WHERE ledger_id = ? AND action = ? AND result = \'success\' ORDER BY created_at DESC LIMIT 1', [ledgerId, action]);
        assert.equal(log?.actor_user_id, editor, action);
        assert.equal(log?.result, 'success', action);
      }
      const failedTradeLog = queryOne('SELECT actor_user_id, result FROM ledger_audit_log WHERE ledger_id = ? AND action = ? AND result = \'failed\' ORDER BY created_at DESC LIMIT 1', [ledgerId, 'POST /api/stock-transactions']);
      assert.equal(failedTradeLog?.actor_user_id, editor);
      assert.equal(failedTradeLog?.result, 'failed');
    });

    await t.test('owner and editor reads process stock recurring per ledger using ledger timezone and audit the actor', async () => {
      const timezoneCandidates = [
        ['Pacific/Kiritimati', 'Pacific/Honolulu'],
        ['UTC', 'Pacific/Honolulu'],
        ['Europe/London', 'America/Los_Angeles'],
      ] as const;
      const timezonePair = timezoneCandidates.find(([ledgerTimezone, memberTimezone]) => {
        const ledgerDate = todayInUserTz(ledgerTimezone);
        const memberDate = todayInUserTz(memberTimezone);
        const weekday = new Date(`${ledgerDate}T00:00:00Z`).getUTCDay();
        return ledgerDate > memberDate && weekday > 0 && weekday < 6;
      });
      const ledgerTimezone = timezonePair?.[0] || 'Pacific/Kiritimati';
      const memberTimezone = timezonePair?.[1] || 'Pacific/Honolulu';
      const ledgerToday = todayInUserTz(ledgerTimezone);
      const latestTradingDate = (date: string) => {
        const candidate = new Date(`${date}T00:00:00Z`);
        while (candidate.getUTCDay() === 0 || candidate.getUTCDay() === 6) {
          candidate.setUTCDate(candidate.getUTCDate() - 1);
        }
        return candidate.toISOString().slice(0, 10);
      };
      const scheduledDate = timezonePair ? ledgerToday : latestTradingDate(ledgerToday);
      const originalLedgerTimezone = queryOne('SELECT timezone FROM financial_ledgers WHERE id = ?', [ledgerId])?.timezone;
      const originalMemberTimezone = queryOne('SELECT timezone FROM users WHERE id = ?', [editor])?.timezone;
      const originalFetch = globalThis.fetch;
      let marketDataRequests = 0;
      let stockDayGate: { started: () => void; wait: Promise<void> } | null = null;
      globalThis.fetch = (async (input: RequestInfo | URL) => {
        const url = new URL(String(input));
        if (url.pathname.includes('holidaySchedule')) {
          marketDataRequests++;
          return Response.json([]);
        }
        const market = url.pathname.endsWith('/exchangeReport/FMTQIK');
        if (market || url.pathname.endsWith('/exchangeReport/STOCK_DAY')) {
          if (!market) marketDataRequests++;
          const gate = stockDayGate;
          if (gate && !market) {
            stockDayGate = null;
            gate.started();
            await gate.wait;
          }
          const date = String(url.searchParams.get('date') || '');
          const month = `${Number(date.slice(0, 4)) - 1911}/${date.slice(4, 6)}`;
          const data = Array.from({ length: new Date(Date.UTC(Number(date.slice(0, 4)), Number(date.slice(4, 6)), 0)).getUTCDate() },
            (_, day) => [`${month}/${String(day + 1).padStart(2, '0')}`, '', '0', '10', '10', '10', '10']);
          return Response.json({ stat: 'OK', data });
        }
        return new Response(null, { status: 404 });
      }) as typeof fetch;

      const waitForGeneratedTrade = async (targetLedgerId: string, targetDataOwner: string, planId: string) => {
        for (let attempt = 0; attempt < 150; attempt++) {
          const trade = queryOne(
            'SELECT id, user_id, account_id, date FROM stock_transactions WHERE user_id = ? AND recurring_plan_id = ? AND period_start_date = ?',
            [targetDataOwner, planId, scheduledDate],
          );
          const auditEntry = queryOne(
            "SELECT actor_user_id, actor_role, result, metadata FROM ledger_audit_log WHERE ledger_id = ? AND action = 'stock_recurring.generated' ORDER BY created_at DESC LIMIT 1",
            [targetLedgerId],
          );
          if (trade && auditEntry) return { trade, auditEntry };
          await new Promise((resolve) => setTimeout(resolve, 20));
        }
        const plan = queryOne('SELECT last_generated, updated_at FROM stock_recurring WHERE id = ?', [planId]);
        const transactions = queryAll('SELECT id, date, period_start_date FROM stock_transactions WHERE user_id = ? AND recurring_plan_id = ?', [targetDataOwner, planId]);
        const audits = queryAll("SELECT actor_user_id, actor_role, result, metadata FROM ledger_audit_log WHERE ledger_id = ? AND action = 'stock_recurring.generated'", [targetLedgerId]);
        assert.fail(`Stock recurring plan ${planId} was not processed for ledger ${targetLedgerId}; plan=${JSON.stringify(plan)} transactions=${JSON.stringify(transactions)} audits=${JSON.stringify(audits)}`);
      };

      try {
        db.run('UPDATE financial_ledgers SET timezone = ? WHERE id = ?', [ledgerTimezone, ledgerId]);
        db.run('UPDATE users SET timezone = ? WHERE id = ?', [memberTimezone, editor]);
        const recurringStock = await stocks.POST(request(editor, '/api/stocks', 'POST', {
          market: 'TW', symbol: '0050', name: 'Recurring ETF',
        }));
        assert.equal(recurringStock.status, 201, await recurringStock.clone().text());
        const recurringStockId = String((await recurringStock.json()).id);
        const duePlan = await stockRecurring.POST(request(editor, '/api/stock-recurring', 'POST', {
          stockId: recurringStockId, amount: 100, frequency: 'yearly', startDate: scheduledDate,
          accountId: sharedAccountId, note: 'Ledger timezone recurring fixture',
        }));
        assert.equal(duePlan.status, 200, await duePlan.clone().text());
        const duePlanId = String((await duePlan.json()).id);
        assert.equal(marketDataRequests, 0, 'future recurring plans should not trigger market-data requests');

        await stocks.GET(request(viewer, '/api/stocks'));
        assert.equal(queryOne('SELECT id FROM stock_transactions WHERE user_id = ? AND recurring_plan_id = ?', [dataOwner, duePlanId]), null,
          'viewers must not trigger shared recurring writes');

        await Promise.all([
          stocks.GET(request(editor, '/api/stocks')),
          stocks.GET(request(editor, '/api/stocks')),
        ]);
        const firstLedgerRun = await waitForGeneratedTrade(ledgerId, dataOwner, duePlanId);
        assert.ok(marketDataRequests >= 2, 'due plans should fetch holidays and historical prices');
        assert.equal(firstLedgerRun.trade.user_id, dataOwner);
        assert.equal(firstLedgerRun.trade.account_id, sharedAccountId);
        assert.equal(firstLedgerRun.auditEntry.actor_user_id, editor);
        assert.equal(firstLedgerRun.auditEntry.actor_role, 'editor');
        assert.equal(firstLedgerRun.auditEntry.result, 'success');
        const firstMetadata = typeof firstLedgerRun.auditEntry.metadata === 'string'
          ? JSON.parse(firstLedgerRun.auditEntry.metadata)
          : firstLedgerRun.auditEntry.metadata;
        assert.equal(firstMetadata.timezone, ledgerTimezone);
        assert.equal(firstMetadata.asOfDate, ledgerToday);
        assert.equal(Number(queryOne(
          'SELECT COUNT(*) AS count FROM stock_transactions WHERE user_id = ? AND recurring_plan_id = ?',
          [dataOwner, duePlanId],
        )?.count), 1, 'concurrent requests must not duplicate a recurring trade');
        assert.equal(Number(queryOne(
          "SELECT COUNT(*) AS count FROM ledger_audit_log WHERE ledger_id = ? AND action = 'stock_recurring.generated'",
          [ledgerId],
        )?.count), 1, 'a ledger-scoped run should emit one outcome audit');

        const manualStock = await stocks.POST(request(editor, '/api/stocks', 'POST', {
          market: 'TW', symbol: '0051', name: 'Manual recurring ETF',
        }));
        assert.equal(manualStock.status, 201, await manualStock.clone().text());
        const manualPlan = await stockRecurring.POST(request(editor, '/api/stock-recurring', 'POST', {
          stockId: String((await manualStock.json()).id), amount: 100, frequency: 'yearly', startDate: scheduledDate,
          accountId: sharedAccountId, note: 'Manual process recurring fixture',
        }));
        assert.equal(manualPlan.status, 200, await manualPlan.clone().text());
        const manualPlanId = String((await manualPlan.json()).id);
        let signalPriceLookup!: () => void;
        let releasePriceLookup!: () => void;
        const priceLookupStarted = new Promise<void>((resolve) => { signalPriceLookup = resolve; });
        const priceLookupHold = new Promise<void>((resolve) => { releasePriceLookup = resolve; });
        stockDayGate = { started: signalPriceLookup, wait: priceLookupHold };
        const priceRequestsBeforeManualRun = marketDataRequests;
        const automaticRead = stocks.GET(request(editor, '/api/stocks'));
        await priceLookupStarted;

        const lateStock = await stocks.POST(request(editor, '/api/stocks', 'POST', {
          market: 'TW', symbol: '0052', name: 'Late recurring ETF',
        }));
        assert.equal(lateStock.status, 201, await lateStock.clone().text());
        const latePlan = await stockRecurring.POST(request(editor, '/api/stock-recurring', 'POST', {
          stockId: String((await lateStock.json()).id), amount: 100, frequency: 'yearly', startDate: scheduledDate,
          accountId: sharedAccountId, note: 'Added during automatic recurring run',
        }));
        assert.equal(latePlan.status, 200, await latePlan.clone().text());
        const latePlanId = String((await latePlan.json()).id);
        const manualRunPromise = stockRecurringProcess.POST(request(editor, '/api/stock-recurring/process', 'POST'));
        releasePriceLookup();
        const [autoResponse, manualRun] = await Promise.all([automaticRead, manualRunPromise]);
        assert.equal(autoResponse.status, 200);
        assert.equal(manualRun.status, 200, await manualRun.clone().text());
        assert.equal((await manualRun.json()).generated, 2,
          'the explicit process route should join the active pass and drain newly due plans');
        assert.equal(marketDataRequests, priceRequestsBeforeManualRun + 2,
          'the joined passes should fetch each distinct stock price once');
        for (const planId of [manualPlanId, latePlanId]) {
          assert.equal(Number(queryOne(
            'SELECT COUNT(*) AS count FROM stock_transactions WHERE user_id = ? AND recurring_plan_id = ?',
            [dataOwner, planId],
          )?.count), 1, 'each due plan should create exactly one trade');
        }
        assert.equal(Number(queryOne(
          "SELECT COUNT(*) AS count FROM ledger_audit_log WHERE ledger_id = ? AND action = 'stock_recurring.generated'",
          [ledgerId],
        )?.count), 3, 'automatic and manual passes should each audit one generated result');

        const secondCreated = await ledgers.POST(request(owner, '/api/ledgers', 'POST', { name: 'Second investment ledger' }, ''));
        assert.equal(secondCreated.status, 201, await secondCreated.clone().text());
        secondaryLedgerId = String((await secondCreated.json()).id);
        secondaryDataOwner = String(queryOne('SELECT data_owner_id FROM financial_ledgers WHERE id = ?', [secondaryLedgerId])?.data_owner_id);
        db.run('INSERT INTO ledger_members (ledger_id, user_id, role, joined_at) VALUES (?, ?, \'editor\', ?)',
          [secondaryLedgerId, editor, Date.now()]);
        db.run('UPDATE financial_ledgers SET timezone = ? WHERE id = ?', [ledgerTimezone, secondaryLedgerId]);
        const secondaryStockId = uid();
        const secondaryPlanId = uid();
        db.run('INSERT INTO stocks (id,user_id,symbol,market,name,current_price,stock_type,currency,updated_at) VALUES (?,?,?,?,?,?,?,?,?)',
          [secondaryStockId, secondaryDataOwner, '0050', 'TW', 'Second recurring ETF', 10, 'etf', 'TWD', Date.now()]);
        db.run('INSERT INTO stock_recurring (id,user_id,stock_id,amount,frequency,start_date,account_id,note,is_active,last_generated,created_at,updated_at) VALUES (?,?,?,?,?,?,\'\',?,1,NULL,?,?)',
          [secondaryPlanId, secondaryDataOwner, secondaryStockId, 100, 'yearly', scheduledDate, 'Second ledger recurring fixture', Date.now(), Date.now()]);

        const secondLedgerRead = await stocks.GET(request(editor, '/api/stocks', 'GET', undefined, secondaryLedgerId));
        assert.equal(secondLedgerRead.status, 200);
        const secondLedgerRun = await waitForGeneratedTrade(secondaryLedgerId, secondaryDataOwner, secondaryPlanId);
        assert.equal(secondLedgerRun.trade.user_id, secondaryDataOwner);
        assert.equal(secondLedgerRun.auditEntry.actor_user_id, editor);
        const secondMetadata = typeof secondLedgerRun.auditEntry.metadata === 'string'
          ? JSON.parse(secondLedgerRun.auditEntry.metadata)
          : secondLedgerRun.auditEntry.metadata;
        assert.equal(secondMetadata.timezone, ledgerTimezone);

        // 計畫停住時每小時都會再試，狀態沒有變就不重複記錄。
        globalThis.fetch = (async () => new Response(null, { status: 503 })) as typeof fetch;
        db.run("UPDATE stocks SET symbol = '0053' WHERE id = ?", [secondaryStockId]);
        const context = { ledgerId: secondaryLedgerId, actorUserId: editor, actorEmail: '', role: 'editor' as const };
        const failures = () => Number(queryOne(
          "SELECT COUNT(*) AS count FROM ledger_audit_log WHERE ledger_id = ? AND action = 'stock_recurring.generated' AND result = 'failed'",
          [secondaryLedgerId],
        )?.count);
        const attempt = () => processStockRecurringForLedger(secondaryDataOwner, ledgerTimezone, context);
        db.run("UPDATE stock_recurring SET frequency = 'daily', start_date = '2020-01-02', last_generated = NULL WHERE id = ?", [secondaryPlanId]);
        db.run('DELETE FROM stock_transactions WHERE recurring_plan_id = ?', [secondaryPlanId]);
        assert.equal((await attempt()).skipped, 1);
        assert.equal((await attempt()).skipped, 1);
        assert.equal(failures(), 1, 'the same failure is audited once');
        db.run('UPDATE stock_recurring SET amount = 200, updated_at = ? WHERE id = ?', [Date.now() + 1, secondaryPlanId]);
        await attempt();
        assert.equal(failures(), 2, 'a changed plan is audited again');
      } finally {
        globalThis.fetch = originalFetch;
        if (originalLedgerTimezone) db.run('UPDATE financial_ledgers SET timezone = ? WHERE id = ?', [originalLedgerTimezone, ledgerId]);
        if (originalMemberTimezone) db.run('UPDATE users SET timezone = ? WHERE id = ?', [originalMemberTimezone, editor]);
        if (secondaryDataOwner) {
          for (const table of ['transactions', 'accounts', 'categories', 'budgets', 'recurring', 'stock_transactions', 'stock_dividends', 'stock_recurring', 'stocks', 'stock_settings', 'exchange_rates', 'exchange_rate_settings']) {
            db.run(`DELETE FROM ${table} WHERE user_id = ?`, [secondaryDataOwner]);
          }
        }
        if (secondaryLedgerId) {
          db.run('DELETE FROM financial_ledgers WHERE id = ?', [secondaryLedgerId]);
          secondaryLedgerId = '';
          secondaryDataOwner = '';
        }
      }
    });

    await t.test('investment viewers can read but cannot write or alter private settings', async () => {
      for (const [path, route] of [
        ['/api/stocks', stocks], ['/api/stock-transactions', stockTransactions],
        ['/api/stock-dividends', stockDividends], ['/api/stock-recurring', stockRecurring],
        ['/api/stock-realized', stockRealized], ['/api/stock-realized-pl', stockRealizedPl],
        ['/api/stock-settings', stockSettings], ['/api/exchange-rates', exchangeRates],
      ] as const) {
        assert.equal((await route.GET(request(viewer, path))).status, 200, path);
      }
      assert.equal(queryOne('SELECT user_id FROM stock_settings WHERE user_id = ?', [dataOwner]), null);
      assert.equal(queryOne('SELECT user_id FROM exchange_rate_settings WHERE user_id = ?', [dataOwner]), null);
      assert.equal((await stocks.POST(request(viewer, '/api/stocks', 'POST', {}))).status, 403);
      assert.equal((await stockTransactions.POST(request(viewer, '/api/stock-transactions', 'POST', {}))).status, 403);
      assert.equal((await stockDividends.POST(request(viewer, '/api/stock-dividends', 'POST', {}))).status, 403);
      assert.equal((await stockRecurring.POST(request(viewer, '/api/stock-recurring', 'POST', {}))).status, 403);
      assert.equal((await stockSettings.PUT(request(viewer, '/api/stock-settings', 'PUT', {}))).status, 403);
      assert.equal((await exchangeRates.PUT(request(viewer, '/api/exchange-rates', 'PUT', {}))).status, 403);
      assert.equal((await exchangeRateSettings.PUT(request(viewer, '/api/exchange-rates/settings', 'PUT', { autoUpdate: true }))).status, 403);
    });

    await t.test('viewer can read all bookkeeping APIs but every write method is forbidden', async () => {
      for (const [path, route] of [['/api/accounts', accounts], ['/api/categories', categories], ['/api/budgets', budgets], ['/api/recurring', recurring], ['/api/transactions', tx]] as const) {
        assert.equal((await route.GET(request(viewer, path))).status, 200, path);
        assert.equal((await route.POST(request(viewer, path, 'POST', {}))).status, 403, path);
      }
      for (const method of ['PUT', 'PATCH', 'DELETE'] as const) {
        assert.equal((await txItem[method](request(viewer, `/api/transactions/${transactionId}`, method, {}), { params: Promise.resolve({ txId: transactionId }) })).status, 403);
      }
      assert.equal((await exports.GET(request(viewer, '/api/transactions/export'))).status, 200);
      assert.equal((await reports.GET(request(viewer, '/api/reports?from=2026-10-01&to=2026-10-31'))).status, 200);
      assert.equal((await calendar.GET(request(viewer, '/api/calendar?date=2026-10-01'))).status, 200);
      assert.equal((await members.PATCH(request(editor, `/api/ledgers/${ledgerId}/members`, 'PATCH', { userId: viewer, role: 'editor' }), ctx())).status, 403);
      assert.equal((await audit.GET(request(viewer, `/api/ledgers/${ledgerId}/audit`), ctx())).status, 403);
      assert.equal((await tx.GET(request(viewer, `/api/transactions?ledgerId=${ledgerId}`, 'GET', undefined, `personal:${viewer}`))).status, 400);
    });

    await t.test('ledger list reports the timezone each ledger uses for its dates', async () => {
      db.run("UPDATE users SET timezone = 'America/Los_Angeles' WHERE id = ?", [viewer]);
      db.run("UPDATE financial_ledgers SET timezone = 'Asia/Tokyo' WHERE id = ?", [ledgerId]);
      try {
        const rows = await (await ledgers.GET(request(viewer, '/api/ledgers', 'GET', undefined, ''))).json();
        const timezones = Object.fromEntries(rows.map((row: { id: string; timezone: string }) => [row.id, row.timezone]));
        assert.deepEqual(timezones, { [ledgerId]: 'Asia/Tokyo', [`personal:${viewer}`]: 'America/Los_Angeles' });
      } finally {
        db.run("UPDATE users SET timezone = 'Asia/Taipei' WHERE id = ?", [viewer]);
        db.run("UPDATE financial_ledgers SET timezone = 'Asia/Taipei' WHERE id = ?", [ledgerId]);
      }
    });

    await t.test('reports add the info board only on request, always for the signed-in user', async () => {
      const holdings = async (person: string) => {
        const { infoBoard } = await (await reports.GET(request(person, '/api/reports?include=infoBoard'))).json();
        assert.equal(infoBoard.sections.length, 4);
        return infoBoard.sections[0].rows.map((row: { item: string }) => row.item);
      };
      // 選的是共享帳本，仍只看得到自己的個人持股。
      assert.ok((await holdings(owner)).includes('PRIVATE Private holding'));
      assert.ok(!(await holdings(viewer)).includes('PRIVATE Private holding'));
      const plain = await (await reports.GET(request(owner, '/api/reports'))).json();
      assert.equal('infoBoard' in plain, false);
    });

    await t.test('personal preferences stay private; viewers do not generate shared recurring writes', async () => {
      const sharedInvestmentAuth = await requireAuth(request(viewer, '/api/stocks'));
      assert.ok(!(sharedInvestmentAuth instanceof Response));
      assert.equal(sharedInvestmentAuth.userId, dataOwner);
      for (const path of ['/api/user/settings/default-currency', '/api/user/api-tokens']) {
        const auth = await requireAuth(request(viewer, path));
        assert.ok(!(auth instanceof Response));
        assert.equal(auth.userId, viewer);
      }
      const recurringId = uid();
      db.run('INSERT INTO recurring (id,user_id,type,amount,frequency,start_date,note,updated_at) VALUES (?,?,?,?,?,?,?,?)',
        [recurringId, dataOwner, 'expense', 10, 'monthly', todayInUserTz('Asia/Taipei'), 'Shared recurring fixture', Date.now()]);
      assert.equal((await recurring.GET(request(viewer, '/api/recurring'))).status, 200);
      assert.equal(queryOne('SELECT id FROM transactions WHERE source_recurring_id = ?', [recurringId]), null);
      assert.equal((await recurring.GET(request(editor, '/api/recurring'))).status, 200);
      assert.ok(queryOne('SELECT id FROM transactions WHERE source_recurring_id = ? AND user_id = ?', [recurringId, dataOwner]));
      db.run('UPDATE users SET is_active = 0 WHERE id = ?', [viewer]);
      assert.equal((await tx.GET(request(viewer, '/api/transactions'))).status, 401);
      db.run('UPDATE users SET is_active = 1 WHERE id = ?', [viewer]);
    });

    await t.test('role changes, removal and leave immediately revoke access without moving data', async () => {
      assert.equal((await members.PATCH(request(owner, `/api/ledgers/${ledgerId}/members`, 'PATCH', { userId: viewer, role: 'editor' }), ctx())).status, 200);
      assert.equal((await members.DELETE(request(owner, `/api/ledgers/${ledgerId}/members`, 'DELETE', { userId: viewer }), ctx())).status, 200);
      assert.equal((await tx.GET(request(viewer, '/api/transactions'))).status, 404);
      assert.equal((await stocks.GET(request(viewer, '/api/stocks'))).status, 404);
      assert.equal(queryOne('SELECT user_id FROM transactions WHERE id = ?', [transactionId])?.user_id, dataOwner);
      assert.equal((await leave.POST(request(editor, `/api/ledgers/${ledgerId}/leave`, 'POST'), ctx())).status, 200);
      assert.equal((await tx.GET(request(editor, '/api/transactions'))).status, 404);
      const token = await invite(editor, 'editor');
      assert.equal((await accept.POST(request(editor, '/api/ledgers/invitations/accept', 'POST', { token }))).status, 200);
    });

    await t.test('owner must transfer before leaving/deleting; deletion of a former owner preserves ledger data', async () => {
      assert.equal((await leave.POST(request(owner, `/api/ledgers/${ledgerId}/leave`, 'POST'), ctx())).status, 409);
      await assert.rejects(deleteUserCompletely(owner), LedgerOwnershipTransferRequiredError);
      assert.throws(() => db.run('DELETE FROM users WHERE id = ?', [owner]), /LEDGER_OWNERSHIP_TRANSFER_REQUIRED/);
      assert.equal((await transfer.POST(request(owner, `/api/ledgers/${ledgerId}/transfer`, 'POST', { userId: editor }), ctx())).status, 200);
      assert.equal(queryOne('SELECT owner_user_id FROM financial_ledgers WHERE id = ?', [ledgerId])?.owner_user_id, editor);
      assert.equal(queryOne('SELECT role FROM ledger_members WHERE ledger_id = ? AND user_id = ?', [ledgerId, owner])?.role, 'editor');
      await deleteUserCompletely(owner);
      assert.equal(queryOne('SELECT user_id FROM transactions WHERE id = ?', [transactionId])?.user_id, dataOwner);
      assert.equal(queryOne('SELECT id FROM transactions WHERE id = ?', [privateTx]), null);
      assert.equal((await tx.GET(request(editor, '/api/transactions'))).status, 200);
    });
  } finally {
    await new Promise((resolve) => setTimeout(resolve, 100));
    for (const table of ['transactions', 'accounts', 'categories', 'budgets', 'recurring', 'stock_transactions', 'stock_dividends', 'stock_recurring', 'stocks', 'stock_settings', 'exchange_rates', 'exchange_rate_settings', 'deleted_defaults', 'credit_card_repayment_summaries', 'transaction_attachments', 'user_photo_keys', 'user_settings']) {
      for (const id of [dataOwner, secondaryDataOwner, ...people]) db.run(`DELETE FROM ${table} WHERE user_id = ?`, [id]);
    }
    for (const id of [ledgerId, secondaryLedgerId]) {
      if (id) db.run('DELETE FROM financial_ledgers WHERE id = ?', [id]);
    }
    for (const person of people) {
      db.run('DELETE FROM data_operation_audit_log WHERE user_id = ?', [person]);
      db.run('DELETE FROM login_sessions WHERE user_id = ?', [person]);
      db.run('DELETE FROM users WHERE id = ?', [person]);
    }
    db.run("UPDATE system_settings SET stock_auto_update_enabled = ? WHERE id = 1", [stockSetting]);
    db.close();
    for (const socket of sockets) socket.destroy();
    await new Promise<void>((resolve) => smtp.close(() => resolve()));
    for (const [key, value] of originalEnv) { if (value === undefined) delete process.env[key]; else process.env[key] = value; }
  }
});
