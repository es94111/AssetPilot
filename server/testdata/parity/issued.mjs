// --go 模式專用。右站的識別碼由 Go 與 Next.js 兩個程序產生，兩種語言產生的
// 數量與先後也不必相同（例如 Node 另用識別碼當暫存檔名），所以不能像兩站都是
// Node 時那樣用產生順序對照。這裡改用「哪個請求產生」加上「資料列內容」配對，
// 再逐表比較。訊息只有表名、欄位和請求名稱，不含任何值。

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const occurrence = /(?<![0-9a-f])(?:[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}|[0-9a-f]{32})(?![0-9a-f])/g;

// 紀錄檔每行是一個 UUID，或 cmd/parity 在送出第 n 個請求前寫的 #n。
export function readIssued(text) {
  const issued = new Map();
  let request = -1; // 第一個請求之前，例如啟動時
  for (const line of text.split('\n')) {
    if (line === '') continue;
    if (/^#\d+$/.test(line)) request = Number(line.slice(1));
    else if (uuid.test(line) && !issued.has(line.replaceAll('-', ''))) issued.set(line.replaceAll('-', ''), request);
    else throw new Error('Invalid or duplicate fixture UUID');
  }
  return issued;
}

const keysOf = (table) => table.columns.filter((c) => c.key_order !== null)
  .sort((a, b) => a.key_order - b.key_order).map((c) => c.column_name);

// 把每一格拆成文字與識別碼，並記下每個識別碼出現在哪些列。
function index(tables, issued) {
  const uses = new Map();
  const rows = [];
  for (const [table, data] of tables) {
    const keys = keysOf(data);
    for (const row of data.rows) {
      const entry = { table, cells: {} };
      for (const { column_name: column } of data.columns) {
        const value = row[column];
        if (value === null || typeof value === 'object') { // 物件是 bindReceipts 已經對好的憑證
          entry.cells[column] = [JSON.stringify(value), null];
          continue;
        }
        const parts = [];
        let offset = 0;
        for (const match of value.matchAll(occurrence)) {
          const id = match[0].replaceAll('-', '');
          if (!issued.has(id)) continue;
          parts.push(value.slice(offset, match.index), { id, compact: match[0].length === 32 });
          offset = match.index + match[0].length;
          if (!uses.has(id)) uses.set(id, { rows: new Set(), own: new Set(), roles: new Set() });
          const use = uses.get(id);
          use.rows.add(entry);
          if (keys.includes(column)) use.own.add(entry);
          use.roles.add(table + '.' + column);
        }
        entry.cells[column] = [...parts, value.slice(offset)];
      }
      rows.push(entry);
    }
  }
  return { issued, uses, rows, pairs: new Map() };
}

function encode(parts, name) {
  return parts.map((part) => typeof part === 'object' && part !== null ? [name(part.id), part.compact] : part);
}

// 描述一個識別碼所在的資料列。還沒配對的其他識別碼先寫成 other。
function signature(side, id, rows) {
  let resolved = true;
  const text = [...rows].map(({ table, cells }) => JSON.stringify([table, Object.entries(cells).map(([column, parts]) =>
    [column, encode(parts, (ref) => {
      if (ref === id) return 'self';
      if (side.pairs.has(ref)) return side.pairs.get(ref);
      resolved = false;
      return 'other';
    })])])).sort().join('\n');
  return { text, resolved };
}

function groups(side, describe) {
  const found = new Map();
  for (const id of side.issued.keys()) { // 依產生順序
    if (!side.uses.has(id) || side.pairs.has(id)) continue;
    const { text, resolved } = describe(side, id);
    if (text === '') continue;
    if (!found.has(text)) found.set(text, { ids: [], resolved: true });
    const group = found.get(text);
    group.ids.push(id);
    group.resolved &&= resolved;
  }
  return found;
}

const within = (describe) => (side, id) => {
  const { text, resolved } = describe(side, id);
  return { text: text && side.issued.get(id) + '\n' + text, resolved };
};
const whole = (side, id) => signature(side, id, side.uses.get(id).rows);
const own = (side, id) => signature(side, id, side.uses.get(id).own);
const role = (side, id) => ({ text: [...side.uses.get(id).roles].sort().join('\n'), resolved: true });

function pairAll(left, right) {
  let next = 0;
  const pair = (a, b) => {
    left.pairs.set(a, next);
    right.pairs.set(b, next++);
  };
  // 內容相同而且分得出彼此的先配對，配好的又能幫忙分辨其他列。
  function certain(describe) {
    const others = groups(right, describe);
    let progress = false;
    for (const [text, { ids, resolved }] of groups(left, describe)) {
      const match = others.get(text);
      if (match?.ids.length !== ids.length || (ids.length > 1 && !(resolved && match.resolved))) continue;
      ids.forEach((id, i) => pair(id, match.ids[i]));
      progress = true;
    }
    return progress;
  }
  // 分不出彼此時，一次只依產生順序配一個，再回頭用內容判斷。
  function first(describe, same) {
    const others = groups(right, describe);
    for (const [text, { ids }] of groups(left, describe)) {
      const match = others.get(text);
      if (!match || (same && match.ids.length !== ids.length)) continue;
      pair(ids[0], match.ids[0]);
      return true;
    }
    return false;
  }
  while (certain(within(whole)) || first(within(whole), true) ||
    certain(within(own)) || first(within(own), true) ||
    certain(whole) || certain(own) || // 內容相同，但在不同的請求產生
    first(within(role), false)); // 同一個請求、同樣的用途，內容有差異
}

function named(side, tables, unpaired) {
  const result = new Map();
  let at = 0;
  for (const [table, data] of tables) {
    const keys = keysOf(data);
    result.set(table, data.rows.map(() => {
      const { cells } = side.rows[at++];
      let request;
      const values = {};
      for (const [column, parts] of Object.entries(cells)) {
        for (const part of parts) if (part?.id && (keys.includes(column) || request === undefined)) request = side.issued.get(part.id);
        values[column] = JSON.stringify(encode(parts, (id) => side.pairs.get(id) ?? unpaired));
      }
      return { key: JSON.stringify((keys.length ? keys : Object.keys(values)).map((k) => values[k])), values, cells, request };
    }));
  }
  return result;
}

function kind(parts) {
  if (parts.length === 2 && parts[1] === null) return parts[0] === 'null' ? 'NULL' : '憑證';
  if (parts.length === 1 && parts[0] === '') return '空字串';
  return parts.length > 1 ? '含識別碼的值' : '一般值';
}

// 比較兩站的所有資料表，回傳可以直接印出的差異。
export function compareIssued(leftTables, rightTables, leftIssued, rightIssued, requestName) {
  const left = index(leftTables, leftIssued);
  const right = index(rightTables, rightIssued);
  pairAll(left, right);
  const a = named(left, leftTables, 'left');
  const b = named(right, rightTables, 'right');
  const from = (requests) => {
    const names = [...new Set(requests.filter((r) => r !== undefined).map(requestName))];
    return names.length ? '，出自 ' + names.slice(0, 3).join('、') + (names.length > 3 ? ' 等 ' + names.length + ' 個請求' : '') : '';
  };
  const errors = [];
  for (const table of new Set([...a.keys(), ...b.keys()])) {
    if (!a.has(table) || !b.has(table) ||
        JSON.stringify(leftTables.get(table).columns) !== JSON.stringify(rightTables.get(table).columns)) {
      errors.push(table + '：結構不同');
      continue;
    }
    const waiting = Map.groupBy(b.get(table), (row) => row.key);
    const missing = [];
    const fields = new Map();
    for (const row of a.get(table)) {
      const other = waiting.get(row.key)?.shift();
      if (!other) {
        missing.push(row.request);
        continue;
      }
      for (const [column, value] of Object.entries(row.values)) {
        if (value === other.values[column]) continue;
        if (!fields.has(column)) fields.set(column, { kinds: new Set(), requests: [] });
        const [x, y] = [kind(row.cells[column]), kind(other.cells[column])];
        fields.get(column).kinds.add(x === y ? '兩站都是' + x + '，內容不同' : 'Node=' + x + ' Go=' + y);
        fields.get(column).requests.push(row.request);
      }
    }
    const extra = [...waiting.values()].flat().map((row) => row.request);
    if (missing.length) errors.push(`${table}：Go 少 ${missing.length} 列${from(missing)}`);
    if (extra.length) errors.push(`${table}：Go 多 ${extra.length} 列${from(extra)}`);
    for (const [column, { kinds, requests }] of fields) {
      errors.push(`${table}.${column}：${requests.length} 列不同（${[...kinds].join('；')}）${from(requests)}`);
    }
  }
  // 資料相同、但在不同的請求才寫入，仍然是行為差異。
  const at = new Map([...right.pairs].map(([id, n]) => [n, id]));
  const moved = new Map();
  for (const [id, n] of left.pairs) {
    const [x, y] = [leftIssued.get(id), rightIssued.get(at.get(n))];
    if (x === y) continue;
    const text = `Node 在 ${requestName(x)} 產生，Go 站在 ${requestName(y)} 產生`;
    for (const place of left.uses.get(id).roles) {
      if (!moved.has(text)) moved.set(text, new Set());
      moved.get(text).add(place);
    }
  }
  for (const [text, places] of moved) errors.push([...places].sort().join('、') + '：識別碼的產生時機不同，' + text);
  return errors;
}
