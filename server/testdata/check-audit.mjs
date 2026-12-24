// 帳本權限與稽核的案例。答案一律由現行 Node 函式產生。
// 資料庫換成只記錄參數的替身，不連線。
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { referenceDir } from './reference.mjs';

const cycle = (arr, i) => arr[i % arr.length];

// 和 internal/ledger/golden_test.go 建立的測試資料相同。登入者一律是 u1。
const ledgers = {
  'personal:u1': { data_owner_id: 'u1', is_shared: 0, timezone: 'Asia/Taipei', role: 'owner' },
  'shared-owner': { data_owner_id: 'data-owner', is_shared: 1, timezone: 'Pacific/Honolulu', role: 'owner' },
  'shared-editor': { data_owner_id: 'data-editor', is_shared: 1, timezone: 'Pacific/Honolulu', role: 'editor' },
  'shared-viewer': { data_owner_id: 'data-viewer', is_shared: 1, timezone: '', role: 'viewer' },
};

function contextInputs() {
  const ids = [
    '', ...Object.keys(ledgers), 'personal:u2', 'shared-other', 'missing', 'SHARED-OWNER',
    ' shared-editor ', '\u00a0shared-viewer\t', '   ', 'shared-editor,shared-owner', 'x'.repeat(5000), 'é',
  ];
  const queries = [
    '', '?ledgerId=', '?ledgerId=shared-editor', '?ledgerId=+shared-editor%20', '?ledgerId=shared%2Deditor',
    '?ledgerId=shared-viewer&ledgerId=shared-owner', '?ledgerId=&ledgerId=shared-owner', '?LedgerId=shared-owner',
    '?a=1;ledgerId=shared-owner', '?ledgerId=shared-owner;', '?ledgerId=shared-owner%', '?ledgerId=%zz',
    '?ledger%49d=shared-owner', '?ledgerId=%FF', '?ledgerId=%C3%A9', '?ledgerId=%E3%80%80shared-owner%EF%BB%BF', '?ledgerId',
  ];
  const paths = [
    '/api/transactions', '/api/transactions/tx-1', '/api/transactions/a%2Fb', '/api/accounts/%E4%B8%AD',
    '/api/transactions/tx-1/attachments/9/file', '/api/stock-recurring/process',
  ];
  const methods = ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD', 'OPTIONS'];
  const addresses = ['203.0.113.7', '1.1.1.1, 203.0.113.7', ' ::ffff:203.0.113.7 ', ', 203.0.113.7', '', '2001:DB8::1', 'é'];
  const agents = ['Mozilla/5.0', 'é\u00ff', '', 'a'.repeat(600)];
  const rows = [];
  for (const id of ids) {
    for (const query of queries) {
      const i = rows.length;
      rows.push({
        method: cycle(methods, i), url: cycle(paths, i + rows.length) + query,
        ledger: id, address: cycle(addresses, i), agent: cycle(agents, i),
        device: i % 3 ? '' : 'device-123', status: cycle([200, 201, 399, 400, 404, 500], i),
      });
    }
    for (const method of methods) {
      rows.push({ method, url: '/api/budgets/b-1', ledger: id, address: '192.0.2.1', agent: 'x', device: '', status: 200 });
    }
  }
  return rows;
}

// lib/db.ts 第一次使用後就不再更換資料庫，所以整個程序共用同一個替身。
function useFakeDatabase() {
  if (globalThis.__assetPilotDb) return globalThis.__assetPilotDb;
  const writes = [];
  const query = (sql, [userId, ledgerId]) => {
    assert.match(sql, /JOIN ledger_members m/);
    assert.equal(userId, 'u1');
    return ledgers[ledgerId] && { id: ledgerId, ...ledgers[ledgerId] };
  };
  globalThis.__assetPilotDb = {
    writes,
    run: (sql, params) => writes.push({ table: /INTO (\w+)/.exec(sql)[1], params }),
    prepare: (sql) => {
      let row;
      return {
        bind: (params) => { row = query(sql, params); },
        step: () => Boolean(row), getAsObject: () => row, free() {},
      };
    },
  };
  return globalThis.__assetPilotDb;
}

