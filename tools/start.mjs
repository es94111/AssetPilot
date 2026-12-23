// npm start：編譯 Go，送出 npm run build 匯出的網頁。設定讀專案的 .env。
import { existsSync } from 'node:fs';
import path from 'node:path';
import { build, root, serve } from './go-server.mjs';

const WEB_DIR = process.env.WEB_DIR || path.join(root, 'web-dist');
if (!existsSync(path.join(WEB_DIR, 'shell.html'))) {
  console.error(`找不到 ${WEB_DIR} 的網頁，請先執行 npm run build`);
  process.exit(1);
}
build('assetpilot');
serve({ WEB_DIR });
