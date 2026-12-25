// 文件用現在的 asset_openapi.yaml，路由清單取自參考版本的 app/api。
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';
import { isDeepStrictEqual } from 'node:util';
import { referenceDir } from '../reference.mjs';

const root = fileURLToPath(new URL('../../../', import.meta.url));
const reference = referenceDir();
const require = createRequire(import.meta.url);
const { isLedgerDataPath } = require(join(reference, 'lib/ledgerPolicy.ts'));
const { parseOpenApi, scanCodeOperations, compareOperations } = require(join(reference, 'tools/check-openapi-drift.ts'));
const spec = parseOpenApi(readFileSync(join(root, 'asset_openapi.yaml'), 'utf8'));
// 改寫完成以後才新增的操作，Node 沒有，不能雙站比對，改由 Go 自己的測試負責。
const goOnly = new Set(['getHome', 'getNetWorth', 'updateUserSettingsHome', 'getAccountHistory', 'deleteMcpOAuthConnection', 'renameLedger', 'deleteLedger']);
spec.operations = spec.operations.filter((op) => !goOnly.has(op.operationId));
const errors = compareOperations(scanCodeOperations(join(reference, 'app/api'), reference), spec);
if (errors.length) throw new Error(errors.join('\n'));
export const operations = spec.operations;
const byID = new Map(operations.map((op) => [op.operationId, op]));

function required(op) {
  const kinds = ['success', 'anonymous', 'invalid'];
  if (!['GET', 'HEAD', 'OPTIONS'].includes(op.method)) kinds.push('viewer');
  return kinds;
}

export function matches(template, path) {
  if (!path.startsWith('/api/') || path.includes('#') || path.includes('\\')) return false;
  const actual = path.split('?')[0].split('/');
  if (actual.some((v) => v === '.' || v === '..')) return false;
  const parts = template.split('/');
  return actual.length === parts.length && parts.every((part, i) =>
    part.startsWith('{') ? !!actual[i] && actual[i] !== part : actual[i] === part);
}

