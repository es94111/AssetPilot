import { generateKeyPairSync, randomBytes } from 'node:crypto';

// Ephemeral test issuer for one isolated pair. The signing material is sent
// to the driver over stdin only. The Next.js verifier gets the public JWKS.
export function createProviders(inputs) {
  const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  inputs.fixtureSigner = privateKey.export({ type: 'pkcs8', format: 'der' }).toString('base64');
  return {
    PARITY_JWKS: JSON.stringify({ keys: [{ ...publicKey.export({ format: 'jwk' }), kid: 'fixture', alg: 'RS256', use: 'sig' }] }),
    APPLE_JWKS_URL: 'https://identity.example.test/keys', APPLE_CLIENT_ID: 'example.test.parity',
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
        !/^local-(google|apple)-(viewer|owner)$/.test(receipt)) return reject();
    record(receipt);
    return Response.json({ success: true, action: 'login', hostname: 'example.test' });
  }
  if (url.href === 'https://identity.example.test/keys' && request.method === 'GET') {
    record('jwks');
    return Response.json(JSON.parse(process.env.PARITY_JWKS));
  }
  for (const role of ['viewer', 'owner']) {
    const profile = { email: role + '@example.test', sub: 'google-' + role, name: role, email_verified: true };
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
    const role = form.get('code')?.match(/^local-(viewer|owner)$/)?.[1];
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
    ['createAccountLinkApple', '/api/account/link-apple'], ['createAuthApple', '/api/auth/apple'],
  ]) {
    const apple = operation.endsWith('Apple');
    const login = path.startsWith('/api/auth/');
    for (const kind of ['anonymous', 'invalid', 'viewer', 'success']) {
      const role = kind === 'viewer' ? 'viewer' : 'owner';
      const headers = { Origin: 'https://example.test' };
      if (kind !== 'anonymous') headers.Cookie = 'authToken={{' + role + 'Token}}';
      if (kind === 'viewer') headers['X-Ledger-Id'] = '{{ledger}}';
      const request = { name: operation + '/' + kind, operation, kind, method: 'POST', path, headers };
      if (kind === 'anonymous' || kind === 'invalid') {
        cases.push({ ...request, expectStatus: kind === 'anonymous' && operation !== 'authGoogle' ? 401 : 400,
          body: kind === 'anonymous' ? {} : login && !apple ? { code: 'invalid', redirect_uri: 'bad' } : { state: 'absent' } });
        continue;
      }
      const email = role + '@example.test';
      const details = login ? { save: { [operation + role]: '/currentLogin/id' },
        expect: { '/user/id': role, '/user/email': email, '/currentLogin/loginMethod': apple ? 'apple' : 'google' } }
        : { expect: apple ? { '/success': true, '/appleEmail': email, '/appleId': 'apple-' + role }
          : { '/success': true, '/googleEmail': email } };
      cases.push({ ...request, provider: role, expectStatus: 200, ...details });
    }
  }
}

export function withProviderState(operation, request) {
  if (operation === 'linkGoogle') return [request];
  const apple = operation.endsWith('Apple');
  const provider = apple ? 'apple' : 'google';
  const query = operation === 'createAccountLinkApple' ? '?flow=link' : '';
  return [{ name: request.name + '/state', method: 'GET', headers: request.headers,
    path: '/api/auth/' + provider + '/state' + query, issued: provider, expectStatus: 200,
    save: { providerState: '/state', providerBinding: '/bindingToken', ...(apple ? { providerNonce: '/nonce' } : {}) } }, request];
}
