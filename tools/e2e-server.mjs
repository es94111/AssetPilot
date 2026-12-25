// 瀏覽器測試的伺服器：Go 送出 web-dist 的靜態網頁。由 playwright.config.ts 啟動。
import { existsSync, mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { build, root, serve } from './go-server.mjs';

const WEB_DIR = path.join(root, 'web-dist');
if (!existsSync(path.join(WEB_DIR, 'shell.html'))) throw new Error('找不到 web-dist，請先執行 npm run build');
build('assetpilot');
// 不讀也不寫專案的 .env。APP_URL 是 https 網址時才能連接 AI 工具，同意的畫面才看得到。
serve({ APP_URL: 'https://asset.e2e.test', WEB_DIR, ENV_PATH: path.join(mkdtempSync(path.join(tmpdir(), 'e2e-')), '.env'), HOSTNAME: '127.0.0.1', NODE_ENV: 'production' });
