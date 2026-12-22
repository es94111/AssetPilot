import test from 'node:test';
import assert from 'node:assert/strict';
import { bindIDs, differences, snapshot } from './database.mjs';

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