export async function ledgerCases(lib) {
  const { isLedgerDataPath, ledgerFileUrl, resolveLedgerAccess } = await lib('ledgerPolicy');
  const { applyLedgerContext, withLedgerWriteAudit } = await lib('ledgerContext');
  const { NextRequest, NextResponse } = await import('next/server');
  const rows = [];
  const add = (kind, input, out) => rows.push({ kind, in: input, out });

  const policy = readFileSync(join(referenceDir(), 'lib/ledgerPolicy.ts'), 'utf8');
  const prefixes = policy.match(/"\/api\/[^"]+"/g).map((s) => s.slice(1, -1));
  assert(prefixes.length > 20);
  const others = ['/api/ledgers', '/api/user/settings/default-currency', '/api/v1/transactions', '/api/admin/users', '/', ''];
  for (const base of [...prefixes, ...others]) {
    for (const path of [base, base + '/', base + '/id-1', base + '-other', base + 's', '/x' + base, base.toUpperCase(), base + '/a/b', base.slice(0, -1)]) {
      add('path', path, isLedgerDataPath(path));
    }
  }
  for (const role of ['owner', 'editor', 'viewer', 'unexpected', 'OWNER', '']) {
    for (const method of ['GET', 'HEAD', 'OPTIONS', 'POST', 'PUT', 'PATCH', 'DELETE', 'get', 'post', 'TRACE']) {
      for (const found of [true, false]) {
        const { allowed, reason = '' } = resolveLedgerAccess({ role, method, memberFound: found });
        add('access', { role, method, found }, { allowed, reason });
      }
    }
  }
  for (let i = 0; i < 1500; i++) {
    const url = '/api/transactions/tx-' + i + '/attachments/' + (i * 7919).toString(16) + '/file';
    const id = cycle(['', 'personal:u' + i, 'shared' + i, 'a b&c=d/e?' + i, '中文' + i, "~*'()!-._" + i, '%2F+' + i], i);
    add('file-url', { url, id }, ledgerFileUrl(url, id));
  }

  const { writes } = useFakeDatabase();
  for (const input of contextInputs()) {
    let auth;
    const handler = withLedgerWriteAudit(async (request) => {
      auth = applyLedgerContext(request, { userId: 'u1', userTimezone: 'Asia/Tokyo', email: 'u1@example.test' }, { skipAutomaticProcessing: true });
      return auth instanceof NextResponse ? auth : NextResponse.json({}, { status: input.status });
    });
    const headers = { 'x-forwarded-for': input.address, 'user-agent': input.agent, 'x-assetpilot-device-id': input.device };
    if (input.ledger) headers['x-ledger-id'] = input.ledger;
    const response = await handler(new NextRequest('http://localhost' + input.url, { method: input.method, headers }));
    const rejected = auth instanceof NextResponse;
    const audits = writes.splice(0).filter((w) => w.table === 'ledger_audit_log').map(({ params }) => params.slice(1, 12));
    add('context', input, {
      status: rejected ? response.status : 0,
      body: rejected ? await response.text() : '',
      auth: rejected ? null : {
        owner: auth.userId, actor: auth.actorUserId, timezone: auth.userTimezone,
        ledger: auth.ledgerId, role: auth.ledgerRole, shared: auth.isSharedLedger,
      },
      audits,
    });
  }
  return rows;
}

