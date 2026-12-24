// MCP 端點的通訊協定：HTTP 檢查、JSON-RPC、協定版本、工具清單與參數檢查（lib/mcpServer.ts、
// lib/mcpOpenAiCompatibility.ts 與 @modelcontextprotocol/sdk）。
//
// 每一筆都是送給端點的完整請求與回應。這裡沒有資料庫，參數通過檢查、真的開始查詢的呼叫
// 以 DB 代替結果，那一部分由雙站比對與 Go 的資料庫測試負責。
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { WebStandardStreamableHTTPServerTransport } from '@modelcontextprotocol/sdk/server/webStandardStreamableHttp.js';
import { int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

// 載入 lib/mcpServer.ts 時會自動產生金鑰並寫進設定檔。指到暫存資料夾，不要在專案裡留下 .env。
const settings = mkdtempSync(join(tmpdir(), 'mcp-cases-'));
process.env.ENV_PATH = join(settings, '.env');
process.on('exit', () => rmSync(settings, { recursive: true, force: true }));

const { buildMcpServer } = await lib('mcpServer');
const { OpenAiCompatibleMcpTransport } = await lib('mcpOpenAiCompatibility');

const accept = 'application/json, text/event-stream';
const json = { accept, 'content-type': 'application/json' };

async function send({ create = false, note = false, headers = json, body }) {
  const server = buildMcpServer({ credentialId: 'c', userId: 'u', name: 'n', allowCreate: create, allowUpdateNote: note });
  const transport = new WebStandardStreamableHTTPServerTransport({ sessionIdGenerator: undefined });
  await server.connect(new OpenAiCompatibleMcpTransport(transport));
  const request = new Request('http://localhost:3000/api/mcp', { method: 'POST', headers, body });
  const response = await transport.handleRequest(request);
  const out = (await response.text()).replaceAll('資料庫目前無法連線，請稍後再試', 'DB');
  await server.close();
  return { create, note, headers, body, status: response.status, type: response.headers.get('content-type'), out };
}
const rpc = (method, params, id = 1) => ({ jsonrpc: '2.0', id, method, ...(params === undefined ? {} : { params }) });
const call = (name, args, more = {}) => rpc('tools/call', { name, ...(args === undefined ? {} : { arguments: args }), ...more });
const hello = (version, more = {}) => rpc('initialize', { protocolVersion: version, capabilities: {}, clientInfo: { name: 'c', version: '1' }, ...more });
const answers = async (requests) => {
  const rows = [];
  for (const r of requests) rows.push(await send({ ...r, body: typeof r.body === 'string' ? r.body : JSON.stringify(r.body) }));
  return rows;
};

// 讀出每一種權限看得到的工具，順便當成後面產生參數的依據。
const permissions = [[false, false], [true, false], [false, true], [true, true]];
const listed = await answers(permissions.map(([create, note]) => ({ create, note, body: rpc('tools/list') })));
const tools = JSON.parse(listed[3].out.slice(listed[3].out.indexOf('{'))).result.tools;

const versions = ['2025-11-25', '2025-06-18', '2025-03-26', '2024-11-05', '2024-10-07', '2026-07-28', '2025-11-26', '1999-01-01', '', ' 2025-06-18', 'DRAFT', '2025-06-18, 2025-06-18'];
const accepts = [undefined, '', accept, '*/*', 'application/json', 'text/event-stream', 'text/event-stream,application/json', 'application/json;q=0.5, text/event-stream;q=0.1',
  'Application/JSON, text/event-stream', 'application/jsonx, xtext/event-stream', 'application/*, text/*'];
const contentTypes = [undefined, '', 'application/json', 'application/json; charset=utf-8', 'application/json;charset=utf-8', 'APPLICATION/JSON', 'Application/Json; Charset=UTF-8', 'application/json;',
  'application/json; charset=', 'application/json; charset="utf-8"', 'application/json; charset="utf-8', 'application/json ; charset=utf-8', ' application/json ', 'text/plain; a=application/json', 'text/plain',
  'application/json, application/json', 'application/json; a=b, application/json', 'application/json; charset=utf-8; charset=utf-8', 'application/json; charset=utf-8, text/plain', 'application/json-rpc',
  'application/problem+json', 'application', 'application/', '/json', 'application/json x', 'application/json; =x', 'application/json; a="b,c"', 'application/json; a="b\\"c"', 'application/json; a=b c', ',application/json', ';application/json',
  'multipart/form-data; boundary=application/json', 'application/x-www-form-urlencoded'];
const heads = (over) => Object.fromEntries(Object.entries({ ...json, ...over }).filter(([, v]) => v !== undefined));

const http = [
  ...accepts.flatMap((a) => [rpc('ping'), hello('2025-06-18')].map((body) => ({ headers: heads({ accept: a }), body }))),
  ...contentTypes.flatMap((t) => [rpc('ping'), 'x'].map((body) => ({ headers: heads({ 'content-type': t }), body }))),
  ...versions.flatMap((v) => [rpc('ping'), rpc('tools/list'), hello('2025-06-18'), hello(v), { jsonrpc: '2.0', method: 'notifications/initialized' }, rpc('initialize', {})]
    .map((body) => ({ headers: heads({ 'mcp-protocol-version': v }), body }))),
  ...versions.map((v) => ({ body: hello(v) })),
  { headers: heads({ 'mcp-session-id': 'x', 'last-event-id': '5' }), body: rpc('ping') },
  { headers: { accept: 'x', 'content-type': 'x', 'mcp-protocol-version': 'x' }, body: 'x' },
  { headers: heads({ 'content-type': 'x', 'mcp-protocol-version': 'x' }), body: 'x' },
  { headers: heads({ 'mcp-protocol-version': 'x' }), body: 'x' },
  { headers: heads({ 'mcp-protocol-version': '"><\\ é' }), body: rpc('ping') },
];

const ping = JSON.stringify(rpc('ping'));
const raw = [
  '', ' ', 'x', '{', 'null', 'true', '5', '"x"', '[]', '{}', '[[]]', '[null]', '[5]', '\ufeff' + ping, ' \n' + ping + '\t', ping + 'x', ping + ping, "{'a':1}", '{"a":1,}', '\u00a0' + ping,
  '{"jsonrpc":"1.0","jsonrpc":"2.0","id":9,"id":3,"method":"nope","method":"ping"}', '{"jsonrpc":"2.0","id":1,"method":"\\u0070ing"}', '{"jsonrpc":"2.0","id":1,"method":"PING"}',
  '{"JSONRPC":"2.0","id":1,"method":"ping"}', '{"jsonrpc":"2.0","ID":1,"method":"ping"}', '{"jsonrpc":"2.0","id":1,"method":"ping","params":{"_META":5}}',
  ...['0', '-0', '-1', '1.0', '1e3', '1E+2', '0.5', '1e400', '-1e400', '9007199254740991', '9007199254740992', '-9007199254740991', '-9007199254740992', '1e21', '01', '+1', '.5', '1.', 'NaN', 'null', 'true', '""', '" "', '"1"',
    '"<&>\u2028\u0001\\ud83c\\udf15\\n\\/"', '[1]', '{}'].map((id) => `{"jsonrpc":"2.0","id":${id},"method":"ping"}`),
  // 超出範圍的數字在 JavaScript 是 Infinity。
  ...['{"name":"list_accounts","arguments":{"page":1e400}}', '{"name":"list_accounts","arguments":{"page":-1e400}}', '{"name":"list_accounts","arguments":{"other":1e400}}',
    '{"name":"get_credit_card_repayment_preview","arguments":{"fromAccountId":"a","totalAmount":1e400}}', '{"name":"list_accounts","task":{"ttl":1e400}}']
    .map((params) => `{"jsonrpc":"2.0","id":1,"method":"tools/call","params":${params}}`),
];

const odd = [null, true, 0, 1.5, -3, 's', '', [], ['a'], {}, { a: 1 }];
// 把 target 裡 path 指到的欄位換成 value，value 是 undefined 時刪除。
const change = (target, path, value) => {
  const copy = structuredClone(target);
  const parent = path.slice(0, -1).reduce((o, k) => (o[k] ??= {}), copy);
  if (value === undefined) delete parent[path.at(-1)];
  else parent[path.at(-1)] = value;
  return copy;
};
const mutate = (target, paths, values = [undefined, ...odd]) => paths.flatMap((path) => values.map((value) => ({ body: change(target, path, value) })));
const full = hello('2025-06-18', {
  capabilities: {
    experimental: { a: {} }, sampling: { context: {}, tools: {} }, elicitation: { form: { applyDefaults: true }, url: {} }, roots: { listChanged: true },
    tasks: { list: {}, cancel: {}, requests: { sampling: { createMessage: {} }, elicitation: { create: {} } } }, extensions: { b: {} }, extra: 1,
  },
  clientInfo: { name: 'c', title: 't', version: '1', websiteUrl: 'u', description: 'd', icons: [{ src: 's', mimeType: 'm', sizes: ['1x1'], theme: 'dark' }] },
  _meta: { progressToken: 'p', 'io.modelcontextprotocol/related-task': { taskId: 't' } },
});
const leaves = (value, path = []) => (value && typeof value === 'object' ? Object.entries(value).flatMap(([k, v]) => [[...path, k], ...leaves(v, [...path, k])]) : []);
const messages = [
  { body: full },
  ...mutate(full, leaves(full)),
  ...['ping', 'tools/list', 'x'].flatMap((method) => mutate(rpc(method), [['jsonrpc'], ['id'], ['method'], ['params'], ['extra'], ['result'], ['error'], ['params', '_meta'], ['params', 'cursor'], ['params', 'task'],
    ['params', '_meta', 'progressToken'], ['params', '_meta', 'io.modelcontextprotocol/related-task'], ['params', '_meta', 'io.modelcontextprotocol/related-task', 'taskId'],
    ['params', '_meta', 'io.modelcontextprotocol/protocolVersion']])),
  ...mutate(call('list_ledgers', {}), [['params'], ['params', 'name'], ['params', 'arguments'], ['params', 'task'], ['params', 'task', 'ttl'], ['params', 'task', 'extra'], ['params', '_meta'], ['params', '_meta', 'progressToken'], ['params', 'extra']]),
  ...mutate({ jsonrpc: '2.0', method: 'notifications/initialized' }, [['jsonrpc'], ['method'], ['params'], ['extra'], ['params', '_meta']]),
  ...mutate({ jsonrpc: '2.0', method: 'notifications/cancelled', params: { requestId: 1, reason: 'r' } }, [['params', 'requestId'], ['params', 'reason']]),
  ...mutate({ jsonrpc: '2.0', id: 1, result: {} }, [['id'], ['result'], ['error'], ['method'], ['result', '_meta'], ['result', '_meta', 'progressToken']]),
  ...mutate({ jsonrpc: '2.0', id: 1, error: { code: -1, message: 'm', data: 1 } }, [['id'], ['error'], ['error', 'code'], ['error', 'message'], ['error', 'data'], ['error', 'x']]),
  // 清單類的欄位最多回報 10 個錯誤。
  ...[9, 10, 11, 25].flatMap((n) => [
    { body: change(full, ['params', 'capabilities', 'experimental'], Object.fromEntries(series(n, (i) => ['k' + String(i).padStart(2, '0'), i]))) },
    { body: change(full, ['params', 'clientInfo', 'icons'], series(n, () => ({ src: 1, theme: 'x' }))) },
    { body: change(full, ['params', 'clientInfo', 'icons', 0, 'sizes'], series(n, () => 1)) },
  ]),
  ...['resources/list', 'resources/read', 'prompts/list', 'prompts/get', 'completion/complete', 'logging/setLevel', 'tasks/list', 'tasks/get', 'server/discover', 'subscriptions/listen', 'roots/list', 'notifications/initialized', 'constructor', '__proto__', 'tools/List', '']
    .flatMap((method) => [{ body: rpc(method, {}) }, { body: { jsonrpc: '2.0', method } }]),
];

// 同一批請求依完成的先後回應，編號重複時只回第一個。
const parts = [
  (id) => rpc('ping', undefined, id), (id) => rpc('tools/list', undefined, id), (id) => rpc('x', undefined, id), (id) => rpc('tools/list', { cursor: 1 }, id), (id) => ({ ...call('list_ledgers', {}), id }),
  (id) => ({ ...call('nope'), id }), (id) => ({ ...call('list_accounts', { page: 0 }), id }), (id) => ({ ...call('list_accounts', {}, { task: {} }), id }), (id) => rpc('tools/call', {}, id), () => ({ jsonrpc: '2.0', method: 'notifications/initialized' }),
  (id) => ({ jsonrpc: '2.0', id, result: {} }), (id) => rpc('initialize', {}, id),
];
const batches = [
  { body: [hello('2025-06-18')] }, { body: [hello('2025-06-18'), hello('2025-06-18')] }, { body: [hello('2025-06-18'), rpc('ping')] }, { body: [rpc('ping'), {}] },
  { headers: heads({ 'mcp-protocol-version': 'x' }), body: [hello('2025-06-18'), rpc('ping')] },
  ...[99, 100, 101].map((n) => ({ body: series(n, (i) => rpc('ping', undefined, i)) })), { body: series(101, () => 5) },
  { body: series(100, () => ({ jsonrpc: '2.0', method: 'x' })) },
  ...parts.flatMap((a) => parts.map((b) => ({ body: [a(1), b(2)] }))),
  ...parts.flatMap((a) => parts.map((b) => ({ body: [a(1), b(1)] }))),
  ...series(250, () => ({ body: series(int(2, 6), () => pick(parts)(pick([1, 2, 3, '1', 'a']))) })),
];

// 每個工具的每個欄位各換成一種內容，再加上隨機組合。list_transactions 在讀資料庫之前就檢查筆數上限，這裡不送超過 200 的值。
const values = [...odd, 'income', 'buy', '5', ' 5 ', 'abc', 0.5, 1e21, 2 ** 53 - 1, 2 ** 53, -(2 ** 53), false, '2026-12-23'];
const good = (schema) => (schema.enum ? pick(schema.enum) : { string: 's', integer: 3, number: 2.5, boolean: true }[schema.type] ?? pick([5, '5', 1.25]));
const valid = (tool) => Object.fromEntries(Object.entries(tool.inputSchema.properties).map(([k, schema]) => [k, good(schema)]));
const args = [
  ...tools.flatMap((tool) => [undefined, {}, valid(tool), { ...valid(tool), extra: 1 }].map((a) => call(tool.name, a))),
  ...tools.flatMap((tool) => Object.keys(tool.inputSchema.properties).flatMap((k) => (k === 'pageSize' ? values.filter((v) => !(v > 200 && v < 2 ** 53)) : values).map((v) => call(tool.name, { ...valid(tool), [k]: v })))),
  ...series(600, () => {
    const tool = pick(tools);
    const chosen = Object.entries(valid(tool)).filter(() => rnd() < 0.7).map(([k, v]) => [k, rnd() < 0.5 ? v : pick(k === 'pageSize' ? odd : values)]);
    return call(tool.name, Object.fromEntries(chosen));
  }),
];
const missing = ['nope', '', 'delete_transaction', 'List_ledgers', 'list_ledgers ', '<b>'].map((name) => call(name, {}));

save('mcp-protocol', [
  ...listed, ...await answers(http), ...await answers(raw.map((body) => ({ body }))), ...await answers(messages), ...await answers(batches),
]);
save('mcp-arguments', [
  ...await answers(args.map((body) => ({ create: true, note: true, body }))),
  // 沒有列出來的工具，直接呼叫也要和不存在一樣。
  ...await answers(permissions.flatMap(([create, note]) => [...missing, ...tools.map((tool) => call(tool.name, valid(tool)))].map((body) => ({ create, note, body })))),
]);
