// 用現行 Node 的統計信程式讀取測試資料庫，讓 internal/statsreport 核對查詢結果。
// 從標準輸入讀取要產生的信，結果寫到第一個參數指定的檔案。只能連到測試建立的拋棄式資料庫。
import { readFileSync, writeFileSync } from 'node:fs';

const { now, letters } = JSON.parse(readFileSync(0, 'utf8'));
if (!/^\/ap_[0-9a-f]+_test$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只接受測試專用的資料庫');

const { initDB, getDB } = await import('../../lib/db.ts');
await initDB();
const { buildUserStatsReport, renderStatsEmailHtml } = await import('../../lib/statsEmailReport.ts');
Date.now = () => now;
const out = letters.map(({ owner, freq, timezone }) => {
  const stats = buildUserStatsReport(owner, freq, timezone);
  return { subject: stats.subject, html: renderStatsEmailHtml('王小明', 'a@example.test', stats) };
});
writeFileSync(process.argv[2], JSON.stringify(out));
getDB().close();
