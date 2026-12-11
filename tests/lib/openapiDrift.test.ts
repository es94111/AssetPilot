// tests/lib/openapiDrift.test.ts — tools/check-openapi-drift.ts 單元測試
// 純 Node.js（無外部框架），執行：npm run test:openapi-drift
// 任一斷言失敗即 process.exit(1)。

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

interface DriftTool {
  extractRouteMethods: (source: string) => string[];
  routeDirToPath: (segments: string[]) => string;
  runCheck: (options: { root: string }) => {
    errors: string[];
    warnings: string[];
    codeCount: number;
    docCount: number;
    refCount: number;
  };
}
const tool = require('../../tools/check-openapi-drift.ts') as DriftTool;

let pass = 0;
let fail = 0;
function test(name: string, fn: () => void): void {
  try {
    fn();
    console.log('  ✓', name);
    pass++;
  } catch (e) {
    console.error('  ✗', name);
    console.error('    ', e instanceof Error ? e.message : String(e));
    fail++;
  }
}

// ─── extractRouteMethods：匯出形式 ───
console.log('extractRouteMethods:');
test('export async function / export function', () => {
  assert.deepEqual(
    tool.extractRouteMethods(
      'export async function GET() {}\nexport function POST() {}\nfunction DELETE() {}',
    ),
    ['GET', 'POST'],
  );
});
test('export const（含型別標註與 wrapper）', () => {
  assert.deepEqual(
    tool.extractRouteMethods(
      'export const PUT = withAudit(handler);\nexport const PATCH: Handler = handler;',
    ),
    ['PUT', 'PATCH'],
  );
});
test('re-export：export { handler as DELETE, GET } from ...', () => {
  assert.deepEqual(
    tool.extractRouteMethods("export { retired as DELETE, GET } from '@/lib/x';"),
    ['GET', 'DELETE'],
  );
});
test('export { GET as handler } 不是 method 匯出', () => {
  assert.deepEqual(tool.extractRouteMethods('export { GET as handler };'), []);
});
test('解構匯出 export const { GET, POST: create } = handlers', () => {
  assert.deepEqual(
    tool.extractRouteMethods('export const { GET, POST: create } = handlers;'),
    ['GET'],
  );
});
test('註解與字串中的 export 文字不誤判', () => {
  const source = [
    '// export async function DELETE() {}',
    '/* export async function PUT() {} */',
    'const s = "export async function PATCH() {}";',
    'export async function GET() {}',
  ].join('\n');
  assert.deepEqual(tool.extractRouteMethods(source), ['GET']);
});
test("regex 字面值中的引號（/'/g）不誤開字串狀態", () => {
  const source = [
    'function escapeHtml(v: string) {',
    '  return v.replace(/&/g, "&amp;").replace(/\'/g, "&#39;");',
    '}',
    'export async function POST() {}',
  ].join('\n');
  assert.deepEqual(tool.extractRouteMethods(source), ['POST']);
});
test('多 declarator：export const GET = h, POST = h 全掃到', () => {
  assert.deepEqual(
    tool.extractRouteMethods('export const GET = handler, POST = handler;'),
    ['GET', 'POST'],
  );
  assert.deepEqual(
    tool.extractRouteMethods(
      'export const GET = wrap(a, b), helper = make({ x: 1, y: 2 }), DELETE = handler;',
    ),
    ['GET', 'DELETE'],
  );
});
test('模板字面值（含巢狀模板）之後的匯出仍可辨識', () => {
  const source = [
    'const html = `<p>${cond ? `inner` : "x"}</p>`;',
    'export async function OPTIONS() {}',
  ].join('\n');
  assert.deepEqual(tool.extractRouteMethods(source), ['OPTIONS']);
});

