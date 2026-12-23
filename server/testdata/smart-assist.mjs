// 由 internal/smartassist 的測試呼叫，在拋棄式測試庫用現行 Node 程式算出每個人的建議。
import { initDB } from '../../lib/db.ts';
import { getCategorySuggestions, getRecurringSuggestions } from '../../lib/smartAssist.ts';
import { __setNowMs } from '../../lib/userTime.ts';

const [now, note, ...owners] = process.argv.slice(2);
if (!/_(test|e2e)$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能連到測試資料庫');
await initDB();
__setNowMs(Number(now));
const out = owners.map((userId) => ({
  recurring: getRecurringSuggestions({ userId, userTimezone: 'America/Los_Angeles' }).suggestions,
  categories: getCategorySuggestions({ userId, userTimezone: 'America/Los_Angeles', note, type: 'expense' }).suggestions,
}));
process.stdout.write('\n' + JSON.stringify(out) + '\n', () => process.exit(0));
