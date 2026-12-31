import test from 'node:test';
import { createHash } from 'node:crypto';
import { bindReceipts } from './receipts.mjs';
import { invitationDigest } from './mail.mjs';
import assert from 'node:assert/strict';
import { bindIDs, differences, snapshot } from './database.mjs';
import { verifyPerformanceAudits } from './investments.mjs';

function fixture() {
  return new Map([
    ['public.audit_log', {
      schema: 'public', name: 'audit_log',
      columns: [
        { column_name: 'id', type: 'bigint', required: true, key_order: 0 },
        { column_name: 'note', type: 'text', required: false, key_order: null },
      ],
      rows: [
        { id: '9007199254740992', note: null },
        { id: '9007199254740993', note: 'private fixture value' },
      ],
    }],
    ['public.empty', { schema: 'public', name: 'empty', columns: [], rows: [] }],
  ]);
}

test('database snapshots refuse other hosts, databases and connection overrides', async () => {
  for (const url of [
    'postgres://localhost:5432/parity_a_test',
    'postgres://127.0.0.1:5432/postgres',
    'postgres://127.0.0.1/parity_b_test',
    'postgres://127.0.0.1:50000/parity_b_test?host=elsewhere',
    'https://127.0.0.1:50000/parity_a_test',
  ]) await assert.rejects(snapshot(url), /local parity test database/);
});

test('compare empty tables and schema, including column types and key order', () => {
  const left = fixture();
  const right = fixture();
  assert.deepEqual(differences(left, right), []);
  left.delete('public.empty');
  for (const change of [{ type: 'numeric' }, { key_order: null }, { required: false }]) {
    Object.assign(right.get('public.audit_log').columns[0], left.get('public.audit_log').columns[0], change);
    assert.deepEqual(differences(left, right), ['public.audit_log: schema', 'public.empty: schema']);
  }
});

test('each database must record both complete performance exports exactly once', () => {
  const entry = (format, fields = {}) => ({
    action: 'export_stock_performance', result: 'success',
    metadata: JSON.stringify({ format, rows: 22, dateFrom: '2026-01-12', dateTo: '2026-01-15', ...fields }),
  });
  const csv = entry('csv', { byteSize: 1003 });
  const xlsx = entry('xlsx', { filename: 'stock-performance-TW-20260115.xlsx' });
  verifyPerformanceAudits([xlsx, { action: 'other' }, csv]);
  for (const rows of [
    [], [csv], [xlsx, xlsx], [csv, xlsx, csv], [csv, { ...xlsx, result: 'failed' }],
    [csv, entry('xlsx', { rows: 21, filename: 'stock-performance-TW-20260115.xlsx' })],
    [entry('csv', { byteSize: 1003, dateFrom: '2026-01-11' }), xlsx],
    [entry('csv', { byteSize: 0 }), xlsx], [csv, entry('xlsx', { filename: 'other.xlsx' })],
  ]) assert.throws(() => verifyPerformanceAudits(rows));
});

test('a missing audit record fails even when all HTTP responses match', () => {
  const right = fixture();
  right.get('public.audit_log').rows.pop();
  assert.deepEqual(differences(fixture(), right), ['public.audit_log: rows 2/1']);
});

test('keep SQL NULL, exact integers and all columns distinct without printing row values', () => {
  for (const [i, field, value] of [[0, 'note', ''], [1, 'id', '9007199254740992'], [1, 'note', null]]) {
    const right = fixture();
    right.get('public.audit_log').rows[i][field] = value;
    assert.deepEqual(differences(fixture(), right), ['public.audit_log[2]: ' + field]);
  }
});

const idA = '3f372cb0-4c4a-4e00-8566-5c24d79fecbd';
const idB = '7d9bb535-22a6-472b-8ecd-cb94618262d4';

test('only issued IDs bind, preserving references, composite order and UUID rendering', () => {
  const table = (id) => new Map([['public.links', {
    columns: [{ column_name: 'owner', key_order: 1 }, { column_name: 'key', key_order: 0 }, { column_name: 'data', key_order: null }],
    rows: [
      { key: id, owner: 'owner', data: JSON.stringify({ ref: id.replaceAll('-', '') }) },
      { key: id, owner: 'viewer', data: 'ledger-data:' + id },
      { key: 'fixed', owner: 'viewer', data: null },
    ],
  }]]);
  const a = bindIDs(table(idA), [idA]);
  const raw = table(idB);
  const rows = raw.get('public.links').rows;
  rows.reverse();
  assert.deepEqual(differences(a, bindIDs(raw, [idB])), []);
  assert.ok(differences(a, bindIDs(raw, [])).length);
  for (const bad of [idA, idB.replaceAll('-', ''), '["",["uuid",0],""]', 'unknown']) {
    rows[1].data = 'ledger-data:' + bad;
    assert.deepEqual(differences(a, bindIDs(raw, [idB])), ['public.links[3]: data']);
  }
  assert.throws(() => bindIDs(raw, [idB, idB]), /duplicate/);
  assert.throws(() => bindIDs(raw, ['unknown']), /Invalid/);
});

