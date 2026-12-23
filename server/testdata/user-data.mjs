// 由 internal/userdata 的測試呼叫，在拋棄式測試庫用現行 Node 程式匯出、還原資料包或刪除帳號。
import { readFile, writeFile } from 'node:fs/promises';
import { initDB } from '../../lib/db.ts';
import { exportUserBundle, restoreUserBundle } from '../../lib/userDataBundle.ts';
import { deleteUserCompletely } from '../../lib/userDeletion.ts';

const [action, userId, ledgerId, file] = process.argv.slice(2);
if (!/_(test|e2e)$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能連到測試資料庫');
await initDB();
let result;
if (action === 'export') {
  const { buffer, ...rest } = await exportUserBundle(userId, ledgerId);
  await writeFile(file, buffer);
  result = rest;
} else if (action === 'restore') {
  result = await restoreUserBundle(userId, await readFile(file), ledgerId);
} else if (action === 'delete') {
  result = await deleteUserCompletely(userId).then(() => 'ok', (error) => error.code || error.message);
}
process.stdout.write('\n' + JSON.stringify(result) + '\n', () => process.exit(0));
