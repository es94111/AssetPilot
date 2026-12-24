// 由 internal/adminusers 的測試呼叫，在拋棄式測試庫用現行 Node 路由依序回答查詢。
// 從標準輸入讀取網址清單，最後一行輸出每個回應的狀態碼與內容。
import { text } from 'node:stream/consumers';
import { NextRequest } from 'next/server';
import { initDB } from '../../lib/db.ts';
import { createLoginSession } from '../../lib/sessionHelpers.ts';

if (!/_(test|e2e)$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能連到測試資料庫');
const paths = JSON.parse(await text(process.stdin));
await initDB();
const { token } = createLoginSession(process.argv[2], 0, {});
const answers = [];
for (const path of paths) {
  const request = new NextRequest('http://localhost' + path, { headers: { cookie: 'authToken=' + token } });
  const { GET } = await import('../../app' + request.nextUrl.pathname + '/route.ts');
  try {
    const response = await GET(request);
    // response.text() 會去掉 CSV 開頭的 BOM，所以從位元組轉換。
    answers.push({ status: response.status, body: Buffer.from(await response.arrayBuffer()).toString('utf8') });
  } catch {
    answers.push({ status: 500, body: '' }); // Next.js 把沒有處理的錯誤轉成 500
  }
}
process.stdout.write('\n' + JSON.stringify(answers) + '\n', () => process.exit(0));
