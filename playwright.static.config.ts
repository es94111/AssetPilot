// playwright.static.config.ts — 對 Go＋靜態網頁跑同一套瀏覽器測試，過程中沒有 Node 伺服器。
// 由 tools/e2e-static.mjs 啟動 Go 之後使用，測試內容與基準圖都和 playwright.config.ts 相同。
import { defineConfig } from '@playwright/test';
import base from './playwright.config';

const { webServer: _nodeServer, ...shared } = base;

export default defineConfig(shared);
