// MCP 的 OAuth：網址與返回網址、用戶端描述檔、來源與資源檢查、用戶端身分、private_key_jwt。
import crypto from 'node:crypto';
import { cross, int, lib, pick, rnd, save, series } from '../cases-kit.mjs';

const core = await lib('mcpOAuthCore');
const oauth = await lib('mcpOAuth');

/** 錯誤代碼與狀態碼也要相同，所以不用 attempt。 */
const ask = (fn) => {
  try {
    return { out: fn() ?? null };
  } catch (e) {
    if (!(e instanceof core.McpOAuthError)) throw e;
    return { error: e.message, code: e.code, status: e.status };
  }
};
const mix = (list, n) => series(n, () => pick(list)).join('');

const schemes = ['https://', 'http://', 'HTTPS://', 'https:', 'https:/', 'https:\\\\', 'cursor://', 'javascript:', 'ftp://', 'file:///', 'data:', '//', ''];
const hosts = ['client.example', 'Client.EXAMPLE', 'localhost', 'LOCALHOST', '127.0.0.1', '127.1', '0x7f.1', '2130706433', '017700000001', '127.0.0.2', '10.0.0.5', '256.1.1.1',
  '1.2.3.4.5', '1.2.3.4.', '[::1]', '[0:0:0:0:0:0:0:1]', '[::ffff:127.0.0.1]', '[2001:db8::1]', '[::1', '[fe80::1%25eth0]', 'ex%61mple.com', 'a b.example', 'a_b.example', 'localhost.', 'a..b', '', '0x', '1.0x.example', 'a%00b'];
