import { createHmac } from 'node:crypto';
import { decryptSecret, encryptSecret } from './apiTokenCore';
import { getDB, queryOne, readPostgresSnapshot } from './db';
import { InvoiceError, type InvoiceAllocationMethod } from './invoiceCore';
import { getInvoiceAllocationMethod, importInvoices, setInvoiceAllocationMethod, writeInvoices } from './invoiceStore';
import { fetchInvosInvoices, verifyInvosToken } from './invosProvider';
import { uid } from './userDefaults';

const syncing = new Set<string>();

function encryptionKey(userId: string): string | null {
  const raw = (process.env.INVOS_CONNECTION_ENCRYPTION_KEY ?? '').trim();
  const key = Buffer.from(raw, 'base64');
  if (key.length !== 32 || key.toString('base64') !== raw) return null;
  return createHmac('sha256', key).update('assetpilot:invos-connection:v1:' + userId).digest('hex');
}

function requireEncryptionKey(userId: string): string {
  const key = encryptionKey(userId);
  if (!key) throw new InvoiceError('請由管理員設定發票存摺連線的加密金鑰', 503, 'InvoiceIntegrationNotConfigured');
  return key;
}

export function getInvoiceSettings(userId: string) {
  return readPostgresSnapshot(() => {
    const key = encryptionKey(userId);
    const connection = queryOne('SELECT token_ciphertext FROM invos_connections WHERE user_id = ?', [userId]);
    let connected = false;
    if (key && connection) {
      try {
        connected = Boolean(decryptSecret(String(connection.token_ciphertext), key));
      } catch {
        // A restored connection needs to be re-entered when its encryption key changes.
      }
    }
    return { configured: key !== null, connected, allocationMethod: getInvoiceAllocationMethod(userId) };
  });
}

export async function saveInvoiceSettings(userId: string, method: InvoiceAllocationMethod, token?: string) {
  let replacement: { ciphertext: string; previousRevision: string | number | null | undefined } | undefined;
  if (token !== undefined) {
    const key = requireEncryptionKey(userId);
    if (!/^inv_[A-Za-z0-9_-]{1,512}$/.test(token)) {
      throw new InvoiceError('請輸入發票存摺 App 的唯讀金鑰');
    }
    const previousRevision = queryOne('SELECT revision FROM invos_connections WHERE user_id = ?', [userId])?.revision;
    await verifyInvosToken(token);
    replacement = { ciphertext: encryptSecret(token, key), previousRevision };
  }
  writeInvoices(userId, () => {
    setInvoiceAllocationMethod(userId, method);
    if (replacement) {
      const current = queryOne('SELECT revision FROM invos_connections WHERE user_id = ?', [userId])?.revision;
      if (current !== replacement.previousRevision) {
        throw new InvoiceError('發票存摺連線已變更，請重新設定', 409, 'InvoiceConnectionChanged');
      }
      getDB().run(`
        INSERT INTO invos_connections (user_id, token_ciphertext, revision) VALUES (?, ?, ?)
        ON CONFLICT (user_id) DO UPDATE SET token_ciphertext = EXCLUDED.token_ciphertext, revision = EXCLUDED.revision
      `, [userId, replacement.ciphertext, uid()]);
    }
  });
  return getInvoiceSettings(userId);
}

export function disconnectInvoiceProvider(userId: string) {
  writeInvoices(userId, () => getDB().run('DELETE FROM invos_connections WHERE user_id = ?', [userId]));
  return getInvoiceSettings(userId);
}

export async function syncInvoices(userId: string, period?: string) {
  if (syncing.has(userId)) throw new InvoiceError('發票正在同步，請稍後再試', 409, 'InvoiceSyncInProgress');
  const key = requireEncryptionKey(userId);
  const connection = queryOne('SELECT token_ciphertext, revision FROM invos_connections WHERE user_id = ?', [userId]);
  if (!connection) throw new InvoiceError('請先在發票頁設定發票存摺金鑰', 409, 'InvoiceConnectionRequired');

  syncing.add(userId);
  try {
    let token: string;
    try {
      token = decryptSecret(String(connection.token_ciphertext), key);
    } catch {
      throw new InvoiceError('發票存摺金鑰需要重新設定', 409, 'InvoiceConnectionRequired');
    }
    const batch = await fetchInvosInvoices(token, period);
    return writeInvoices(userId, () => {
      const current = queryOne('SELECT revision FROM invos_connections WHERE user_id = ?', [userId]);
      if (current?.revision !== connection.revision) {
        throw new InvoiceError('發票存摺連線已變更，請重新同步', 409, 'InvoiceConnectionChanged');
      }
      return importInvoices(userId, batch.period, batch.invoices);
    });
  } finally {
    syncing.delete(userId);
  }
}