// ─── routeDirToPath ───
console.log('routeDirToPath:');
test('動態參數 [txId] → {txId}', () => {
  assert.equal(
    tool.routeDirToPath(['transactions', '[txId]', 'attachments', '[attachmentId]']),
    '/api/transactions/{txId}/attachments/{attachmentId}',
  );
});
test('catch-all 與 route group', () => {
  assert.equal(tool.routeDirToPath(['(group)', 'files', '[...slug]']), '/api/files/{slug}');
  assert.equal(tool.routeDirToPath(['[[...slug]]']), '/api/{slug}');
});
test('根路由', () => {
  assert.equal(tool.routeDirToPath([]), '/api');
});

// ─── runCheck：暫存 fixture 整體比對 ───
console.log('runCheck:');

function makeFixture(
  routes: Record<string, string>,
  yaml: string,
): { root: string; cleanup: () => void } {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'openapi-drift-'));
  for (const [rel, content] of Object.entries(routes)) {
    const file = path.join(root, 'app', 'api', rel);
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, content);
  }
  fs.writeFileSync(path.join(root, 'asset_openapi.yaml'), yaml);
  return { root, cleanup: () => fs.rmSync(root, { recursive: true, force: true }) };
}

const YAML_HEAD = 'openapi: "3.2.0"\ninfo:\n  title: T\n  version: "1"\npaths:\n';

test('通過案例：程式與文件一致（含 [txId] ↔ {txId} 正規化）', () => {
  const fx = makeFixture(
    {
      'transactions/[txId]/route.ts':
        'export async function GET() {}\nexport const DELETE = handler;',
    },
    YAML_HEAD +
      '  /api/transactions/{txId}:\n' +
      '    get:\n      operationId: getTx\n      responses: { "200": { description: ok } }\n' +
      '    delete:\n      operationId: deleteTx\n      responses: { "200": { description: ok } }\n',
  );
  try {
    const result = tool.runCheck({ root: fx.root });
    assert.deepEqual(result.errors, []);
    assert.equal(result.codeCount, 2);
    assert.equal(result.docCount, 2);
  } finally {
    fx.cleanup();
  }
});

test('缺文件偵測：程式有、文件沒有', () => {
  const fx = makeFixture(
    { 'things/route.ts': 'export async function GET() {}\nexport async function POST() {}' },
    YAML_HEAD +
      '  /api/things:\n    get:\n      operationId: listThings\n      responses: { "200": { description: ok } }\n',
  );
  try {
    const result = tool.runCheck({ root: fx.root });
    assert.equal(result.errors.length, 1);
    assert.match(result.errors[0], /缺文件操作：POST \/api\/things/);
  } finally {
    fx.cleanup();
  }
});

test('多出文件偵測：文件有、程式沒有', () => {
  const fx = makeFixture(
    { 'things/route.ts': 'export async function GET() {}' },
    YAML_HEAD +
      '  /api/things:\n    get:\n      operationId: listThings\n      responses: { "200": { description: ok } }\n' +
      '  /api/ghost:\n    get:\n      operationId: getGhost\n      responses: { "200": { description: ok } }\n',
  );
  try {
    const result = tool.runCheck({ root: fx.root });
    assert.equal(result.errors.length, 1);
    assert.match(result.errors[0], /文件多出不存在的操作：GET \/api\/ghost/);
  } finally {
    fx.cleanup();
  }
});

test('參數名不一致：位置相同但名稱不同仍報錯', () => {
  const fx = makeFixture(
    { 'transactions/[txId]/route.ts': 'export async function GET() {}' },
    YAML_HEAD +
      '  /api/transactions/{id}:\n    get:\n      operationId: getTx\n      responses: { "200": { description: ok } }\n',
  );
  try {
    const result = tool.runCheck({ root: fx.root });
    assert.equal(result.errors.length, 1);
    assert.match(result.errors[0], /路徑參數名不一致/);
    assert.match(result.errors[0], /\{txId\}/);
    assert.match(result.errors[0], /\{id\}/);
  } finally {
    fx.cleanup();
  }
});

