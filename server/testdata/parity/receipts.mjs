import { createHash } from 'node:crypto';

const fingerprint = (value) => createHash('sha256').update(value).digest('hex');

// A stored token hash must match a specific HTTP response or invitation.
// Verify public prefixes and the paired Passkey public key separately. Keep
// the other columns, including owner, revocation and expiry, for comparison.
const fields = [
  ['ledger_invitations', 'invitation', 'token_hash'],
  ['api_tokens', 'api', 'token_hash', 'token_prefix'],
  ['mcp_credentials', 'mcp', 'token_hash'],
  ['webhook_subscriptions', 'webhook', 'secret_encrypted', 'secret_prefix'],
  ['mcp_oauth_clients', 'oauth-client', 'client_secret_hash'],
  ['mcp_oauth_authorization_codes', 'oauth-code', 'code_hash'],
  ['mcp_oauth_tokens', 'oauth-access', 'token_hash'],
  ['notification_capture_grants', 'notice', 'token_hash'],
  ['login_sessions', 'session', 'token_hash'],
  ['account_recovery_sessions', 'recovery-session', 'token_hash'],
  ['account_recovery_codes', 'recovery-code', 'code_hash'],
  ['passkey_credentials', 'passkey', 'credential_id', 'public_key'],
];

export function bindReceipts(tables, seed, receipts, decrypt) {
  const used = new Set();
  const errors = [];
  for (const [name, kind, field, extra] of fields) {
    const table = tables.get('public.' + name);
    if (!table) continue;
    const keys = table.columns.filter((c) => c.key_order !== null).map((c) => c.column_name);
    const original = seed.get('public.' + name)?.rows ?? [];
    for (const row of table.rows) {
      if (original.some((r) => keys.length && keys.every((key) => r[key] === row[key]) &&
          r[field] === row[field] && (!extra || r[extra] === row[extra]))) continue;
      try {
        let digest = row[field];
        if (kind === 'webhook') digest = fingerprint(decrypt(row[field]));
        if (kind === 'passkey') digest = fingerprint(row[field]);
        const index = receipts.findIndex((r) => r.kind === kind && r.digest === digest);
        if (index < 0 || used.has(index) || (extra && receipts[index].extra !== fingerprint(row[extra]))) {
          throw new Error('Unmatched receipt');
        }
        used.add(index);
        row[field] = { kind, index, field };
        if (extra) row[extra] = { kind, index, field: extra };
      } catch {
        errors.push(name + ': unverified ' + field);
      }
    }
  }
  return errors;
}