export async function auditCases(lib) {
  const audit = await lib('auditHelpers');
  const { writes } = useFakeDatabase();
  const rows = [];
  const add = (kind, input, out) => rows.push({ kind, in: input, out });

  const pieces = ['', '=', '+', '-', '@', '"', ',', '\n', '\r', '\t', ' ', "'", '中文', '🙂', 'a', '1.5', '\ufeff', '=1+1', '\r\n'];
  const texts = pieces.flatMap((a) => pieces.map((b) => a + b));
  const values = [...texts, null, true, false, 0, -0, 1, -5, 0.1, -0.5, 1e21, 1e-7, 123456789012, 1.005];
  for (let i = 0; i < 800; i++) {
    const headers = [cycle(texts, i), '日期', cycle(texts, i * 7)].slice(0, i % 4);
    const cells = Array.from({ length: i % 4 }, (_, row) => Array.from({ length: 3 }, (_, col) => cycle(values, i * 5 + row * 31 + col * 11)));
    add('csv', { headers, rows: cells }, audit.buildCsv(headers, cells));
  }
  for (let i = 0; i < 400; i++) {
    const input = [cycle(['2026-12-23', '', null], i), cycle(['expense', 'income', ''], i >> 1), cycle(['c1', '', null], i >> 2),
      cycle([0, 1, -5, 0.1, 1e21, 1e-7, 1234.5, 99999999], i), cycle(['a1', '', null], i >> 3), cycle(texts, i)];
    add('hash', input, audit.makeTxHash(...input));
  }
  const two = (n) => String(n).padStart(2, '0');
  const dates = ['', '2026-1-1', ' 2026-01-01', '2026-01-01\n', '2026-01-01T00:00:00Z', '２０２６-01-01', '0000-01-01', '9999-12-31', '2026/01/01', 'abcd-ef-gh', '02026-01-01'];
  for (const year of ['2024', '2026']) {
    for (let month = 0; month <= 14; month++) for (let day = 0; day <= 33; day++) dates.push(`${year}-${two(month)}-${two(day)}`);
  }
  for (const date of dates) add('date', date, audit.isValidIso8601Date(date));

  // 把原始碼出現的每個英文單字都當成欄位送進去，留下來的就是允許清單。
  const source = readFileSync(join(referenceDir(), 'lib/auditHelpers.ts'), 'utf8');
  const words = [...new Set(source.match(/[A-Za-z_]+/g))].sort();
  const record = (args, call) => {
    call();
    const [{ params }] = writes.splice(0);
    const [, userId, role, action, ip, agent, , result, admin, metadata] = params;
    add('operation', args, { userId, role, action, ip, agent, result, admin, metadata });
  };
  const everything = Object.fromEntries(words.map((word) => [word, 1]));
  record({ action: 'keys', metadata: everything }, () => audit.writeOperationAudit({ action: 'keys', metadata: everything }));
  const metadata = [
    undefined, null, {}, { secret: 'x' }, { rows: 1, secret: 'x', imported: 2 }, { warnings: 0, errors: null, rows: '1' },
    { filename: '中文 "引號" <b>&\u2028\u0001\n🙂.csv', filterParams: { b: [1, { z: 1, a: null }], a: '' } }, { next: '/a?b=c&d', self: true, matched: 1.5 },
  ];
  for (let i = 0; i < 160; i++) {
    const args = {
      userId: cycle([undefined, 'u1', ''], i), role: cycle([undefined, 'admin', ''], i >> 1), action: 'action-' + i,
      ipAddress: cycle([undefined, '203.0.113.7'], i), userAgent: cycle([undefined, 'x', '中'.repeat(501), 'b'.repeat(500)], i),
      result: cycle([undefined, 'failed', 'success'], i), isAdminOperation: cycle([undefined, true, false], i), metadata: cycle(metadata, i),
    };
    record(args, () => audit.writeOperationAudit(args));
  }
  for (let i = 0; i < 160; i++) {
    const headers = {
      'x-forwarded-for': cycle(['203.0.113.7', '1.1.1.1, ::FFFF:203.0.113.8', '2001:DB8::1', 'é'], i),
      'user-agent': cycle(['Mozilla/5.0', '', 'é\u00ff', 'a'.repeat(450)], i >> 1), 'x-assetpilot-device-id': cycle(['', 'dev<1>', 'd'.repeat(80)], i),
    };
    const auth = {
      userId: 'owner-' + i, actorUserId: 'actor-' + i, isSharedLedger: i % 4 === 1, ledgerId: 'ledger "<' + i,
      isAdmin: i % 3 > 0, isSuperAdmin: i % 3 === 2,
    };
    const args = { action: 'sensitive-' + i, result: cycle([undefined, 'failed'], i), metadata: cycle(metadata, i) };
    record({ headers, auth, ...args }, () => audit.auditSensitiveAction({ headers: new Headers(headers) }, auth, args));
  }
  return rows;
}