export function coverage(cases) {
  const missing = new Set(operations.flatMap((op) => required(op).map((kind) => op.operationId + '/' + kind)));
  const success = new Map(cases.filter((c) => c.kind === 'success').map((c) => [c.operation, c]));
  for (const c of cases) {
    const key = c.operation + '/' + c.kind;
    const op = byID.get(c.operation);
    if (!op || c.method !== op.method || !matches(op.path, c.path)) throw new Error(key + ': incorrect operation');
    if (!missing.delete(key)) throw new Error(key + ': duplicate or unexpected case');
    if (!Number.isInteger(c.expectStatus) || c.expectStatus < 200 || c.expectStatus > 599 ||
        (c.expectStatus >= 500 && !(['createSystemUpdateApp', 'createAdminReportScheduleRunNow'].includes(op.operationId) && c.expectStatus === 501))) {
      throw new Error(key + ': bad expected status');
    }
    const emptyRevocation = c.operation === 'createOauthRevoke' && ['viewer', 'success'].includes(c.kind);
    if (emptyRevocation && (c.expectStatus !== 200 || c.expectEmpty !== true)) {
      throw new Error(key + ': revocation must return an empty 200 response');
    }
    const methodDisabled = ['getMcp', 'deleteMcp'].includes(c.operation) && c.expectStatus === 405;
    if (c.kind === 'success' && c.expectStatus >= 400 && !methodDisabled && c.expectStatus !== 410 && c.expectStatus !== 501) {
      throw new Error(key + ': success cannot be an ordinary error');
    }
    const ceremony = ['registerPasskey', 'passkeyLogin', 'completeRecovery', 'createSetupPasskeyRegister'].includes(c.operation) && ['viewer', 'success'].includes(c.kind);
    if (c.passkey !== (ceremony ? (c.kind === 'viewer' ? 'viewer' : 'owner') : undefined)) throw new Error(key + ': wrong passkey member');
    const provider = ['authGoogle', 'linkGoogle'].includes(c.operation)
      && ['viewer', 'success'].includes(c.kind);
    if (c.provider !== (provider ? (c.kind === 'viewer' ? 'viewer' : 'owner') : undefined)) throw new Error(key + ': wrong provider member');
    if ([c.raw, c.form, c.body, c.replay, c.passkey, c.provider].filter((v) => v !== undefined).length > 1) throw new Error(key + ': multiple request bodies');
    if (c.replay !== undefined) {
      const expected = { createDatabaseImport: 'apb', createAccountDataBundle: 'bundle' }[c.operation];
      if (c.replay !== expected || c.kind === 'invalid') throw new Error(key + ': invalid archive replay');
    }
    const headers = new Headers(c.headers);
    if (c.kind === 'anonymous' && (headers.has('Cookie') || headers.has('Authorization'))) {
      throw new Error(key + ': anonymous request contains credentials');
    }
    if (c.kind === 'viewer') {
      const ledger = c.path.startsWith('/api/ledgers/{{handoff}}/') ? '{{handoff}}' : '{{ledger}}';
      const api = op.path.startsWith('/api/v1/');
      const bearer = { '/api/mcp': 'Bearer {{viewerAccess}}', '/api/app/notification-capture/parse': 'Bearer {{viewerNotice}}' }[op.path];
      const viewerCookie = c.operation === 'completeRecovery'
        ? 'authToken={{viewerToken}}; recoveryToken={{viewerRecovery}}' : 'authToken={{viewerToken}}';
      const viewer = api
        ? headers.get('Authorization') === 'Bearer {{viewerApiToken}}' && !headers.has('Cookie')
        : headers.get('Cookie') === viewerCookie &&
          (bearer ? headers.get('Authorization') === bearer : !headers.has('Authorization'));
      const apiWrite = api && !op.path.startsWith('/api/v1/webhooks') && op.operationId !== 'getV1BankBackfillCategorySuggestions';
      if (!viewer || headers.get('X-Ledger-Id') !== ledger ||
          ((isLedgerDataPath(op.path) || apiWrite) && c.expectStatus !== 403) ||
          (apiWrite && c.expect?.['/code'] !== 'Forbidden')) {
        throw new Error(key + ': require read-only member on the shared ledger');
      }
    }
    const ok = success.get(c.operation);
    if (c.kind === 'viewer' && ok) {
      const form = ok.form && { ...ok.form };
      if (c.operation === 'createOauthToken') form.code = '{{viewerCode}}';
      if (c.operation === 'createOauthRevoke') form.token = '{{viewerAccess}}';
      if (!isDeepStrictEqual(c.form, form)) throw new Error(key + ': viewer must use its own grant');
    }
    let viewerBody = ok?.body;
    if (c.operation === 'createAppAuthTicketExchange') viewerBody = { ...viewerBody, ticket: '{{viewerTicket}}' };
    if (c.operation === 'verifyRecoveryCode') viewerBody = { email: 'viewer@example.test', code: '{{viewerCode}}' };
    if (c.kind === 'viewer' && ok && (c.path !== ok.path || c.raw !== ok.raw || c.replay !== ok.replay || !isDeepStrictEqual(c.body, viewerBody))) {
      throw new Error(key + ': viewer must attempt the same write');
    }
    if (c.kind === 'invalid' && ok && c.path === ok.path &&
        isDeepStrictEqual(c.headers, ok.headers) && isDeepStrictEqual(c.form, ok.form) && c.raw === ok.raw && c.replay === ok.replay && isDeepStrictEqual(c.body, ok.body)) {
      throw new Error(key + ': duplicate valid input');
    }
  }
  return [...missing].sort();
}

if (import.meta.main) {
  const { scenarios } = await import('./scenarios.mjs');
  const missing = coverage(scenarios);
  const groups = new Set(missing.map((key) => key.split('/')[0]));
  console.log(`${operations.length - groups.size}/${operations.length} operations complete, ${scenarios.length} cases, ${missing.length} missing`);
  if (missing.length) {
    console.log(missing.join('\n'));
    process.exitCode = 1;
  }
}
