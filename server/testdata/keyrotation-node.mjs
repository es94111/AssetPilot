// 由 internal/keyrotation 的測試呼叫，用現行 Node 程式操作同一個測試資料庫的金鑰輪替。
// 標準輸入是步驟清單，最後一行輸出每一步的結果。內容都是合成資料，不輸出金鑰。
import { readFileSync, writeFileSync } from 'node:fs';
import { getDB, initDB, queryAll, queryOne } from '../../lib/db.ts';
import { exportMigration, importMigration } from '../../lib/keyMigration.ts';
import { initializeKeyring } from '../../lib/keyring.ts';
import {
  activatePreparedRotation, getRotationProgress, prepareKeyRotation, rollbackKeyRotation, runKeyRotation,
} from '../../lib/keyringRotation.ts';
import { getKeyringRotationAdminStatus, startKeyringRotationScheduler } from '../../lib/keyringRotationScheduler.ts';
import { decryptPhoto, encryptPhoto } from '../../lib/photoCrypto.ts';
import { decryptWebhookSecret, encryptWebhookSecret } from '../../lib/webhookHelpers.ts';

if (!/_test$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能使用測試資料庫');
const steps = JSON.parse(readFileSync(0, 'utf8'));
const out = [];
const finish = () => process.stdout.write(`\n${JSON.stringify(out)}\n`);

const actions = {
  // 寫入 Webhook 密鑰與每個人的照片。
  write({ webhooks = {}, photos = {} }) {
    for (const [id, secret] of Object.entries(webhooks)) {
      getDB().run('INSERT INTO webhook_subscriptions (id, user_id, url, secret_encrypted, secret_prefix, events, active, created_at, updated_at) VALUES (?,?,?,?,?,?,1,1,1)',
        [id, 'u1', 'https://hook.example.test', encryptWebhookSecret(secret), secret.slice(0, 12), 'transaction.created']);
    }
    const files = {};
    for (const [user, text] of Object.entries(photos)) files[user] = encryptPhoto(user, Buffer.from(text)).toString('base64');
    return files;
  },
  read({ files = {} }) {
    const webhooks = {};
    for (const row of queryAll('SELECT id, secret_encrypted FROM webhook_subscriptions')) webhooks[row.id] = decryptWebhookSecret(String(row.secret_encrypted));
    const photos = {};
    for (const [user, file] of Object.entries(files)) photos[user] = decryptPhoto(user, Buffer.from(file, 'base64')).toString();
    return { webhooks, photos };
  },
  prepare: ({ purpose }) => prepareKeyRotation(purpose),
  activate: ({ id }) => activatePreparedRotation(id, true),
  rollback: ({ id }) => rollbackKeyRotation(id),
  // die：做完這麼多批就直接結束程式，像斷電一樣不做任何收尾。
  run({ id, die = Infinity }) {
    let batches = 0;
    return runKeyRotation(id, (progress) => {
      batches += 1;
      if (batches < die) return;
      out.push(progress);
      finish();
      process.exit(0);
    });
  },
  progress: ({ id }) => getRotationProgress(id),
  export({ path, key }) {
    const { archive, stats } = exportMigration(Buffer.from(key, 'base64'));
    writeFileSync(path, archive);
    return stats;
  },
  import: ({ path, key, dir }) => importMigration(readFileSync(path), Buffer.from(key, 'base64'), { backupDir: dir }),
  status: () => getKeyringRotationAdminStatus(),
  // 啟動真正的排程器，等第一輪做完。輪替每批之間只讓出一次事件迴圈。
  async tick() {
    startKeyringRotationScheduler();
    for (let i = 0; i < 300; i += 1) await new Promise((resolve) => setImmediate(resolve));
    return queryOne("SELECT status FROM keyring_rotations ORDER BY created_at DESC LIMIT 1")?.status ?? '';
  },
};

await initDB();
initializeKeyring();
for (const step of steps) out.push((await actions[step.do](step)) ?? null);
await getDB().close();
finish();
process.exit(0);
