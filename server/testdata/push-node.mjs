// 由 internal/push 的測試呼叫，在同一個拋棄式測試庫執行現行 Node 程式。
//   scan <毫秒> <使用者 ...>     列出 scanPushEvents 偵測到的事件鍵
//   dispatch <使用者> <事件 JSON> 用替身發送一則通知，回傳 dispatchPushEvent 的狀態
//   lease <名稱>                取得掃描租約，等標準輸入關閉後才釋放
import { once } from 'node:events';
import { PostgresCompatDatabase } from '../../lib/postgresRuntime.ts';

if (!/_(test|e2e)$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能連到測試資料庫');
globalThis.__assetPilotDb = new PostgresCompatDatabase();
const events = await import('../../lib/webPushEvents.ts');
const { __setPushTransportForTests, dispatchPushEvent } = await import('../../lib/webPush.ts');
const { eventKeyOf } = await import('../../lib/webPushCore.ts');

const [action, first, ...rest] = process.argv.slice(2);
const print = (value) => new Promise((resolve) => process.stdout.write('\n' + JSON.stringify(value) + '\n', resolve));
if (action === 'scan') {
  await print(rest.map((user) => {
    const [id, zone] = user.split('|');
    return events.scanPushEvents(id, zone, Number(first)).events.map((event) => `${event.category} ${eventKeyOf(event)}`).sort();
  }));
} else if (action === 'dispatch') {
  let sent = 0;
  __setPushTransportForTests(async () => { sent += 1; });
  await print({ status: (await dispatchPushEvent(first, JSON.parse(rest[0]))).status, sent });
} else {
  await print(events.acquirePushSchedulerLease(first));
  process.stdin.resume();
  await once(process.stdin, 'end');
  events.releasePushSchedulerLease(first);
}
process.exit(0);
