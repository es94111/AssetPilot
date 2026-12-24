// npm run dev：Next.js 開發伺服器負責畫面，/api 等網址轉給 Go。
//
//   瀏覽器 → Next.js（PORT，預設 3000）──/api、/oauth…──→ Go（GO_PORT，預設 3001）→ PostgreSQL
//
// 改網頁會立刻更新。改 Go 要重新執行。設定讀專案的 .env，DATABASE_URL 要指向本機的資料庫。
// 正式環境由 Go 檢查登入並處理舊網址，這裡沒有；要驗證那些行為請用 npm run build && npm start。
import { spawn } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { build, root, serve } from './go-server.mjs';

const PORT = process.env.PORT || '3000';
const GO_PORT = process.env.GO_PORT || '3001';
const local = [`http://localhost:${PORT}`, `http://127.0.0.1:${PORT}`];

// Go 沒有網頁就不啟動。頁面由 Next.js 提供，這裡放幾個空白檔案即可。
const WEB_DIR = path.join(root, '.next', 'go', 'web');
mkdirSync(WEB_DIR, { recursive: true });
for (const name of ['index', 'login', '404', 'shell']) {
  writeFileSync(path.join(WEB_DIR, `${name}.html`), '<!DOCTYPE html><html lang="zh-TW"><head><title>AssetPilot</title></head><body><!--content--></body></html>');
}

build('assetpilot');
serve({
  WEB_DIR, PORT: GO_PORT, HOSTNAME: '127.0.0.1', NODE_ENV: 'development',
  // 請求經 Next.js 轉送，瀏覽器的來源和 Go 的位址不同。
  ALLOWED_ORIGINS: [process.env.ALLOWED_ORIGINS, ...local].filter(Boolean).join(','),
});
const next = spawn(process.execPath, [path.join(root, 'node_modules', 'next', 'dist', 'bin', 'next'), 'dev', '--webpack', '--port', PORT], {
  cwd: root, stdio: 'inherit', env: { ...process.env, NODE_ENV: 'development', GO_DEV_URL: `http://127.0.0.1:${GO_PORT}` },
});
process.on('exit', () => next.kill());
next.on('exit', (code) => process.exit(code ?? 0));
