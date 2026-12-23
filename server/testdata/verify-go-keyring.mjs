// 用 Node 的金鑰環讀取或建立測試資料庫的金鑰，結果只輸出識別碼與雜湊，不輸出金鑰。
// 由 internal/keyring/interop_test.go 執行，設定從環境變數傳入，工作內容從標準輸入傳入。
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { initDB, getDB } from '../../lib/db.ts';
import {
  createFreshKeyring, getActiveKey, getKeyById, getLegacyKeys, getPendingKeyById, initializeKeyring,
} from '../../lib/keyring.ts';
import { KEYRING_PURPOSES, decryptVersionedSecret, encryptVersionedSecret, parseRootKek } from '../../lib/keyringCore.ts';
import { resolveRootKek } from '../../lib/rootKekProvider.ts';

if (!/_test$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能使用測試資料庫');
const job = JSON.parse(readFileSync(0, 'utf8'));
const show = (key) => key && { kid: key.kid, hash: createHash('sha256').update(key.key).digest('hex') };

await initDB();
await resolveRootKek();
if (job.fresh) createFreshKeyring(parseRootKek(process.env.KEYRING_ROOT_KEK));
const out = { enabled: initializeKeyring(), active: {}, legacy: {}, secrets: {} };
for (const purpose of KEYRING_PURPOSES) {
  const key = getActiveKey(purpose);
  out.active[purpose] = show(key);
  out.legacy[purpose] = getLegacyKeys(purpose).map(show);
  if (!key) continue;
  out.secrets[purpose] = encryptVersionedSecret('Node 寫入 🙂', key.key, purpose, key.kid);
  const payload = job.secrets?.[purpose];
  if (payload && decryptVersionedSecret(payload, key.key, purpose, key.kid) !== 'Go 寫入 🙂') throw new Error('內容不符');
}
if (job.previous) out.previous = show(getKeyById('jwt', job.previous));
if (job.pending) out.pending = show(getPendingKeyById('jwt', job.pending));
await getDB().close();
process.stdout.write(`\n${JSON.stringify(out)}\n`);