test('only verified database hashes bind to their own HTTP response, including the prefix', () => {
  const digest = (s) => createHash('sha256').update(s).digest('hex');
  const initial = { id: 'seed', token_hash: 'existing', token_prefix: 'initial' };
  const tables = (...rows) => new Map([['public.api_tokens', {
    columns: [{ column_name: 'id', key_order: 0 }, { column_name: 'token_hash', key_order: null }, { column_name: 'token_prefix', key_order: null }],
    rows: [initial, ...rows],
  }]]);
  const receipts = [{ kind: 'api', digest: digest('issued'), extra: digest('prefix') }];
  const token = () => ({ id: 'new', token_hash: digest('issued'), token_prefix: 'prefix' });
  const rows = tables(token());
  assert.deepEqual(bindReceipts(rows, tables(), receipts), []);
  assert.deepEqual(rows.get('public.api_tokens').rows[1].token_hash, { kind: 'api', index: 0, field: 'token_hash' });
  assert.equal(initial.token_hash, 'existing');
  for (const bad of [tables(token(), token()), tables({ ...token(), token_prefix: 'wrong' }),
    tables({ ...token(), token_hash: digest('wrong') }), tables({ ...initial, id: 'other' })]) {
    assert.deepEqual(bindReceipts(bad, tables(), receipts), ['api_tokens: unverified token_hash']);
  }
});

test('verify synthetic invitation links in SMTP transport encodings without storing mail', () => {
  const value = 'ab'.repeat(32);
  const html = '<a href="https://example.test/settings/ledgers?invite=' + value + '">invite</a>';
  const expected = createHash('sha256').update(value).digest('hex');
  assert.equal(invitationDigest(['Content-Transfer-Encoding: base64', '', Buffer.from(html).toString('base64')]), expected);
  assert.equal(invitationDigest(['Content-Transfer-Encoding: quoted-printable', '', ...html.replaceAll('=', '=3D').replace('invite=3D','invite=\n=3D').split('\n')]), expected);
  assert.throws(() => invitationDigest(['', html.replace('example.test', 'other.test')]), /one local/);
  const parts = (text) => ['Content-Type: multipart/related;', ' boundary=outer', '', '--outer', 'Content-Type: multipart/alternative; boundary="inner"', '',
    '--inner', 'Content-Type: text/plain', '', text, '--inner', 'Content-Type: text/html', '', html, '--inner--', '--outer', 'Content-Type: image/png', '', 'AAAA', '--outer--'];
  assert.equal(invitationDigest(parts('https://example.test/settings/ledgers?invite=' + value)), expected);
  assert.throws(() => invitationDigest(parts('https://example.test/settings/ledgers?invite=' + 'cd'.repeat(32))), /one local/);
});

test('an invalid webhook ciphertext fails without exposing it or the underlying error', () => {
  const tables = new Map([['public.webhook_subscriptions', {
    columns: [{ column_name: 'id', key_order: 0 }],
    rows: [{ id: 'a', secret_encrypted: 'private fixture', secret_prefix: 'prefix' }],
  }]]);
  const errors = bindReceipts(tables, new Map(), [], () => { throw new Error('private failure'); });
  assert.deepEqual(errors, ['webhook_subscriptions: unverified secret_encrypted']);
});

test('a Passkey credential cannot be paired with another device’s public key', () => {
  const digest = (s) => createHash('sha256').update(s).digest('hex');
  const receipts = ['a', 'b'].map((id) => ({ kind: 'passkey', digest: digest(id), extra: digest(id + '-key') }));
  const tables = new Map([['public.passkey_credentials', {
    columns: [{ column_name: 'credential_id', key_order: 0 }],
    rows: [{ credential_id: 'a', public_key: 'b-key' }],
  }]]);
  assert.deepEqual(bindReceipts(tables, new Map(), receipts), ['passkey_credentials: unverified credential_id']);
});
