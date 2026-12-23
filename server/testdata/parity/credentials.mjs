// Ledger viewers may create credentials for their own accounts. They cannot
// change or revoke another user's credentials. All values die with this fixture.
export function credentials(group) {
  const create = { status: 201, anonymous: 401, viewer: 201 };
  const edit = { status: 200, anonymous: 401, viewer: 404 };
  const bad = (body) => ({ body, status: 400 });
  const missing = (path) => ({ path: path + '/missing', status: 404 });
  const tokens = '/api/user/api-tokens';
  const dates = ['/token/createdAt', '/token/expiresAt'];
  group('createUserApiTokens', 'POST', tokens, {
    ...create, issued: 'api', body: { name: '測試讀取', scopes: ['transactions:read'] },
    invalid: bad({ name: '測試讀取', scopes: ['invalid'] }), timestamps: dates,
    save: { tokenId: '/token/id', tokenPrefix: '/token/prefix' },
    viewerSave: { viewerTokenId: '/token/id', viewerPrefix: '/token/prefix' },
    expect: { '/token/status': 'active', '/token/scopes/0': 'transactions:read' },
  });
  group('deleteUserApiTokensId', 'DELETE', tokens + '/{{tokenId}}', {
    ...edit, invalid: missing(tokens), timestamps: dates, expect: { '/success': true, '/token/status': 'revoked',
      '/token/id': '{{tokenId}}', '/token/prefix': '{{tokenPrefix}}' },
  });
  const mcp = '/api/user/mcp-credentials';
  group('createUserMcpCredentials', 'POST', mcp, {
    ...create, issued: 'mcp', body: { name: '合成連線' }, invalid: bad({ name: '' }),
    save: { mcpId: '/credential/id' }, viewerSave: { viewerMcp: '/credential/id' },
    timestamps: ['/credential/createdAt'], expect: { '/credential/allowCreate': false },
  });
  group('setMcpCredentialPermissions', 'PATCH', mcp + '/{{mcpId}}', {
    ...edit, body: { allowUpdateNote: true }, invalid: bad({ allowUpdateNote: 'bad' }),
    timestamps: ['/credential/createdAt'], expect: { '/credential/allowUpdateNote': true, '/credential/allowCreate': false },
  });
  group('deleteUserMcpCredentialsId', 'DELETE', mcp + '/{{mcpId}}', {
    ...edit, invalid: missing(mcp), expect: { '/success': true },
  });
  group('getV1Webhooks', 'GET', '/api/v1/webhooks', {
    status: 200, anonymous: 401, invalid: { invalidSession: true, status: 401 }, expect: { '/subscriptions': [] },
  });
  group('getV1WebhookDeliveries', 'GET', '/api/v1/webhooks/deliveries?limit=5', {
    status: 200, anonymous: 401, invalid: { path: '/api/v1/webhooks/deliveries?limit=0', status: 400 },
    expect: { '/deliveries': [] },
  });
  // Place these after transaction mutations. No event is sent to a subscriber.
  for (const api of [false, true]) {
    const key = api ? 'apiHook' : 'userHook';
    const path = api ? '/api/v1/webhooks' : '/api/user/webhooks';
    const detail = path + '/{{' + key + '}}';
    const url = 'https://events.example.test/' + key;
    const timestamps = ['/subscription/createdAt', '/subscription/updatedAt'];
    group(api ? 'createV1Webhook' : 'createUserWebhooks', 'POST', path, {
      ...create, issued: 'webhook', body: { url, events: ['transaction.created'] },
      invalid: bad({ url, events: ['not-an-event'] }), timestamps,
      save: { [key]: '/subscription/id', [key + 'Prefix']: '/subscription/secretPrefix' },
      viewerSave: { [key + 'Viewer']: '/subscription/id', [key + 'ViewerPrefix']: '/subscription/secretPrefix' },
      expect: { '/subscription/active': true, '/subscription/url': url },
    });
    group(api ? 'updateV1Webhook' : 'patchUserWebhooksId', 'PATCH', detail, {
      ...edit, body: { active: false }, invalid: bad({ active: 'invalid' }), timestamps,
      expect: { '/subscription/active': false, '/subscription/secretPrefix': '{{' + key + 'Prefix}}' },
    });
    group(api ? 'deleteV1Webhook' : 'deleteUserWebhooksId', 'DELETE', detail, {
      ...edit, invalid: missing(path), expect: { [api ? '/ok' : '/success']: true },
    });
  }
}
