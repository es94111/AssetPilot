import { mkdir } from 'node:fs/promises';
import path from 'node:path';
import { Client } from 'pg';

const directory = process.argv[2];
const connectionString = process.env.SMOKE_DATABASE_URL;
if (!directory || !connectionString) throw new Error('A smoke-test directory and database URL are required');

const data = path.join(directory, 'fixture-data');
await mkdir(data, { recursive: true, mode: 0o700 });
process.env.ENV_PATH = path.join(data, '.env');
process.env.ASSETPILOT_RESTIC_DATA_DIR = data;
process.env.SSL_PATH = path.join(data, 'SSL');

const { captureResticBackup } = await import('../../lib/resticBackupCapture.ts');
const client = new Client({ connectionString });
await client.connect();
try {
  await captureResticBackup(client, connectionString, directory, 'container-smoke', AbortSignal.timeout(45_000));
} finally {
  await client.end();
}
