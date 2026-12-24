// 移除 Node 伺服器的檔案清單。可以重複執行，加上 --dry-run 只列出不刪除。
//
// 其他人的修正合併進來之後，依序執行：
//   python tools/remove-node-pages.py     頁面不再檢查登入
//   python tools/remove-node-types.py     只要型別的匯入改用 types/api.ts
//   node tools/remove-node.mjs            刪除檔案、精簡同時測兩邊的測試
//   python tools/remove-node-codemod.py   Go 測試改用 noderef.Command，之後要 gofmt
// lib/ 不寫死清單：從網頁、保留的工具往下找，沒有用到的才刪除。
import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import path from 'node:path';

const FIXED = [
  'app/api', 'app/monitoring', 'app/.well-known', 'app/oauth', 'app/finance/transactions/actions.ts',
  'app/accounts', 'app/admin', 'app/budgets', 'app/categories', 'app/reports', 'app/transactions',
  'app/settings/page.tsx', 'app/stocks/page.tsx', 'app/app/line-callback', 'app/auth/line',
  'proxy.ts', 'instrumentation.ts', 'sentry.server.config.ts', 'sentry.edge.config.ts',
  'components/ui/Badge.tsx',
  'tools/rotate-key.ts', 'tools/migrate-export.ts', 'tools/migrate-import.ts', 'tools/root-kek.ts', 'tools/rotate-photo-master-key.ts',
  'tools/check-openapi-drift.ts', 'tools/check-iso-utc-format.ts', 'tools/sla-monthly-report.ts',
  'tools/web-export', 'tools/e2e-static.mjs', 'playwright.static.config.ts',
  'tests/helpers', 'tests/support', 'tests/lib/lineMessaging.test.ts', 'tests/lib/lineRecordParser.test.ts',
  'types/sharp.d.ts', 'types/sql.js.d.ts',
];
// 這些測試同時測網頁和伺服器的函式，只移除用到伺服器函式的案例。
const PRUNE = ['apiIntegrationUi', 'calendar', 'csvRows', 'dashboardPreferences', 'reportCurrency', 'sentryPrivacy'].map((n) => `tests/lib/${n}.test.ts`);
const dry = process.argv.includes('--dry-run');
const tracked = execFileSync('git', ['-c', 'core.quotepath=off', 'ls-files'], { encoding: 'utf8' }).split('\n').filter((f) => f && existsSync(f));
const gone = new Set(tracked.filter((f) => FIXED.some((d) => f === d || f.startsWith(d + '/'))));

function resolve(from, spec) {
  const base = spec.startsWith('@/') ? spec.slice(2) : spec.startsWith('.') ? path.posix.join(path.posix.dirname(from), spec) : null;
  if (!base) return null;
  for (const s of ['', '.ts', '.tsx', '.js', '.mjs', '.cjs', '.json', '/index.ts', '/index.tsx']) {
    if (existsSync(base + s) && statSync(base + s).isFile()) return base + s;
  }
  return null;
}
// 只取型別的匯入不算用到。留下的檔案若還引用已刪除檔案的型別，最後會列出來處理。
const TYPES = /^(?:import|export) type [^;]*?from\s*['"]([^'"]+)['"];?/gm;
const importsOf = (file) => [...readFileSync(file, 'utf8').replace(/^\s*(?:\/\/|\/?\*).*$/gm, '').replace(TYPES, '').matchAll(/(?:from\s*|import\s*\(?\s*|require\(\s*|new URL\(\s*)['"]([^'"]+)['"]/g)]
  .map((m) => resolve(file, m[1])).filter(Boolean);
function reach(entries) {
  const seen = new Set(entries), queue = [...entries];
  while (queue.length) for (const next of importsOf(queue.pop())) if (!seen.has(next) && !gone.has(next)) { seen.add(next); queue.push(next); }
  return seen;
}

const pruned = new Set();
const code = (f) => /\.(ts|tsx|mjs|js)$/.test(f) && !gone.has(f);
const web = reach(tracked.filter((f) => code(f) && /^(app|components|hooks|types|tools|tests\/e2e)\//.test(f) || f === 'instrumentation-client.ts'));
for (const f of tracked) if (f.startsWith('lib/') && !web.has(f) && !/^lib\/i18n\/(dictionaries|generated)\//.test(f)) gone.add(f);
for (const f of PRUNE.filter((name) => existsSync(name))) {
  const source = readFileSync(f, 'utf8');
  const lost = new Set();
  let text = source.replace(/^import \{([^}]*)\} from '([^']+)';\n/gm, (all, names, from) => {
    if (!gone.has(resolve(f, from))) return all;
    for (const n of names.split(',')) if (n.trim()) lost.add(n.trim().replace(/^type /, ''));
    return '';
  });
  if (!lost.size) continue;
  const used = new RegExp(`\\b(?:${[...lost].join('|')})\\b`);
  const cut = [];
  text = text.replace(/^test\([\s\S]*?^\}\);\n\n?/gm, (block) => used.test(block) ? (cut.push(block.split('\n')[0]), '') : block);
  if (dry) console.log(`精簡 ${f}：移除 ${cut.length} 個案例\n  ${cut.join('\n  ')}`);
  else { writeFileSync(f, text); execFileSync('git', ['add', f]); }
  pruned.add(f);
}
// 測試只要用到任何已刪除的檔案就一起刪除，包含以文字路徑讀取原始碼的測試。
for (const f of tracked.filter((name) => /^tests\/lib\//.test(name) && !pruned.has(name))) {
  const text = readFileSync(f, 'utf8');
  const named = [...text.matchAll(/['"`](?:\.\.\/)*((?:app|lib|tools|tests|components)\/[\w./[\]-]+)['"`]/g)].map((m) => resolve('x', './' + m[1])).filter(Boolean);
  const bad = [...importsOf(f), ...named].filter((x) => gone.has(x));
  if (bad.length) { gone.add(f); if (dry) console.log(`測試 ${f} ← ${[...new Set(bad)].slice(0, 4).join(' ')}`); }
}
for (const f of tracked.filter((name) => !gone.has(name) && /\.tsx?$/.test(name))) {
  const lost = [...readFileSync(f, 'utf8').matchAll(TYPES)].map((m) => resolve(f, m[1])).filter((x) => gone.has(x));
  if (lost.length) console.log(`型別 ${f} ← ${lost.join(' ')}`);
}
const list = [...gone].sort();
const lines = list.reduce((n, f) => n + readFileSync(f, 'utf8').split('\n').length - 1, 0);
if (dry) {
  const kept = tracked.filter((f) => !gone.has(f));
  console.log('保留的 lib：\n' + kept.filter((f) => f.startsWith('lib/')).join('\n'));
  console.log('保留的測試：\n' + kept.filter((f) => f.startsWith('tests/lib/')).join('\n'));
} else for (let i = 0; i < list.length; i += 100) execFileSync('git', ['rm', '-qf', '--', ...list.slice(i, i + 100)]);
console.log(`${dry ? '會刪除' : '已刪除'} ${list.length} 個檔案，${lines} 行（lib ${list.filter((f) => f.startsWith('lib/')).length}、app ${list.filter((f) => f.startsWith('app/')).length}、tests ${list.filter((f) => f.startsWith('tests/')).length}）`);
