// 由 internal/userdata 的測試呼叫，在拋棄式測試庫用現行 Node 程式匯出、還原資料包或刪除帳號。
// 標準輸入是 { now, steps: [{ action, userId, ledgerId, file }] }，最後一行輸出每一步的結果。
import { readFile, writeFile } from 'node:fs/promises';
import { text } from 'node:stream/consumers';

if (!/_(test|e2e)$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能連到測試資料庫');
const { now, steps } = JSON.parse(await text(process.stdin));
// ZIP 和 manifest 都含有時間，固定之後才能逐位元組比對。
const RealDate = Date;
globalThis.Date = class extends RealDate {
  constructor(...args) { super(...(args.length ? args : [now])); }
  static now() { return now; }
};
const { initDB } = await import('../../lib/db.ts');
const { BundleError, exportUserBundle, restoreUserBundle } = await import('../../lib/userDataBundle.ts');
const { deleteUserCompletely } = await import('../../lib/userDeletion.ts');

const actions = {
  async export({ userId, ledgerId, file }) {
    const { buffer, ...rest } = await exportUserBundle(userId, ledgerId);
    await writeFile(file, buffer);
    return rest;
  },
  async restore({ userId, ledgerId, file }) { return restoreUserBundle(userId, await readFile(file), ledgerId); },
  async delete({ userId }) { await deleteUserCompletely(userId); return {}; },
};
await initDB();
const results = [];
for (const step of steps) {
  try {
    results.push(await actions[step.action](step));
  } catch (error) {
    results.push({ error: error.message, known: error instanceof BundleError });
  }
}
process.stdout.write('\n' + JSON.stringify(results) + '\n', () => process.exit(0));