test('operationId 缺漏與重複都報錯', () => {
  const fx = makeFixture(
    {
      'a/route.ts': 'export async function GET() {}',
      'b/route.ts': 'export async function GET() {}',
      'c/route.ts': 'export async function GET() {}',
    },
    YAML_HEAD +
      '  /api/a:\n    get:\n      responses: { "200": { description: ok } }\n' +
      '  /api/b:\n    get:\n      operationId: sameId\n      responses: { "200": { description: ok } }\n' +
      '  /api/c:\n    get:\n      operationId: sameId\n      responses: { "200": { description: ok } }\n',
  );
  try {
    const result = tool.runCheck({ root: fx.root });
    assert.equal(result.errors.length, 2);
    assert.ok(result.errors.some((e) => /缺 operationId：GET \/api\/a/.test(e)));
    assert.ok(result.errors.some((e) => /operationId 重複：sameId/.test(e)));
  } finally {
    fx.cleanup();
  }
});

test('$ref 可解析（單/雙引號）與無法解析', () => {
  const fx = makeFixture(
    { 'a/route.ts': 'export async function GET() {}' },
    'openapi: "3.2.0"\ninfo:\n  title: T\n  version: "1"\n' +
      'components:\n  schemas:\n    Thing:\n      type: object\n' +
      'paths:\n  /api/a:\n    get:\n      operationId: getA\n      responses:\n' +
      '        "200":\n          description: ok\n          content:\n            application/json:\n' +
      '              schema: { $ref: "#/components/schemas/Thing" }\n' +
      "        \"404\": { $ref: '#/components/responses/Missing' }\n",
  );
  try {
    const result = tool.runCheck({ root: fx.root });
    assert.equal(result.errors.length, 1);
    assert.match(result.errors[0], /\$ref 無法解析：#\/components\/responses\/Missing/);
    assert.equal(result.refCount, 2);
  } finally {
    fx.cleanup();
  }
});

test('文件參數正規化後重複（{id} 與 {name} 同 method）報錯', () => {
  const fx = makeFixture(
    { 'a/[id]/route.ts': 'export async function GET() {}' },
    YAML_HEAD +
      '  /api/a/{id}:\n    get:\n      operationId: getA1\n      responses: { "200": { description: ok } }\n' +
      '  /api/a/{name}:\n    get:\n      operationId: getA2\n      responses: { "200": { description: ok } }\n',
  );
  try {
    const result = tool.runCheck({ root: fx.root });
    assert.ok(result.errors.some((e) => /文件操作重複/.test(e)));
  } finally {
    fx.cleanup();
  }
});

test("引號 method key（'post':）視為文件操作，不默默忽略", () => {
  const fx = makeFixture(
    { 'a/route.ts': 'export async function GET() {}' },
    YAML_HEAD +
      '  /api/a:\n    get:\n      operationId: getA\n      responses: { "200": { description: ok } }\n' +
      "    'post':\n      operationId: postA\n      responses: { \"200\": { description: ok } }\n",
  );
  try {
    const result = tool.runCheck({ root: fx.root });
    assert.equal(result.docCount, 2);
    assert.equal(result.errors.length, 1);
    assert.match(result.errors[0], /文件多出不存在的操作：POST \/api\/a/);
  } finally {
    fx.cleanup();
  }
});

test('註解與 block scalar 內的 $ref 字樣不收集', () => {
  const fx = makeFixture(
    { 'a/route.ts': 'export async function GET() {}' },
    YAML_HEAD +
      '  /api/a:\n    get:\n      operationId: getA\n' +
      '      description: |\n        範例：$ref: "#/components/schemas/RemovedSchema"\n' +
      '      # $ref: "#/components/schemas/AlsoRemoved"\n' +
      '      responses:\n        "200": { description: ok } # $ref: "#/components/schemas/Trailing"\n',
  );
  try {
    const result = tool.runCheck({ root: fx.root });
    assert.deepEqual(result.errors, []);
    assert.equal(result.refCount, 0);
  } finally {
    fx.cleanup();
  }
});

test('引號 $ref key（"$ref": ...）同樣收集並驗證', () => {
  const fx = makeFixture(
    { 'a/route.ts': 'export async function GET() {}' },
    YAML_HEAD +
      '  /api/a:\n    get:\n      operationId: getA\n      responses:\n' +
      '        "200":\n          description: ok\n          content:\n            application/json:\n' +
      '              schema: { "$ref": "#/components/schemas/Missing" }\n',
  );
  try {
    const result = tool.runCheck({ root: fx.root });
    assert.equal(result.refCount, 1);
    assert.equal(result.errors.length, 1);
    assert.match(result.errors[0], /\$ref 無法解析：#\/components\/schemas\/Missing/);
  } finally {
    fx.cleanup();
  }
});

test('深層 JSON Pointer $ref（子 schema）可解析、不存在的深層路徑報錯', () => {
  const yaml =
    'openapi: "3.2.0"\ninfo:\n  title: T\n  version: "1"\n' +
    'components:\n  schemas:\n    Ledger:\n      type: object\n      properties:\n        id:\n          type: string\n' +
    'paths:\n  /api/a:\n    get:\n      operationId: getA\n      responses:\n' +
    '        "200":\n          description: ok\n          content:\n            application/json:\n' +
    '              schema: { $ref: "#/components/schemas/Ledger/properties/id" }\n';
  const fx = makeFixture({ 'a/route.ts': 'export async function GET() {}' }, yaml);
  const bad = makeFixture(
    { 'a/route.ts': 'export async function GET() {}' },
    yaml.replace('properties/id', 'properties/missing'),
  );
  try {
    assert.deepEqual(tool.runCheck({ root: fx.root }).errors, []);
    const result = tool.runCheck({ root: bad.root });
    assert.equal(result.errors.length, 1);
    assert.match(result.errors[0], /properties\/missing/);
  } finally {
    fx.cleanup();
    bad.cleanup();
  }
});

test('陣列項目 JSON Pointer（oneOf/0、~1 跳脫）可解析、不存在索引報錯', () => {
  const yaml =
    YAML_HEAD +
    '  /api/a:\n    post:\n      operationId: postA\n      requestBody:\n        content:\n' +
    '          application/json:\n            schema:\n              oneOf:\n' +
    '                - required: [x]\n                - required: [y]\n' +
    '      responses:\n        "200":\n          description: ok\n          content:\n' +
    '            application/json:\n' +
    '              schema: { $ref: "#/paths/~1api~1a/post/requestBody/content/application~1json/schema/oneOf/1" }\n';
  const fx = makeFixture({ 'a/route.ts': 'export async function POST() {}' }, yaml);
  const bad = makeFixture(
    { 'a/route.ts': 'export async function POST() {}' },
    yaml.replace('oneOf/1', 'oneOf/2'),
  );
  try {
    assert.deepEqual(tool.runCheck({ root: fx.root }).errors, []);
    const result = tool.runCheck({ root: bad.root });
    assert.equal(result.errors.length, 1);
    assert.match(result.errors[0], /oneOf\/2/);
  } finally {
    fx.cleanup();
    bad.cleanup();
  }
});

test('CLI：漂移時 exit 1 並列清單、一致時 exit 0', () => {
  const toolPath = path.join(__dirname, '..', '..', 'tools', 'check-openapi-drift.ts');
  const drift = makeFixture(
    { 'things/route.ts': 'export async function POST() {}' },
    YAML_HEAD,
  );
  const clean = makeFixture(
    { 'things/route.ts': 'export async function GET() {}' },
    YAML_HEAD +
      '  /api/things:\n    get:\n      operationId: listThings\n      responses: { "200": { description: ok } }\n',
  );
  try {
    const bad = spawnSync(process.execPath, [toolPath, '--root', drift.root], {
      encoding: 'utf8',
    });
    assert.equal(bad.status, 1);
    assert.match(bad.stderr, /缺文件操作：POST \/api\/things/);
    const good = spawnSync(process.execPath, [toolPath, '--root', clean.root], {
      encoding: 'utf8',
    });
    assert.equal(good.status, 0);
    assert.match(good.stdout, /程式與文件操作一致/);
  } finally {
    drift.cleanup();
    clean.cleanup();
  }
});

console.log('');
console.log(`結果：${pass} pass / ${fail} fail`);
if (fail > 0) process.exit(1);
