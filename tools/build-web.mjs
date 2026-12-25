// npm run build:web [-- --out <資料夾>]
// 把網頁匯出成靜態檔，由 Go 直接送出，正式環境不需要 Node。預設輸出到 web-dist。
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { cpSync, existsSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import path from 'node:path';

const ROOT = path.resolve(import.meta.dirname, '..');
const EXPORTED = path.join(ROOT, 'web-dist'); // next.config.ts 的 distDir
// Go 產生的頁面（授權頁、錯誤頁）也用同一份 CSS，app/globals.css 讓 Tailwind 讀到它們的 class。
const GO_PAGES = 'server/internal/web/pages';

function fail(message) {
  console.error(`[build:web] ${message}`);
  process.exit(1);
}

function outputDir() {
  const at = process.argv.indexOf('--out');
  if (at < 0) return EXPORTED;
  if (!process.argv[at + 1]) fail('--out 後面要接資料夾');
  const out = path.resolve(ROOT, process.argv[at + 1]);
  if (out === ROOT || ROOT.startsWith(out + path.sep)) fail(`不能輸出到 ${out}`);
  if (existsSync(out) && readdirSync(out).length > 0 && !existsSync(path.join(out, 'shell.html'))) {
    fail(`${out} 裡面有別的檔案，不覆蓋`);
  }
  return out;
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

// 離線快取的名稱跟著內容變，使用者的裝置才會清掉上一版的檔案，不會越積越多。
function stampServiceWorker(dir) {
  const { version } = JSON.parse(readFileSync(path.join(ROOT, 'package.json'), 'utf8'));
  const names = readdirSync(path.join(dir, '_next', 'static'), { recursive: true }).map(String).sort().join();
  const file = path.join(dir, 'sw.js'), code = readFileSync(file, 'utf8');
  const stamped = code.replace("const VERSION = 'dev';", `const VERSION = '${version}-${createHash('sha256').update(names).digest('hex').slice(0, 8)}';`);
  if (stamped === code) fail('sw.js 找不到要填入版本的地方');
  writeFileSync(file, stamped);
}

const out = outputDir();
if (!existsSync(path.join(ROOT, GO_PAGES))) fail(`找不到 ${GO_PAGES}，授權頁會缺少樣式`);
rmSync(EXPORTED, { recursive: true, force: true });
const next = path.join(ROOT, 'node_modules', 'next', 'dist', 'bin', 'next');
const { status } = spawnSync(process.execPath, [next, 'build', '--webpack'], {
  cwd: ROOT, stdio: 'inherit', env: { ...process.env, NODE_ENV: 'production' },
});
if (status !== 0) fail('next build 失敗');
if (!existsSync(path.join(EXPORTED, 'index.html'))) fail('匯出後沒有 index.html');
writeShell(EXPORTED);
stampServiceWorker(EXPORTED);

const files = readdirSync(EXPORTED, { recursive: true }).filter((name) => statSync(path.join(EXPORTED, name)).isFile());
const map = files.find((name) => name.endsWith('.map'));
if (map) fail(`匯出的資料夾含有 source map：${map}`);
const bytes = files.reduce((sum, name) => sum + statSync(path.join(EXPORTED, name)).size, 0);
if (out !== EXPORTED) {
  rmSync(out, { recursive: true, force: true });
  cpSync(EXPORTED, out, { recursive: true });
}
console.log(`[build:web] ${out}：${files.length} 個檔案，${(bytes / 1024 / 1024).toFixed(2)} MB`);
