// 由 internal/backup 的測試呼叫，在拋棄式測試庫用現行 Node 程式匯出或還原加密備份。
// 用法：backup-roundtrip.mjs export|import 檔案。密語從 BACKUP_PASSPHRASE 讀取。
import { readFileSync, writeFileSync } from 'node:fs';
import { decryptBackupArchive } from '../../lib/backupArchive.ts';
import { createEncryptedDatabaseBackup, withDatabaseRestoreLock } from '../../lib/databaseBackups.ts';
import { getDB, initDB } from '../../lib/db.ts';
import { restorePostgresBackupSql } from '../../lib/postgresBackup.ts';

const [action, file] = process.argv.slice(2);
if (!/_(test|e2e)$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能連到測試資料庫');
await initDB();
if (action === 'export') {
  writeFileSync(file, await createEncryptedDatabaseBackup(process.env.BACKUP_PASSPHRASE), { mode: 0o600 });
} else {
  const sql = await decryptBackupArchive(readFileSync(file), process.env.BACKUP_PASSPHRASE);
  await withDatabaseRestoreLock(() => restorePostgresBackupSql(sql));
}
await getDB().close();