const ports = ['', '', '', ':443', ':80', ':3000', ':0080', ':65535', ':65536', ':abc', ':'];
const users = ['', '', '', '', '', 'user@', 'user:pw@', '@', ':@', 'a@b@'];
const paths = ['', '/', '/callback', '/a/../b', '/a/%2e%2E/b', '/a/./b/.', '/a/..', '/a//b', '/a b', '/中文', '/a%2Fb', '/a"<>`{}^|b', "/it's", '\\back\\slash', '/callback/'];
const queries = ['', '', '', '?', '?x=1', '?x=1&x=2&code=old', '?a b=c+d&e=%zz&中=文', "?q='\"<>", '?state=s&iss=i&error=e', '?&&=&a', '?a=~*!()'];
const hashes = ['', '', '', '', '', '#', '#frag', '#a b'];
// 主機名稱含中文時 Go 一律拒絕（和 config 的網址解析相同），不列入。
const chinese = (uri) => URL.canParse(uri) && new URL(uri).hostname.startsWith('xn--');
const address = () => {
  const uri = pick(schemes.slice(0, rnd() < 0.8 ? 3 : undefined)) + pick(users) + pick(hosts) + pick(ports) + pick(paths) + pick(queries) + pick(hashes);
  return chinese(uri) ? address() : uri;
};
const near = (uri) => rnd() < 0.3 ? uri : rnd() < 0.5 ? uri.replace(/:\d+/, '') : uri.replace(/^(\w+:\/\/[^/?#]*?)(:\d+)?(?=[/?#]|$)/, '$1:' + int(1, 65535));

const odd = ['', ' ', 'https://a.example/' + 'x'.repeat(2031), 'https://a.example/' + 'x'.repeat(2030), ' https://a.example/cb', 'https://a.example/cb\n', 'ht\ttps://a.example/cb', '\u0000https://a.example', null, 5, ['https://a.example']];
const loopbacks = cross(['http://127.0.0.1', 'http://[::1]', 'http://localhost', 'https://127.0.0.1', 'http://127.1', 'http://u@127.0.0.1'], ['', ':3000', ':80'], ['/cb', '/cb?x=1', '/other', '/cb?', '/cb#']).map((p) => p.join(''));
save('mcp-redirect-uri', [
  ...odd.map((uri) => [uri, 'https://a.example/cb']), ...loopbacks.flatMap((a) => loopbacks.map((b) => [a, b])),
  ...series(6000, () => { const uri = address(); return [uri, rnd() < 0.6 ? near(uri) : address()]; }),
].map(([uri, registered]) => {
  const values = { code: 'ap_x-_1', state: pick(['', 'a b+c&d=é', "'\"<>~*"]), iss: 'https://asset.example' };
  let href = null;
  try {
    // 和 app/api/oauth/authorize/route.ts 的 redirectWithOAuthResult 相同。
    const target = new URL(uri);
    for (const [key, value] of Object.entries(values)) if (value) target.searchParams.set(key, value);
    if (/^https?:$/.test(target.protocol) && !target.username && !target.password) href = target.href;
  } catch {}
  const matches = core.mcpRedirectUriMatches(uri, registered);
  return { uri, registered, state: values.state, valid: ask(() => core.validateMcpRedirectUri(uri)), matches, href };
}));

const good = 'https://client.example/callback';
const maybe = (chance, value) => rnd() < chance ? value() : undefined;
const url = () => pick(['https://client.example', 'https://client.example/a b?x=1', 'https://client.example/#', 'https://client.example/?', 'http://client.example', 'not a url', '', null, 5, ' https://client.example/x ', 'https://client.example/#f', 'https://u:p@client.example/']);
const metadata = () => ({
  redirect_uris: pick([[good], [good], [good], [good, good, 'http://127.0.0.1:1/cb'], [], 'x', null, [address()], [good, 5], Array(10).fill(good), Array(11).fill(good)]),
  token_endpoint_auth_method: maybe(0.6, () => pick(['none', ' NONE ', 'client_secret_basic', 'client_secret_post', 'private_key_jwt', 'private_key_jwt', 'private_key_jwt', 'tls', '', null, 5, true, ['none'], {}])),
  jwks_uri: maybe(0.6, () => rnd() < 0.6 ? 'https://client.example/keys' : url()),
  token_endpoint_auth_signing_alg: maybe(0.3, () => pick(['RS256', ' RS256 ', 'ES256', '', null, 7, 'x'.repeat(33)])),
  token_endpoint_auth_methods_supported: maybe(0.2, () => pick([['none', ' Private_Key_JWT'], ['none'], 'private_key_jwt', [1], null, []])),
  grant_types: maybe(0.3, () => pick([['authorization_code'], ['authorization_code', 'refresh_token', 'refresh_token'], ['refresh_token'], ['authorization_code', 'implicit'], [], 'authorization_code', [1], null])),
  response_types: maybe(0.2, () => pick([['code'], ['code', 'code'], ['token'], [], 'code', null, [null]])),
  scope: maybe(0.3, () => pick(['mcp:read', ' mcp:read\n mcp:read ', 'mcp:write', '', '  ', null, 0, false, ['mcp:read'], 'mcp:read mcp:write', '\u3000mcp:read\ufeff'])),
  client_name: maybe(0.7, () => pick(['測試工具', ' 工具 ', '', '  ', '🌕'.repeat(50), '🌕'.repeat(51), 'x'.repeat(100), 'x'.repeat(101), null, 5, []])),
  client_uri: maybe(0.2, url), logo_uri: maybe(0.2, url),
});
const documentURL = 'https://client.example/oauth/client.json';
save('mcp-client-metadata', [null, [], 'x', 5, true, {}, ...series(8000, metadata)].map((input) => {
  const document = input && typeof input === 'object' && !Array.isArray(input)
    ? JSON.parse(JSON.stringify({ ...input, client_id: pick([documentURL, documentURL, documentURL, documentURL, 'x', null, [documentURL]]), ...(rnd() < 0.05 ? { client_secret: null } : {}) })) : input;
  return {
    input: input === null ? null : JSON.parse(JSON.stringify(input)), document,
    registered: ask(() => core.normalizeMcpOAuthClientMetadata(input === null ? null : JSON.parse(JSON.stringify(input)), { allowPrivateKeyJwt: true })),
    described: ask(() => core.validateClientIdMetadataDocument(documentURL, document)),
  };
}));

const appURLs = ['', ' ', 'https://asset.example', 'https://asset.example/some/path', ' HTTPS://Asset.Example:443 ', 'https://asset.example:8443', 'http://asset.example', 'http://localhost:3000', 'http://127.0.0.1', 'http://[::1]:3000/', 'https://u:p@asset.example', 'not a url', 'ftp://localhost', 'https://'];
const forwarded = ['', 'localhost:3000', 'asset.example', '127.0.0.1:80', 'a, b', 'evil.example/x'];
save('mcp-origin', cross(appURLs, forwarded, forwarded, ['', 'https', 'http', 'https,http'], ['production', 'development', 'test']).map(([appUrl, forwardedHost, host, proto, nodeEnv]) => {
  const headers = { 'x-forwarded-host': forwardedHost, host, 'x-forwarded-proto': proto };
  process.env.APP_URL = appUrl;
  const result = ask(() => core.getMcpOAuthUrls({ headers: { get: (name) => headers[name] || null }, requestOrigin: 'http://localhost:3000', nodeEnv }));
  delete process.env.APP_URL;
  return { appUrl, forwardedHost, host, proto, production: nodeEnv === 'production', ...result };
}));

const origins = ['', 'null', 'https://asset.example', 'https://asset.example/', 'https://ASSET.example', 'https://asset.example:443', 'http://asset.example', 'https://tool.example', 'https://tool.example:8443', 'http://localhost:3000', 'https://evil.example', 'https://asset.example.evil', 'https://u@asset.example', 'cursor://app', 'https://asset.example, https://evil.example', ' https://asset.example'];
const lists = ['', 'https://tool.example', ' https://tool.example , https://tool.example:8443', 'https://tool.example/', 'null', '*', 'cursor://app', 'bad,https://evil.example', 'https://tool.example:443', 'https://u@evil.example'];
const expected = 'https://asset.example/api/mcp';
const resources = [expected, 'HTTPS://ASSET.EXAMPLE/api/mcp', 'https://asset.example:443/api/mcp', expected + '/', expected + '?', expected + '?x', expected + '#', expected + '#x', 'https://asset.example/api/./mcp', 'https://asset.example/x/../api/mcp', 'https://asset.example/API/mcp', 'http://asset.example/api/mcp', 'https://other.example/api/mcp', 'https://u@asset.example/api/mcp', '', 'mcp', 'cursor://x#y', ' ' + expected + ' '];
const ids = [documentURL, 'https://client.example/', 'https://client.example', 'https://127.0.0.1/c.json', 'https://127.1/c.json', 'https://[::1]/c.json', documentURL + '?v=1', documentURL + '#', 'http://client.example/c.json', 'https://client.example/a/../c.json', 'https://client.example/a/%2e%2e/c.json', 'https://client.example/a/.', 'https://u@client.example/c.json', 'https://client.example:8443/c.json', 'HTTPS://client.example/c', 'https:/client.example/c', '', 'dcr-client', 'https://client.example/' + 'x'.repeat(2025), 'https://client.example/' + 'x'.repeat(2026)];
const scopes = ['', 'mcp:read', ' mcp:read ', 'mcp:read mcp:read', 'mcp:read\tmcp:write', '   ', 'MCP:READ', '\u00a0mcp:read', 'mcp:read,mcp:read'];
const ipv4 = () => pick([[10, int(0, 255)], [100, int(60, 130)], [127, 0], [169, int(253, 255)], [172, int(14, 33)], [192, pick([0, 168, 167, 1])], [198, pick([17, 18, 19, 20, 51])], [203, 0], [int(0, 255), int(0, 255)], [int(222, 226), 0]]).concat([pick([0, 2, 100, 113, int(0, 255)]), int(0, 255)]).join('.');
const ipv6 = () => pick(['::1', '::', 'fc00::1', 'fe80::1', '2001:db8::1', '2001:db8:1::', '2001:db9::1', '1fff::1', '2000::1', '3fff:ffff::1', '4000::1', '::ffff:1.1.1.1', '2606:4700:4700::1111', 'ff02::1', 'x', '1.1.1', '1.1.1.1.1', '01.1.1.1', series(8, () => int(1, 65535).toString(16)).join(':')]);
save('mcp-checks', series(5000, (i) => {
  const [origin, allowed] = [pick(origins), pick(lists)];
  const [resource, id, scope, ip] = [resources[i % resources.length], rnd() < 0.5 ? ids[i % ids.length] : address(), pick(scopes), rnd() < 0.7 ? ipv4() : ipv6()];
  const [method, challenge, verifier] = [pick(['S256', 'S256', 'S256', 'plain', 's256', '']), mix('AZaz09-_', pick([42, 43, 43, 43, 44])) + pick(['', '', '', '=', '\n']), mix('AZaz09-._~', pick([42, 43, 64, 128, 129])) + pick(['', '', '', '!', '中'])];
  const derived = ask(() => core.derivePkceChallenge(verifier));
  return {
    origin, allowed, originAllowed: core.isMcpHttpOriginAllowed(origin || null, 'https://asset.example', allowed),
    resource, resourceResult: ask(() => core.validateMcpResource(resource, expected)), id, isDocument: core.isClientIdMetadataDocumentUrl(id),
    scope, scopeResult: ask(() => core.parseMcpOAuthScopes(scope)), ip, isPublic: core.isPublicMetadataIp(ip),
    method, challenge, challengeResult: ask(() => core.validatePkceChallenge(challenge, method)), verifier, derived,
  };
}));

const text = ['', '', 'id', 'https://client.example/c', 'a:b', '秘密', 'ap_mcp_client_secret_x'];
const b64 = (s) => pick([(v) => v.toString('base64'), (v) => v.toString('base64url'), (v) => v.toString('base64').replace(/=+$/, ''), (v) => v.toString('base64') + '=x', (v) => '*' + v.toString('base64')])(Buffer.from(s));
save('mcp-client-credentials', series(4000, () => {
  const header = rnd() < 0.4 ? '' : pick(['Basic ', 'basic  ', 'BASIC\t', ' Basic ', 'Bearer ', 'Basic', 'Basic x ']) + b64(pick(text) + pick([':', ':', ':', '']) + pick(text)) + pick(['', '', ' ', ' extra']);
  const [id, secret, type, assertion] = [pick(text), rnd() < 0.6 ? '' : pick(text), rnd() < 0.7 ? '' : 'type', rnd() < 0.7 ? '' : 'a.b.c'];
  const result = ask(() => oauth.parseMcpOAuthClientCredentials(header, id || undefined, secret || undefined, type || undefined, assertion || undefined));
  return { header, id, secret, type, assertion, ...result };
}));

const pairs = series(2, () => crypto.generateKeyPairSync('rsa', { modulusLength: 2048 }));
const weak = crypto.generateKeyPairSync('rsa', { modulusLength: 1024 });
const ec = crypto.generateKeyPairSync('ec', { namedCurve: 'P-256' });
const jwk = (key, extra) => ({ ...key.publicKey.export({ format: 'jwk' }), ...extra });
const jwks = [null, 5, jwk(pairs[0], { kid: 'a', use: 'sig', alg: 'RS256' }), jwk(pairs[1], { kid: 'b' }), jwk(pairs[0], { kid: 'enc', use: 'enc' }), jwk(pairs[0], { kid: 'alg', alg: 'RS512' }),
  jwk(weak, { kid: 'weak' }), jwk(ec, { kid: 'ec' }), { kid: 'broken', kty: 'RSA' }, jwk(pairs[1], { kid: 'a' }), jwk(pairs[0], { kid: 7 })];
const [client, audience, now] = ['https://client.example/c.json', 'https://asset.example/api/oauth/token', 1_798_000_000_000];
const segment = (v) => Buffer.from(typeof v === 'string' ? v : JSON.stringify(v)).toString('base64url');
save('mcp-client-assertion', series(2500, (i) => {
  const plain = i % 5 === 0; // 其餘各有一到兩處不同
  const change = (chance, value, others) => !plain && rnd() < chance ? pick(others) : value;
  const at = now / 1000;
  const header = change(0.1, { alg: 'RS256', kid: pick(['a', 'b']) }, [{ alg: 'none', kid: 'a' }, { alg: 'RS256' }, { alg: 'HS256', kid: 'a' }, { alg: 'RS256', kid: 'missing' }, { alg: 'RS256', kid: 'enc' }, { alg: 'RS256', kid: 'alg' },
    { alg: 'RS256', kid: 'weak' }, { alg: 'RS256', kid: 'ec' }, { alg: 'RS256', kid: 'broken' }, { alg: 'RS256', kid: '7' }, { alg: 'RS256', kid: 7 }, [], 'x', '"x"']);
  const claims = {
    iss: change(0.05, client, ['x', null, [client]]), sub: change(0.05, client, ['x', undefined]),
    aud: change(0.3, audience, [[audience], ['x', audience], [], 'x', null, { 0: audience }, audience + '/']),
    exp: change(0.3, at + 300, [at + 600, at + 601, at - 59, at - 60, at - 61, String(at), undefined, null, at + 0.5]),
    iat: change(0.3, at, [undefined, null, at + 60, at + 61, at - 600, at - 601, 'x']), nbf: change(0.2, undefined, [at, null, at + 60, at + 61, 'x']),
    jti: change(0.2, 'jti-0123456789._~', ['short', 'x'.repeat(256), 'x'.repeat(257), 'x'.repeat(16) + '/', undefined, 5]),
  };
  const signer = header.kid === 'b' ? pairs[1] : header.kid === 'weak' ? weak : pairs[0];
  const input = segment(header) + '.' + change(0.03, segment(claims), ['', '****', segment('[1]'), segment('null'), segment('{')]);
  const signature = crypto.sign('RSA-SHA256', Buffer.from(input), signer.privateKey).toString('base64url');
  const assertion = input + change(0.08, '.' + signature, ['', '.', '.' + signature + '.x', '.' + signature.slice(0, -3) + (signature.endsWith('AAA') ? 'BAA' : 'AAA'), '.' + signature + '=', '.' + signature + 'x'.repeat(16384)]);
  return { claims: JSON.parse(JSON.stringify(claims)), header, $assertion: assertion, $jwks: jwks, client, audience, now,
    ...ask(() => oauth.verifyMcpOAuthClientAssertion({ assertion, clientId: client, audience, jwks: { keys: jwks }, nowMs: now })) };
}));
