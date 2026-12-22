// Compare every user table from a consistent, read-only PostgreSQL snapshot.
// Diagnostics contain schema names and counts only, never values or credentials.
import pg from 'pg';

const catalog = `
SELECT n.nspname AS schema, t.relname AS name, a.attname AS column_name,
       format_type(a.atttypid, a.atttypmod) AS type, a.attnotnull AS required,
       array_position(i.indkey::smallint[], a.attnum) AS key_order
  FROM pg_class t JOIN pg_namespace n ON n.oid = t.relnamespace
  JOIN pg_attribute a ON a.attrelid = t.oid
  LEFT JOIN pg_index i ON i.indrelid = t.oid AND i.indisprimary
 WHERE t.relkind IN ('r', 'p') AND NOT t.relispartition
   AND n.nspname !~ '^pg_' AND n.nspname <> 'information_schema'
   AND a.attnum > 0 AND NOT a.attisdropped
 ORDER BY n.nspname, t.relname, a.attnum`;

const quote = (name) => '"' + name.replaceAll('"', '""') + '"';

export async function snapshot(connectionString) {
  const url = new URL(connectionString);
  if (!['postgres:', 'postgresql:'].includes(url.protocol) || url.hostname !== '127.0.0.1' || !url.port ||
      url.search || url.hash || !/^\/parity_(a|b|seed)_test$/.test(url.pathname)) throw new Error('Expected a local parity test database');
  const db = new pg.Client({ connectionString });
  await db.connect();
  try {
    await db.query('BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY');
    await db.query("SET LOCAL TIME ZONE 'UTC'");
    const tables = new Map();
    for (const { schema, name, ...column } of (await db.query(catalog)).rows) {
      const key = schema + '.' + name;
      if (!tables.has(key)) tables.set(key, { schema, name, columns: [], rows: [] });
      tables.get(key).columns.push(column);
    }
    if (!tables.size) throw new Error('Expected a non-empty schema');
    for (const table of tables.values()) {
      const keys = table.columns.filter((c) => c.key_order !== null).sort((a, b) => a.key_order - b.key_order);
      // Fetch the exact PostgreSQL text representation. Preserve nulls and
      // never convert decimal or 64-bit values through JavaScript numbers.
      const fields = table.columns.map((c) => quote(c.column_name) + '::text AS ' + quote(c.column_name));
      const order = (keys.length ? keys : table.columns).map((c) => 'src.' + quote(c.column_name) + (keys.length ? '' : '::text'));
      const from = quote(table.schema) + '.' + quote(table.name);
      table.rows = (await db.query('SELECT ' + fields.join(',') + ' FROM ' + from + ' AS src ORDER BY ' + order.join(','))).rows;
    }
    await db.query('COMMIT');
    return tables;
  } finally {
    await db.end();
  }
}

// Diagnostic names are taken only from the schema. Never print a row,
// a query parameter or a generated value on failure.
export function differences(left, right) {
  const errors = [];
  for (const name of new Set([...left.keys(), ...right.keys()])) {
    const a = left.get(name);
    const b = right.get(name);
    if (!a || !b || JSON.stringify(a.columns) !== JSON.stringify(b.columns)) {
      errors.push(name + ': schema');
      continue;
    }
    if (a.rows.length !== b.rows.length) {
      errors.push(name + ': rows ' + a.rows.length + '/' + b.rows.length);
      continue;
    }
    const fields = new Set();
    for (let i = 0; i < a.rows.length; i++) {
      for (const { column_name: column } of a.columns) {
        if (a.rows[i][column] !== b.rows[i][column]) fields.add(column);
      }
    }
    if (fields.size) errors.push(name + '[' + a.rows.length + ']: ' + [...fields].join(','));
  }
  return errors;
}

// Named bindings are local to a single pair of synthetic runs. Never infer an
// ID from its shape alone. A UUID must actually have been issued on this side.
// Keep compact vs hyphenated IDs distinct, even in composite keys and JSON.
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const occurrence = /(?<![0-9a-f])(?:[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}|[0-9a-f]{32})(?![0-9a-f])/g;

export function bindIDs(tables, ids) {
  const variables = new Map();
  for (const [index, id] of ids.entries()) {
    if (!uuid.test(id) || variables.has(id)) throw new Error('Invalid or duplicate fixture UUID');
    variables.set(id, ['uuid', index]);
    variables.set(id.replaceAll('-', ''), ['compact', index]);
  }
  function encode(text) {
    if (text === null) return null;
    if (typeof text === 'object') return JSON.stringify(text);
    const parts = [];
    let offset = 0;
    for (const match of text.matchAll(occurrence)) {
      const variable = variables.get(match[0]);
      if (!variable) continue;
      parts.push(text.slice(offset, match.index), variable);
      offset = match.index + match[0].length;
    }
    // Structural encoding prevents user text resembling a placeholder from matching.
    return JSON.stringify([...parts, text.slice(offset)]);
  }
  const result = new Map();
  for (const [name, table] of tables) {
    const keys = table.columns.filter((c) => c.key_order !== null).sort((a, b) => a.key_order - b.key_order);
    const columns = (keys.length ? keys : table.columns).map((c) => c.column_name);
    const rows = table.rows.map((row) => Object.fromEntries(Object.entries(row).map(([field, value]) => [field, encode(value)])));
    // A concrete primary key can sort differently after a binding is applied.
    rows.sort((a, b) => {
      for (const key of columns) {
        if (a[key] !== b[key]) return a[key] === null || (b[key] !== null && a[key] < b[key]) ? -1 : 1;
      }
      return 0;
    });
    result.set(name, { ...table, rows });
  }
  return result;
}
