// 由 internal/backup 的測試呼叫，用現行 Node 程式讀寫搬遷包。內容都是合成資料，不連資料庫。
// 用法：migration-roundtrip.mjs pack|unpack 搬遷包 內容.json。金鑰從 MIGRATION_KEY 讀取。
import { readFileSync, writeFileSync } from 'node:fs';
import { buildMigrationPayload, packMigrationArchive, parseMigrationKey, unpackMigrationArchive } from '../../lib/migrationArchive.ts';

const [action, archive, content] = process.argv.slice(2);
const key = parseMigrationKey(process.env.MIGRATION_KEY);
if (action === 'pack') {
  const { sql, secrets } = JSON.parse(readFileSync(content, 'utf8'));
  writeFileSync(archive, packMigrationArchive(buildMigrationPayload(sql, secrets), key));
} else {
  writeFileSync(content, JSON.stringify(unpackMigrationArchive(readFileSync(archive), key)));
}
