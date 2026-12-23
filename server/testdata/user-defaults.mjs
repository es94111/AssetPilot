// 由 internal/userdefaults 的測試呼叫，在拋棄式測試庫用現行 Node 程式建立或補回預設資料。
import { initDB } from '../../lib/db.ts';
import { createDefaultsForUser, backfillDefaultsForUser } from '../../lib/userDefaults.ts';

const [action, userId] = process.argv.slice(2);
if (!/_(test|e2e)$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能連到測試資料庫');
await initDB();
const result = action === 'create' ? createDefaultsForUser(userId) : backfillDefaultsForUser(userId);
process.stdout.write('\n' + (result ?? '') + '\n', () => process.exit(0));
