import { randomBytes } from 'node:crypto';

export function createProviders() {
  // Node 參考站的 Apple 登入已退役。此雙站測試保留 Google 提供者，Apple 由 Go 專項驗證。
  return {
    PARITY_PROVIDERS: '1',
    CLOUDFLARE_TURNSTILE_SITE_KEY: 'local-site', CLOUDFLARE_TURNSTILE_SECRET_KEY: randomBytes(24).toString('hex'),
    GOOGLE_CLIENT_ID: 'test-local-id', GOOGLE_CLIENT_SECRET: randomBytes(24).toString('hex'),
  };
}

export async function providerResponse(request, record, reject) {
  const url = new URL(request.url);
  if (url.href === 'https://challenges.cloudflare.com/turnstile/v0/siteverify' && request.method === 'POST') {
    const form = await request.formData();
    const receipt = form.get('response');
    if (form.get('secret') !== process.env.CLOUDFLARE_TURNSTILE_SECRET_KEY ||
        !/^local-google-(viewer|owner|other)$/.test(receipt)) return reject();
    record(receipt);
    return Response.json({ success: true, action: 'login', hostname: 'example.test' });
  }
  // other 是另一個 Google 帳號，信箱和 owner 相同。
  for (const role of ['viewer', 'owner', 'other']) {
    const profile = { email: (role === 'other' ? 'owner' : role) + '@example.test', sub: 'google-' + role, name: role, email_verified: true };
    if (url.href === 'https://oauth2.googleapis.com/tokeninfo?id_token=local-' + role && request.method === 'GET') {
      record('link-' + role);
      return Response.json({ ...profile, aud: 'test-local-id' });
    }
    if (url.href === 'https://www.googleapis.com/oauth2/v3/userinfo' && request.method === 'GET' &&
        request.headers.get('authorization') === 'Bearer local-' + role) {
      record('profile-' + role);
      return Response.json(profile);
    }
  }
  if (url.href === 'https://oauth2.googleapis.com/token' && request.method === 'POST') {
    const form = new URLSearchParams(await request.text());
    const role = form.get('code')?.match(/^local-(viewer|owner|other)$/)?.[1];
    if (role && form.get('client_id') === 'test-local-id' && form.get('client_secret') === process.env.GOOGLE_CLIENT_SECRET &&
        form.get('redirect_uri') === 'https://example.test/app/google-callback' && form.get('grant_type') === 'authorization_code') {
      record('exchange-' + role);
      return Response.json({ access_token: 'local-' + role, id_token: 'test-identity' });
    }
  }
  return reject();
}

export function providers(cases) {
  for (const [operation, path] of [
    ['linkGoogle', '/api/account/link-google'], ['authGoogle', '/api/auth/google'],
  ]) {
    const login = path.startsWith('/api/auth/');
    for (const kind of ['anonymous', 'invalid', 'viewer', 'success']) {
      const role = kind === 'viewer' ? 'viewer' : 'owner';
      const headers = { Origin: 'https://example.test' };
      if (kind !== 'anonymous') headers.Cookie = 'authToken={{' + role + 'Token}}';
      if (kind === 'viewer') headers['X-Ledger-Id'] = '{{ledger}}';
      const request = { name: operation + '/' + kind, operation, kind, method: 'POST', path, headers };
      if (kind === 'anonymous' || kind === 'invalid') {
        cases.push({ ...request, expectStatus: kind === 'anonymous' && !login ? 401 : 400,
          body: kind === 'anonymous' ? {} : login ? { code: 'invalid', redirect_uri: 'bad' } : { state: 'absent' } });
        continue;
      }
      const email = role + '@example.test';
      const details = login ? { save: { [operation + role]: '/currentLogin/id' },
        expect: { '/user/id': role, '/user/email': email, '/currentLogin/loginMethod': 'google' } }
        : { expect: { '/success': true, '/googleEmail': email } };
      cases.push({ ...request, provider: role, expectStatus: 200, ...details });
    }
  }
}

export function withProviderState(operation, request) {
  if (operation === 'linkGoogle') {
    // viewer 走網頁的授權碼，owner 走 App 的 credential，再試著換成另一個 Google 帳號。
    if (request.provider === 'viewer') return withState(request, '?purpose=link');
    const again = (name, provider, rest) => ({ name: operation + '/' + name, method: 'POST', path: request.path, headers: request.headers, provider, ...rest });
    return [request,
      ...withState(again('login-state', 'owner', { expectStatus: 400, expect: { '/code': 'state_mismatch' } })),
      ...withState(again('already-linked', 'other', { expectStatus: 409, expect: { '/code': 'google_already_linked' } }), '?purpose=link')];
  }
  const pair = withState(request);
  if (request.provider !== 'owner') return pair;
  return [...pair, ...withState({ name: operation + '/mismatch', method: 'POST', path: request.path, headers: { Origin: 'https://example.test' },
    provider: 'other', expectStatus: 409, expect: { '/code': 'google_account_mismatch' } })];
}

function withState(request, query = '') {
  return [{ name: request.name + '/state', method: 'GET', headers: request.headers,
    path: '/api/auth/google/state' + query, issued: 'google', expectStatus: 200,
    save: { providerState: '/state', providerBinding: '/bindingToken' } }, request];
}
