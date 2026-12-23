import { createHash, randomBytes } from 'node:crypto';

// Complete a public-client PKCE grant for each member in the two synthetic databases.
// Never follow the callback or send these ephemeral tokens outside the local test.
export function oauth(cases) {
  const origin = 'https://example.test';
  const callback = 'https://consumer.example.test/callback';
  const resource = origin + '/api/mcp';
  const verifier = randomBytes(32).toString('base64url');
  const challenge = createHash('sha256').update(verifier).digest('base64url');
  function route(operation, method, path, definitions) {
    for (const [kind, { expectStatus, headers, ...rest }] of Object.entries(definitions)) {
      const identity = kind === 'anonymous' ? {} : { Cookie: kind === 'viewer' ? 'authToken={{viewerToken}}' : 'authToken={{ownerToken}}' };
      if (kind === 'viewer') identity['X-Ledger-Id'] = '{{ledger}}';
      cases.push({ operation, kind, name: operation + '/' + kind, method, path, expectStatus,
        headers: { Origin: '{{base}}', ...identity, ...headers }, ...rest });
    }
  }
  for (const [name, path] of [['Register', 'register'], ['Token', 'token'], ['Revoke', 'revoke']]) {
    route('optionsOauth' + name, 'OPTIONS', '/api/oauth/' + path, {
      anonymous: { expectStatus: 204, headers: { Origin: 'https://consumer.example.test' } },
      invalid: { expectStatus: 204, headers: { 'Access-Control-Request-Method': 'bad' } },
      success: { expectStatus: 204, headers: { 'Access-Control-Request-Method': 'POST' } },
    });
  }
  const metadata = { client_name: 'Parity', redirect_uris: [callback], grant_types: ['authorization_code'],
    response_types: ['code'], scope: 'mcp:read', token_endpoint_auth_method: 'none' };
  const register = (key) => ({ body: metadata, expectStatus: 201, issued: 'oauth-client',
    save: { [key]: '/client_id' }, expect: { '/token_endpoint_auth_method': 'none', '/redirect_uris/0': callback } });
  route('createOauthRegister', 'POST', '/api/oauth/register', {
    anonymous: register('publicClient'), viewer: register('viewerClient'),
    invalid: { expectStatus: 400, body: { ...metadata, redirect_uris: [] } }, success: register('client'),
  });
  const common = { client_id: '{{client}}', redirect_uri: callback, resource };
  const consent = { ...common, decision: 'allow', response_type: 'code', scope: 'mcp:read', state: 'request + state',
    code_challenge_method: 'S256', code_challenge: challenge };
  const authorize = (role) => ({ form: consent, expectStatus: 200, issued: 'oauth-code', save: { [role + 'Code']: '/code' } });
  route('createOauthAuthorize', 'POST', '/api/oauth/authorize', {
    anonymous: { form: consent, expectStatus: 401 }, viewer: authorize('viewer'),
    invalid: { form: { ...consent, redirect_uri: callback + '/other' }, expectStatus: 400 }, success: authorize('owner'),
  });
  const grant = { ...common, grant_type: 'authorization_code', code_verifier: verifier };
  const exchange = (role) => ({
    form: { ...grant, code: '{{' + role + 'Code}}' }, expectStatus: 200, issued: 'oauth-access',
    save: { [role + 'Access']: '/access_token' }, expect: { '/scope': 'mcp:read', '/token_type': 'Bearer' },
  });
  route('createOauthToken', 'POST', '/api/oauth/token', {
    anonymous: { form: grant, expectStatus: 400 }, viewer: exchange('viewer'),
    invalid: { form: { ...grant, grant_type: 'invalid' }, expectStatus: 400 }, success: exchange('owner'),
  });
  const permissions = { allowCreate: false, allowUpdateNote: false };
  route('setMcpOAuthConnectionPermissions', 'PATCH', '/api/user/mcp-oauth-connections/{{client}}', {
    anonymous: { body: permissions, expectStatus: 401 }, viewer: { body: permissions, expectStatus: 200 },
    invalid: { body: { allowCreate: 'bad' }, expectStatus: 400 }, success: { body: permissions, expectStatus: 200,
      expect: { '/connection/clientId': '{{client}}', '/connection/allowCreate': false } },
  });
  const mcp = (role) => ({ Origin: origin, Authorization: 'Bearer {{' + role + 'Access}}', Accept: 'application/json, text/event-stream' });
  const denied = { headers: { Origin: 'https://unknown.example.test' }, expectStatus: 403 };
  route('optionsMcp', 'OPTIONS', '/api/mcp', {
    anonymous: { expectStatus: 204, headers: { Origin: origin } }, invalid: denied,
    success: { expectStatus: 204, headers: { Origin: origin, 'Access-Control-Request-Method': 'POST' } },
  });
  for (const [op, method] of [['getMcp', 'GET'], ['deleteMcp', 'DELETE']]) {
    route(op, method, '/api/mcp', {
      anonymous: { headers: { Origin: origin }, expectStatus: 401 }, invalid: denied,
      ...(method === 'DELETE' ? { viewer: { headers: mcp('viewer'), expectStatus: 405 } } : {}),
      success: { headers: mcp('owner'), expectStatus: 405, expect: { '/error': 'Method Not Allowed' } },
    });
  }
  const init = { jsonrpc: '2.0', id: 7, method: 'initialize',
    params: { protocolVersion: '2025-03-26', capabilities: {}, clientInfo: { name: 'parity', version: '1' } } };
  const initialize = (role) => ({ body: init, headers: mcp(role), expectStatus: 200,
    expect: { '/id': 7, '/jsonrpc': '2.0', '/result/protocolVersion': '2025-03-26' } });
  route('createMcp', 'POST', '/api/mcp', {
    anonymous: { body: init, headers: { Origin: origin }, expectStatus: 401 }, invalid: { ...denied, body: init },
    viewer: initialize('viewer'), success: initialize('owner'),
  });
  const revoke = (role) => ({ expectStatus: 200, expectEmpty: true, form: { client_id: '{{client}}', token: '{{' + role + 'Access}}' } });
  route('createOauthRevoke', 'POST', '/api/oauth/revoke', {
    anonymous: { form: { client_id: '{{client}}' }, expectStatus: 400 },
    invalid: { form: { token: 'invalid', client_id: 'unregistered' }, expectStatus: 401 },
    viewer: revoke('viewer'), success: revoke('owner'),
  });
}
