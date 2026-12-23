// 僅從標準輸入讀取 Go 產生的合成測資。不要輸出金鑰、密文或明文。
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { unwrapPurposeKey } from '../../lib/keyringCore.ts';
import { unwrapDek, decryptWithDek } from '../../lib/photoCryptoCore.ts';
import { decryptBackupArchive } from '../../lib/backupArchive.ts';

const { record, dek, photo, archive } = JSON.parse(readFileSync(0, 'utf8'));
const sample = (i) => createHash('sha256').update('fixture-' + i).digest();
const root = sample('root');
const purposeKey = unwrapPurposeKey(record, root, 'photo', 'k_fixture_1');
if (!purposeKey.equals(sample(1))) throw new Error('用途金鑰不符');
const photoKey = unwrapDek(root, dek.wrapped, dek.iv, dek.tag);
if (!photoKey.equals(sample(1))) throw new Error('照片金鑰不符');
const raw = decryptWithDek(photoKey, Buffer.from(photo, 'base64'));
if (!raw.equals(Buffer.from([255, 0, 128, 1]))) throw new Error('照片內容不符');
const sql = await decryptBackupArchive(Buffer.from(archive, 'base64'), 'synthetic-backup-roundtrip-only');
if (sql !== '測試\0🙂') throw new Error('備份內容不符');
