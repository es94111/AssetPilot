// --go 模式的右站：Go 在前、Next.js 在後，兩個程序共用同一個資料庫與模擬服務。
// 沒有 --go 時不會用到這個檔案的任何功能。
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { closeSync, existsSync, openSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { settleDividendBuys } from './dividends.mjs';
import { settleImportedDividends } from './stock-files.mjs';
import { settleCloses, settleReadyLedgers, settleRecurring } from './intended.mjs';
import { compareIssued, readIssued } from './issued.mjs';

const databases = ['parity_a_test', 'parity_b_test'];
const probe = 'parity-probe';

// 自我檢查用的網址：已列入模擬、可以直接 GET 的才放。其他組只檢查會不會擋下未列入的網址。
const listed = {
  investments: 'https://v6.exchangerate-api.com/v6/free/latest/TWD',
};

export function checkGroups(value) {
  const groups = value.split(',');
  if (!groups.every((name) => /^[a-z0-9]+(-[a-z0-9]+)*$/.test(name)) ||
      (groups.length > 1 && groups.some((name) => name === 'none' || name === 'all'))) {
    throw new Error('--go 要填 none、all，或以逗號分隔的群組名稱，例如 --go=public,retired');
  }
  return groups;
}

export function goStation(value, home, suite) {
  const groups = checkGroups(value);
  const files = Object.fromEntries(databases.map((name) => [name, join(home, name + '.ids')]));
  // 附加模式：Next.js、Go 與比對器寫進同一個檔案，順序就是實際發生的順序。
  let fixed; // 固定不動的時鐘，selfCheck 核對後才有值
  const handles = Object.fromEntries(databases.map((name) => [name, openSync(files[name], 'a', 0o600)]));
  const log = join(home, 'go-station.log');
  const calls = join(home, 'parity_b_test.calls');
  const bridge = join(home, 'bridge.sock');
  const output = openSync(log, 'a', 0o600);
  return {
    groups: value,
    bridgeEnv: { PARITY_BRIDGE: bridge },
    ids: (database) => handles[database],

    launch(env, port, nextPort) {
      return spawn(join(home, 'assetpilot'), [], {
        stdio: ['ignore', output, output, handles.parity_b_test],
        env: { ...env, HOSTNAME: '127.0.0.1', PORT: String(port), LEGACY_URL: 'http://127.0.0.1:' + nextPort,
          GO_ROUTES: value + ',' + probe },
      });
    },

    // 先確認時鐘、識別碼和模擬連線都接通，再送劇本。接錯時在這裡就能看出是哪一項。
    async selfCheck(port, now) {
      const urls = ['https://unlisted.example.test/private', ...(listed[suite] ? [listed[suite]] : [])];
      const query = urls.map((url) => 'url=' + encodeURIComponent(url)).join('&');
      const response = await fetch(`http://127.0.0.1:${port}/api/${probe}?${query}`, { headers: { Cookie: 'authToken=probe' } });
      assert.equal(response.status, 200, 'Go 站自我檢查沒有回應');
      const { now: clock, id, calls: results, owned } = await response.json();
      assert.equal(clock, now, 'Go 站的時鐘沒有固定');
      fixed = now;
      assert.ok(readIssued(readFileSync(files.parity_b_test, 'utf8')).has(id.replaceAll('-', '')), 'Go 站沒有回報新識別碼');
      assert.deepEqual(results, [0, ...(listed[suite] ? [200] : [])], 'Go 站的對外連線沒有接到模擬服務');
      const recorded = readFileSync(calls, 'utf8').trim().split('\n');
      assert.deepEqual(recorded.slice(0, 3), ['ready', 'unexpected', 'refused GET unlisted.example.test'], '沒有記下被擋的外部網址');
      writeFileSync(calls, 'ready\n'); // 檢查用的呼叫不列入劇本的核對
      const operations = owned.filter((op) => !op.endsWith('/api/' + probe));
      if (!groups.includes('none') && !operations.length) {
        throw Object.assign(new Error(`Go 沒有登記 ${value} 群組的任何操作，請確認群組名稱和 internal/routes 的登記`), { code: 'GO_STATION' });
      }
    },

    compare(left, right, cases) {
      settleImportedDividends(right); // 要先於下一行，那裡會改掉第一筆股利的買進
      settleDividendBuys(right);
      const [a, b] = databases.map((name) => readIssued(readFileSync(files[name], 'utf8')));
      settleFees(right);
      settleRecurring(right);
      settleReadyLedgers(right);
      settleCloses(left);
      // v8.1 不再記錄可能含密鑰的 Webhook 網址。只從 Node 的稽核對照值移去這一欄。
      for (const row of left.get('public.data_operation_audit_log').rows) {
        if (!['webhook_subscription_create', 'webhook_subscription_update'].includes(row.action)) continue;
        const metadata = JSON.parse(row.metadata);
        delete metadata.webhook_url;
        row.metadata = JSON.stringify(metadata);
      }
      settleVersions([left, right], fixed);
      return compareIssued(left, right, a, b, (index) => index < 0 ? '啟動時' : cases[index].name);
    },

    save: (routed) => writeFileSync(join(home, 'routed.json'), JSON.stringify(routed)),

    close() {
      for (const handle of [...Object.values(handles), output]) closeSync(handle);
      for (const line of failures(readFileSync(log, 'utf8'))) console.error('Go 站紀錄', line);
    },
  };
}

// Go 的手續費固定比主交易晚一毫秒，清單的順序才不會隨機（見 transactions.InsertIncomeExpense）。
// Node 寫入時再取一次時間，正式環境自然較晚，但比對時的時鐘固定不動，兩筆會相同。
// 只還原剛好一毫秒的這一種，其他時間差仍然算差異。回應的部分在 internal/parity 的 feeDelay。
export function settleFees(tables) {
  const rows = tables.get('public.transactions')?.rows ?? [];
  const mains = new Map(rows.map((row) => [row.id, row]));
  for (const row of rows) {
    const main = row.is_fx_fee === '1' && mains.get(row.linked_id);
    if (!main || BigInt(row.created_at) !== BigInt(main.created_at) + 1n) continue;
    if (row.updated_at === row.created_at) row.updated_at = main.created_at;
    row.created_at = main.created_at;
  }
}

// 同一毫秒內再改一次，Go 的版本會加 1，Node 有些地方不變（見 httpapi.NextVersion）。
// 時鐘固定不動，所以比固定時間晚不到 50 毫秒的 updated_at 都是這樣來的，兩邊都還原成固定時間。
// 只處理有版本檢查的資料表。回應的部分在 internal/parity 的 laterVersion，會核對兩邊的先後。
export function settleVersions(sides, now) {
  for (const tables of sides) {
    for (const name of ['accounts', 'transactions', 'user_settings', 'budgets', 'savings_goals', 'repayment_plans', 'recurring']) {
      for (const row of tables.get('public.' + name)?.rows ?? []) {
        if (Number(row.updated_at) > now && Number(row.updated_at) <= now + 50) row.updated_at = String(now);
      }
    }
  }
}

// 回應 500 或 503 時，原因只寫在 Go 的紀錄裡。測試站的暫存資料夾結束後就刪除，
// 所以在這裡印出來。看起來像權杖或電子郵件的內容一律遮住。
export function failures(log) {
  const lines = [];
  for (const line of log.split('\n')) {
    if (line === '') continue;
    let entry;
    try {
      entry = JSON.parse(line);
    } catch {
      entry = { level: 'ERROR', msg: line }; // 例如 panic 直接寫到標準錯誤
    }
    if (entry.level !== 'ERROR' && entry.level !== 'WARN') continue;
    const text = [entry.msg, entry.method, entry.path, entry.task, entry.err ?? entry.panic].filter(Boolean).join(' ');
    lines.push(text.split('\n').slice(0, 12).join('\n    ')
      .replaceAll(/[^\s"'=]+@[^\s"'=]+/g, '[email]').replaceAll(/[A-Za-z0-9_-]{24,}/g, '[遮蔽]').slice(0, 1200));
  }
  if (lines.length <= 10) return lines;
  return [...lines.slice(0, 10), `還有 ${lines.length - 10} 筆錯誤`];
}

export function readRouted(home) {
  const file = join(home, 'routed.json');
  return existsSync(file) ? [JSON.parse(readFileSync(file, 'utf8'))] : [];
}

// 全部組別跑完後統計。指定的群組只要有一個沒有請求落在 Go 就回傳失敗原因。
export function summarize(value, routed, print = console.log) {
  const operations = new Map();
  let forwarded = 0;
  let entry = 0;
  for (const part of routed) {
    forwarded += part.forwarded;
    entry += part.entry;
    for (const [route, n] of Object.entries(part.go)) operations.set(route, (operations.get(route) ?? 0) + n);
  }
  const handled = [...operations.values()].reduce((sum, n) => sum + n, 0);
  print(`合計：Go 處理 ${handled} 個請求、轉送 ${forwarded} 個` + (entry ? `、入口檢查直接回應 ${entry} 個` : ''));
  for (const [route, n] of [...operations].sort(([a], [b]) => a < b ? -1 : 1)) print(`  ${route}：${n}`);
  const groups = checkGroups(value);
  if (value === 'none') return handled ? '--go=none 應全部轉送' : null;
  const reached = new Set([...operations.keys()].map((route) => route.split(' ')[0]));
  const absent = value === 'all' ? (handled ? [] : ['all']) : groups.filter((name) => !reached.has(name));
  return absent.length ? `沒有任何請求由 Go 的 ${absent.join('、')} 群組處理。請確認群組名稱，以及選到的組別有這些操作` : null;
}
