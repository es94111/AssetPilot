// npm run build:web [-- --out <資料夾>]
// 把網頁匯出成靜態檔，由 Go 直接送出，正式環境不需要 Node。
//
// Next.js 的 output: 'export' 不能和 API、proxy、instrumentation 並存。
// 這裡把建置需要的檔案複製到 .next/web-src 再匯出，原始碼不動，
// npm run build 與 next start 也照舊。換掉的檔案在 tools/web-export/。
import { spawnSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, readdirSync, readFileSync, renameSync, rmSync, statSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const STAGE = path.join(ROOT, '.next', 'web-src');

const COPY = [
  'app', 'components', 'hooks', 'lib', 'shared', 'types', 'public',
  'instrumentation-client.ts', 'next.config.ts', 'package.json',
  'postcss.config.mjs', 'tailwind.config.ts', 'tsconfig.json',
];

// 由 Go 處理的網址。
const SERVER_ONLY = [
  'app/api', 'app/monitoring', 'app/.well-known', 'app/oauth',
  'app/finance/transactions/actions.ts',
  // 舊網址轉址與已停用的 LINE 回呼。
  'app/accounts', 'app/admin', 'app/budgets', 'app/categories', 'app/reports',
  'app/transactions', 'app/settings/page.tsx', 'app/stocks/page.tsx',
  'app/app/line-callback', 'app/auth/line',
];

const FORCE_DYNAMIC = /^export const dynamic = 'force-dynamic';\r?\n/m;
// Go 產生的頁面（授權頁、錯誤頁）也用同一份 CSS，建置時要讓 Tailwind 讀到它們的 class。
const GO_PAGES = 'server/internal/web/pages';

function fail(message) {
  console.error(`[build:web] ${message}`);
  process.exit(1);
}

function outputDir() {
  const at = process.argv.indexOf('--out');
  if (at >= 0 && !process.argv[at + 1]) fail('--out 後面要接資料夾');
  return path.resolve(ROOT, at >= 0 ? process.argv[at + 1] : 'web-dist');
}

function walk(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const file = path.join(dir, entry.name);
    return entry.isDirectory() ? walk(file) : [file];
  });
}

function stage() {
  rmSync(STAGE, { recursive: true, force: true });
  mkdirSync(STAGE, { recursive: true });
  for (const name of COPY) {
    const from = path.join(ROOT, name);
    if (!existsSync(from)) fail(`找不到 ${name}`);
    cpSync(from, path.join(STAGE, name), { recursive: true });
  }
  for (const name of SERVER_ONLY) {
    if (!existsSync(path.join(STAGE, name))) fail(`${name} 已經不在了，請更新 tools/build-web.mjs`);
    rmSync(path.join(STAGE, name), { recursive: true });
  }
  cpSync(path.join(ROOT, 'tools', 'web-export', 'lib'), path.join(STAGE, 'lib'), { recursive: true });

  for (const file of walk(path.join(STAGE, 'app'))) {
    if (!/\.tsx?$/.test(file)) continue;
    const source = readFileSync(file, 'utf8');
    const name = path.relative(STAGE, file);
    if (path.basename(file) === 'route.ts') fail(`${name} 是伺服器路由，不能靜態匯出`);
    if (FORCE_DYNAMIC.test(source)) writeFileSync(file, source.replace(FORCE_DYNAMIC, ''));
  }

  if (!existsSync(path.join(ROOT, GO_PAGES))) fail(`找不到 ${GO_PAGES}，授權頁會缺少樣式`);
  cpSync(path.join(ROOT, GO_PAGES), path.join(STAGE, 'go-pages'), { recursive: true });
  // Tailwind 預設掃描整個專案找 class，會把套件裡的字也算進去；這裡只留網頁會用到的來源。
  const css = path.join(STAGE, 'app', 'globals.css');
  const source = readFileSync(css, 'utf8');
  const anchor = '@import "tailwindcss";';
  if (!source.startsWith(anchor)) fail('app/globals.css 的開頭變了');
  writeFileSync(css, `@import "tailwindcss" source(none);${source.slice(anchor.length)}
@source "../{lib,shared}/**/*.{js,ts,jsx,tsx}";
@source "../go-pages/*.html";
`);
}

function build() {
  const next = path.join(ROOT, 'node_modules', 'next', 'dist', 'bin', 'next');
  const { status } = spawnSync(process.execPath, [next, 'build', '--webpack'], {
    cwd: STAGE,
    stdio: 'inherit',
    env: { ...process.env, ASSETPILOT_WEB_EXPORT: '1', NODE_ENV: 'production' },
  });
  if (status !== 0) fail('next build 失敗');
}

// Go 產生的頁面沿用網站的字型、CSS、深淺色與圖示設定。
// 拿登入頁的外框（標題和說明都是全站預設），去掉只有 React 才需要的程式。
function writeShell(dir) {
  const html = readFileSync(path.join(dir, 'login.html'), 'utf8');
  const parts = /^(<!DOCTYPE html><html[^>]*><head>)(.*?)(<\/head><body[^>]*>)/s.exec(html);
  if (!parts) fail('login.html 的格式和預期不同，無法產生 shell.html');
  const head = parts[2]
    .replace(/<script\s[^>]*src="[^"]*"[^>]*><\/script>/g, '')
    .replace(/<link rel="preload"[^>]*as="(?:script|image)"[^>]*>/g, '');
  for (const need of ['rel="stylesheet"', 'as="font"', '<title>', 'assetpilot-theme-color', 'classList.toggle']) {
    if (!head.includes(need)) fail(`shell.html 缺少 ${need}`);
  }
  if (/_next\/static\/chunks/.test(head)) fail('shell.html 不該載入 React 的程式');
  writeFileSync(path.join(dir, 'shell.html'), `${parts[1]}${head}${parts[3]}<!--content--></body></html>`);
}

const out = outputDir();
if (out === ROOT || ROOT.startsWith(out + path.sep)) fail(`不能輸出到 ${out}`);
if (existsSync(out) && readdirSync(out).length > 0 && !existsSync(path.join(out, 'shell.html'))) {
  fail(`${out} 裡面有別的檔案，不覆蓋`);
}

stage();
build();

const exported = path.join(STAGE, 'build');
if (!existsSync(path.join(exported, 'index.html'))) fail('匯出後沒有 index.html');
writeShell(exported);
const files = walk(exported);
const maps = files.filter((file) => file.endsWith('.map'));
if (maps.length > 0) fail(`匯出的資料夾含有 source map：${path.basename(maps[0])}`);

rmSync(out, { recursive: true, force: true });
mkdirSync(path.dirname(out), { recursive: true });
try {
  renameSync(exported, out);
} catch {
  cpSync(exported, out, { recursive: true }); // 不同磁碟不能直接搬
}
const bytes = files.reduce((sum, file) => sum + statSync(path.join(out, path.relative(exported, file))).size, 0);
console.log(`[build:web] ${out}：${files.length} 個檔案，${(bytes / 1024 / 1024).toFixed(2)} MB`);
