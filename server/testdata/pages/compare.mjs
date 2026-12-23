// 逐頁比對參考版本的 Next.js 站和「Go＋靜態檔」：狀態碼、Location、所有標頭與畫面的 HTML。
//
// 兩邊使用同一個測試資料庫與同一個登入。先執行 node tools/node-reference.mjs --build 與 npm run build，
// 再用 Node 24 執行
//   node server/testdata/pages/compare.mjs
// 加上 --verbose 會列出每一個請求。有預期以外的差異時結束代碼是 1。
import { spawn, spawnSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { existsSync, mkdtempSync, readdirSync, readFileSync, rmSync } from 'node:fs';
import http from 'node:http';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { gunzipSync } from 'node:zlib';
import { referenceDir, repository as ROOT } from '../reference.mjs';

const NODE = referenceDir();
const WEB = path.resolve(process.env.WEB_DIR || path.join(ROOT, 'web-dist'));
const VERBOSE = process.argv.includes('--verbose');
const NODE_PORT = 3977, GO_PORT = 3978;
for (const [need, how] of [[path.join(NODE, 'build/BUILD_ID'), 'node tools/node-reference.mjs --build'], [path.join(WEB, 'index.html'), 'npm run build']]) {
  if (!existsSync(need)) { console.error(`找不到 ${need}，請先執行 ${how}`); process.exit(2); }
}

// ── 預期的差異。每一項都要有理由，其他差異一律算錯。──────────────────────
const IGNORED_HEADERS = {
  date: '時間', connection: '連線管理', 'keep-alive': '連線管理', 'transfer-encoding': '傳輸方式', 'content-length': '兩次建置的內容長度不同',
  'x-powered-by': 'Next.js 的識別', 'x-nextjs-cache': 'Next.js 內部', 'x-nextjs-prerender': 'Next.js 內部', 'x-nextjs-stale-time': 'Next.js 內部',
  link: '字型預先載入，HTML 裡有同樣的 <link rel="preload">',
};
// 只比對有沒有，內容本來就不同。
const PRESENCE_ONLY = new Set(['etag', 'last-modified']);

const root = mkdtempSync(path.join(tmpdir(), 'pages-'));
const secret = randomBytes(32).toString('hex');
const base = new URL(process.env.TEST_DATABASE_URL);
const { default: pg } = await import('pg');
const dbName = `pages_${randomBytes(5).toString('hex')}_test`;
const admin = new pg.Client({ connectionString: base.href });
await admin.connect();
await admin.query(`CREATE DATABASE ${dbName}`);
const own = new URL(base); own.pathname = `/${dbName}`;
Object.assign(process.env, {
  DATABASE_URL: own.href, JWT_SECRET: secret, API_TOKEN_ENCRYPTION_KEY: '0'.repeat(64), ENV_PATH: path.join(root, '.env'),
  NODE_ENV: 'production', APP_URL: 'https://asset.example', HOSTNAME: '127.0.0.1',
});
delete process.env.LEGACY_URL;

const children = [];
async function cleanup() {
  for (const child of children) child.kill('SIGKILL');
  await admin.query(`DROP DATABASE IF EXISTS ${dbName} WITH (FORCE)`).catch(() => {});
  await admin.end().catch(() => {});
  rmSync(root, { recursive: true, force: true });
}

const text = (res, body) => (res.headers['content-encoding'] === 'gzip' && body.length > 0 ? gunzipSync(body) : body).toString();
const agent = new http.Agent({ keepAlive: true, maxSockets: 8 });
function ask(port, method, target, headers = {}) {
  return new Promise((resolve, reject) => {
    const req = http.request({ host: '127.0.0.1', port, method, path: target, agent, headers }, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, body: text(res, Buffer.concat(chunks)) }));
      res.on('error', reject);
    });
    req.setTimeout(20_000, () => req.destroy(new Error(`${target} 逾時`)));
    req.on('error', reject);
    req.end();
  });
}

async function start(name, port, command, args, env) {
  const child = spawn(command, args, { cwd: name === 'Go' ? ROOT : NODE, env: { ...process.env, PORT: String(port), ...env }, stdio: ['ignore', 'pipe', 'pipe'] });
  children.push(child);
  let log = '';
  child.stdout.on('data', (d) => { log += d; });
  child.stderr.on('data', (d) => { log += d; });
  for (let i = 0; i < 300; i += 1) {
    if (child.exitCode !== null) break;
    const res = await ask(port, 'GET', '/api/health').catch(() => null);
    if (res?.status === 200) return;
    await new Promise((r) => setTimeout(r, 100));
  }
  throw new Error(`${name} 沒有啟動：\n${log.slice(-3000)}`);
}

// ── 畫面 ───────────────────────────────────────────────────────────────
const decode = (s) => s.replace(/&#x27;|&#39;/g, "'").replace(/&quot;|&#34;/g, '"').replace(/&#43;/g, '+').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
const unhash = (s) => s
  .replace(/_next\/static\/media\/[\w-]+(?:-s)?(?:\.p)?\./g, '_next/static/media/HASH.')
  .replace(/_next\/static\/css\/[\w-]+\.css/g, '_next/static/css/HASH.css')
  .replace(/__variable_[0-9a-f]+/g, '__variable_HASH');
function screen(html) {
  const body = /<body[^>]*>[\s\S]*<\/body>/.exec(html)?.[0] ?? html;
  // 通知區塊平常是空的，授權頁沒有通知，所以 Go 沒有放。
  return decode(unhash(body.replace(/<div class="[^"]*" aria-live="polite" aria-atomic="false"><\/div>/, '').replace(/\s+<\/body>/, '</body>').replace(/<script[\s\S]*?<\/script>/g, '').replace(/<!--[\s\S]*?-->/g, '').replace(/<div hidden=""><\/div>/g, '')
    .replace(/<template data-dgst=""><\/template>/g, '').replace(/_R_\w+_/g, '_R_').replace(/\s*\/>/g, '/>')));
}
function head({ body: html, headers }) {
  const preloaded = /as="?font/.test(headers.link ?? ''); // 即時產生的頁面把字型預先載入寫在 Link 標頭
  const text = /<head>([\s\S]*?)<\/head>/.exec(html)?.[1] ?? '';
  const inline = [...text.matchAll(/<script>([\s\S]*?)<\/script>/g)].map((m) => m[1]);
  const tags = [...text.replace(/<script[\s\S]*?<\/script>/g, '').matchAll(/<(?:meta|link)[^>]*>|<title>[^<]*<\/title>/g)].map((m) => unhash(m[0]))
    .filter((tag) => !/as="(script|image)"/.test(tag));
  if (preloaded) tags.push('<link rel="preload" href="/_next/static/media/HASH.woff2" as="font" crossorigin="" type="font/woff2"/>');
  return [...new Set(tags), ...inline].sort().join('\n');
}

// ── 要比對的請求 ─────────────────────────────────────────────────────────
function walk(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap((e) => (e.isDirectory() ? walk(path.join(dir, e.name)) : [path.join(dir, e.name)]));
}
const pages = walk(path.join(NODE, 'app')).filter((f) => path.basename(f) === 'page.tsx')
  .map((f) => `/${path.dirname(path.relative(path.join(NODE, 'app'), f)).split(path.sep).join('/')}`.replace(/^\/\.$/, '/'));
const publicFiles = walk(path.join(ROOT, 'public')).map((f) => `/${path.relative(path.join(ROOT, 'public'), f).split(path.sep).join('/')}`);
const invite = 'Ab'.repeat(32);

let failures = 0;
const notes = new Map();
const note = (reason, where) => notes.set(reason, [...(notes.get(reason) ?? []), where]);
let compared = 0;

function expected(field, node, go, c) {
  if (c.path === '/favicon.ico' && field !== 'cache-control' && field !== 'content-type') return 'favicon.ico 和其他圖示用同一種方式送出，多了 ETag 與 Range，不再壓縮';
  if (field === 'vary') {
    const rest = (node ?? '').split(/,\s*/).filter((v) => v && !/^(rsc|next-router)/i.test(v)).join(', ');
    if (rest.toLowerCase() === (go ?? '').toLowerCase()) return 'Vary 少了 Next.js 的 rsc、next-router-*：資料檔現在有自己的網址';
  }
  if (field === 'cache-control' && /line/.test(c.path)) return '已停用的 LINE 回呼是一般的 404，不再另外快取';
  if (field === 'vary' && c.path.startsWith('/api/') && !c.missing) return 'API 的短回應不壓縮，不送 Vary（已在 API 比對時確認）';
  if (field === 'cache-control' && c.missing && /%6/.test(c.path)) return '編碼過的寫法是一般的 404，不再另外快取';
  if (c.path === '/404' || c.path === '/_not-found') return '框架內部的 404 網址，和其他找不到的網址一樣處理';
  if (c.redirected && ['content-type', 'content-encoding', 'etag', 'vary'].includes(field)) return '轉址沒有本文，也就沒有本文相關的標頭';
  if (c.missing && ['etag', 'vary'].includes(field)) return '404 頁禁止儲存，ETag 沒有作用';
  if (c.method !== 'GET' && c.method !== 'HEAD') return '不支援的方法一律回 405；Next.js 依頁面種類回 200、400、405 或 500';
  if (field === 'etag' && /no-store/.test(c.cache ?? '')) return '禁止儲存的內容不送 ETag';
  if (field === 'accept-ranges' && c.unmodified) return '304 沒有本文';
  return '';
}

async function compare(c) {
  const ip = `10.${[0, 0, 0].map(() => Math.floor(Math.random() * 250) + 1).join('.')}`;
  const headers = { 'x-forwarded-for': ip, 'accept-encoding': 'gzip;q=0', ...(c.cookie ? { cookie: `authToken=${c.cookie}` } : {}), ...c.headers };
  const [node, go] = await Promise.all([ask(NODE_PORT, c.method, c.path, headers), ask(GO_PORT, c.method, c.goPath ?? c.path, headers)]);
  compared += 1;
  const label = `${c.method} ${c.path.slice(0, 90)} [${c.state}]${c.headers ? ` ${JSON.stringify(c.headers)}` : ''}`;
  if (VERBOSE) console.log(`${label} → ${node.status}/${go.status} ${node.headers.location ?? ''} ${node.headers['cache-control'] ?? ''}`);
  const context = { ...c, redirected: node.status >= 300 && node.status < 400 && node.status !== 304, missing: node.status === 404, unmodified: node.status === 304, cache: go.headers['cache-control'] };
  const names = new Set([...Object.keys(node.headers), ...Object.keys(go.headers)]);
  const rows = [['status', node.status, go.status]];
  for (const name of names) {
    if (name in IGNORED_HEADERS) continue;
    const [a, b] = [node.headers[name], go.headers[name]];
    rows.push([name, PRESENCE_ONLY.has(name) ? a && '有' : a, PRESENCE_ONLY.has(name) ? b && '有' : b]);
  }
  for (const [field, a, b] of rows) {
    if (a === b) continue;
    const reason = expected(field, a, b, context);
    if (reason) { note(reason, `${label} ${field}`); continue; }
    failures += 1;
    console.log(`✗ ${label}\n    ${field}\n      Node: ${a}\n      Go:   ${b}`);
  }
  if (c.method === 'GET' && node.status === go.status && node.status === 200 && /text\/html/.test(node.headers['content-type'] ?? '')) {
    if (head(node) !== head(go)) {
      failures += 1;
      const [a, b] = [head(node).split('\n'), head(go).split('\n')];
      console.log(`✗ ${label} 的 <head> 不同\n    只在 Node：${a.filter((x) => !b.includes(x)).join('\n      ')}\n    只在 Go：${b.filter((x) => !a.includes(x)).join('\n      ')}`);
    }
    const [a, b] = [screen(node.body), screen(go.body)];
    if (a !== b) {
      let i = 0; while (a[i] === b[i]) i += 1;
      const at = `      Node: …${a.slice(Math.max(0, i - 60), i + 140)}\n      Go:   …${b.slice(Math.max(0, i - 60), i + 140)}`;
      if (c.clientRendered) note('第一次送出的 HTML 是載入中的畫面，內容由瀏覽器接著畫出（讀取網址參數的頁面）', label);
      else { failures += 1; console.log(`✗ ${label} 的畫面不同\n${at}`); }
    }
  }
  return { node, go };
}

async function pool(list, size, run) {
  const queue = [...list];
  await Promise.all(Array.from({ length: size }, async () => { while (queue.length) await run(queue.shift()); }));
}

try {
  const binary = path.join(root, 'assetpilot');
  const built = spawnSync('go', ['build', '-o', binary, './cmd/assetpilot'], { cwd: path.join(ROOT, 'server'), stdio: 'inherit' });
  if (built.status !== 0) throw new Error('Go 編譯失敗');
  // Node 先啟動並建立資料表，Go 再接上同一個資料庫。
  await start('Next.js', NODE_PORT, process.execPath, ['node_modules/next/dist/bin/next', 'start', '-p', String(NODE_PORT)], {});
  await start('Go', GO_PORT, binary, [], { WEB_DIR: WEB });
  const created = spawnSync('go', ['run', './cmd/testkit', 'create-user', '-display-name', '王 <小明>'], {
    cwd: path.join(ROOT, 'server'), encoding: 'utf8', env: { ...process.env, TEST_DATABASE_URL: own.href },
  });
  if (created.status !== 0) throw new Error(created.stderr);
  const user = JSON.parse(created.stdout);
  const seed = new pg.Client({ connectionString: own.href });
  await seed.connect();
  await seed.query(`INSERT INTO mcp_oauth_clients (client_id, client_name, redirect_uris, client_id_issued_at, created_at) VALUES
    ('web', 'AI "工具" & <b>', '["https://client.example:8443/callback?x=1"]', 1, 1), ('local', '本機工具', '["http://127.0.0.1/callback"]', 1, 1)`);
  await seed.end();

  const states = [['沒有登入', ''], ['無效的登入', 'bad.token.x'], ['已登入', user.token]];
  const cases = [];
  const add = (method, target, state, cookie, more) => cases.push({ method, path: target, state, cookie, ...more });
  const readsQuery = new Set(['/dashboard', '/finance/reports', '/finance/transactions', '/settings/ledgers', '/stocks/performance', '/stocks/dividends', '/stocks/portfolio', '/stocks/realized', '/stocks/transactions']);
  for (const [state, cookie] of states) {
    for (const page of pages) {
      add('GET', page, state, cookie, { clientRendered: readsQuery.has(page) });
      add('HEAD', page, state, cookie);
    }
    for (const target of ['/accounts?a=1', '/settings/ledgers?invite=' + invite, '/settings/ledgers?invite=https://evil.example', '/settings/ledgers?invite=' + invite + '&returnTo=//evil.example',
      '/dashboard?returnTo=https://evil.example', '/login?returnTo=%2Fsettings%2Fledgers', '/nope', '/404', '/_not-found', '/index', '/index.html', '/finance', '/finance/goals.html', '/dashboard.html',
      '/Login', '/%6Cogin', '/finance/%67oals', '/login/', '//login', '/finance//goals', '/x/../login', '/x/%2e%2e/login', '/..%2f..%2fetc%2fpasswd', '/_next/static/nope.js', '/api/nope', '/icons/nope.png', '/fonts', '/.well-known/nope']) {
      add('GET', target, state, cookie, { clientRendered: /^\/(settings\/ledgers|dashboard)/.test(target) });
    }
  }
  for (const file of [...publicFiles, '/favicon.ico']) {
    add('GET', file, '沒有登入', ''); add('HEAD', file, '沒有登入', '');
    add('GET', file, '沒有登入', '', { headers: { range: 'bytes=0-9' } });
    add('GET', file, '沒有登入', '', { headers: { 'accept-encoding': 'gzip' } });
  }
  for (const method of ['POST', 'PUT', 'DELETE', 'OPTIONS']) for (const page of ['/login', '/dashboard', '/nope', '/favicon.svg']) add(method, page, '已登入', user.token);
  for (const [state, cookie] of states) for (const page of ['/login', '/dashboard', '/privacy', '/']) add('GET', page, state, cookie, { headers: { 'accept-encoding': 'gzip' }, clientRendered: page === '/dashboard' });

  const consent = (change = {}) => `/oauth/authorize?${new URLSearchParams({
    client_id: 'web', response_type: 'code', redirect_uri: 'https://client.example:8443/callback?x=1', code_challenge: 'a'.repeat(43), code_challenge_method: 'S256',
    scope: 'mcp:read', resource: 'https://asset.example/api/mcp', state: '狀態 <&"+1', ...change })}`;
  for (const [state, cookie] of states) {
    for (const target of [consent(), consent({ client_id: 'local', redirect_uri: 'http://127.0.0.1:4321/callback' }), consent({ client_id: 'nobody' }), consent({ client_id: 'http://x/' }),
      consent({ client_id: '' }), consent({ redirect_uri: 'https://evil.example/' }), consent({ redirect_uri: '' }), consent({ redirect_uri: 'javascript:alert(1)' }), consent({ response_type: 'token' }),
      consent({ scope: 'admin' }), consent({ code_challenge: 'x' }), consent({ code_challenge_method: 'plain' }), consent({ resource: 'https://evil.example/' }), consent({ response_type: 'token', state: '' }),
      '/oauth/authorize', '/oauth/authorize?state=a&state=b&empty=', `${consent()}&redirect_uri=https%3A%2F%2Fevil.example`, `/oauth/authorize?redirect_uri=https%3A%2F%2Fevil.example&${consent().split('?')[1]}`, `${consent()}&extra=%zz;b`]) {
      add('GET', target, state, cookie);
    }
  }
  await pool(cases, 6, compare);

  // 建置產物的檔名兩邊不同，各自從登入頁找出來再比對。
  const [nodeLogin, goLogin] = await Promise.all([ask(NODE_PORT, 'GET', '/login'), ask(GO_PORT, 'GET', '/login')]);
  for (const pattern of [/\/_next\/static\/css\/[\w-]+\.css/, /\/_next\/static\/chunks\/main-app-[\w-]+\.js/, /\/_next\/static\/media\/[\w.-]+\.woff2/]) {
    const [a, b] = [pattern.exec(nodeLogin.body)[0], pattern.exec(goLogin.body)[0]];
    for (const headers of [undefined, { 'accept-encoding': 'gzip' }, { range: 'bytes=0-9' }, { range: 'bytes=99999999-' }]) {
      if (headers?.range) { // 內容長度不同，Content-Range 的總長度也不同
        const [x, y] = await Promise.all([ask(NODE_PORT, 'GET', a, headers), ask(GO_PORT, 'GET', b, headers)]);
        compared += 1;
        if (x.status === 500 && y.status === 416) { note('超出範圍的 Range 回 416；Next.js 回 500', a); continue; }
        if (x.status !== y.status) { failures += 1; console.log(`✗ ${a} ${headers.range} Node ${x.status}，Go ${y.status}`); }
        continue;
      }
      await compare({ method: 'GET', path: a, goPath: b, state: '沒有登入', cookie: '', headers });
    }
  }
  for (const target of ['/login', '/favicon.svg', '/sw.js']) {
    const tags = await Promise.all([ask(NODE_PORT, 'GET', target), ask(GO_PORT, 'GET', target)]);
    const [x, y] = await Promise.all([ask(NODE_PORT, 'GET', target, { 'if-none-match': tags[0].headers.etag }), ask(GO_PORT, 'GET', target, { 'if-none-match': tags[1].headers.etag })]);
    compared += 1;
    if (x.status !== 304 || y.status !== 304) { failures += 1; console.log(`✗ ${target} If-None-Match：Node ${x.status}，Go ${y.status}`); }
  }

  console.log(`\n比對 ${compared} 個請求（${pages.length} 個頁面、${publicFiles.length} 個公開檔案），預期以外的差異 ${failures} 項`);
  for (const [reason, where] of notes) console.log(`- 預期的差異：${reason}（${where.length} 處，例如 ${where[0]}）`);
} finally {
  await cleanup();
}
process.exit(failures > 0 ? 1 : 0);
