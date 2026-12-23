// A fresh HTTP challenge is a prerequisite for each member's ceremony.
// Only the two POST operations count here. Challenge endpoints have their
// own independent coverage in the identity suite.
export function passkeys(cases) {
  for (const [operation, path] of [
    ['registerPasskey', '/api/account/passkey/register'], ['passkeyLogin', '/api/auth/passkey/login'],
  ]) {
    const register = operation === 'registerPasskey';
    for (const kind of ['anonymous', 'invalid', 'viewer', 'success']) {
      const role = kind === 'viewer' ? 'viewer' : 'owner';
      const headers = { Origin: 'https://example.test' };
      if (kind !== 'anonymous') headers.Cookie = 'authToken={{' + role + 'Token}}';
      if (kind === 'viewer') headers['X-Ledger-Id'] = '{{ledger}}';
      const ready = kind === 'viewer' || kind === 'success';
      cases.push({ operation, kind, headers, method: 'POST', path, name: operation + '/' + kind,
        expectStatus: ready ? 200 : register && kind === 'anonymous' ? 401 : 400,
        ...(ready ? { passkey: role, save: register ? { [role + 'Credential']: '/id' } : { [role + 'Login']: '/currentLogin/id' },
          expect: register ? { '/success': true } : { '/user/id': role, '/currentLogin/loginMethod': 'passkey' } }
          : { body: kind === 'anonymous' ? {} : { challengeKey: 'invalid' } }) });
    }
  }
}

export function withChallenge(operation, request) {
  const role = request.passkey;
  if (operation === 'createSetupPasskeyRegister' && role === 'owner') return [request];
  if (operation === 'completeRecovery') {
    if (role === 'owner') return [request]; // getRecoveryChallenge/success
    return [{ method: 'GET', path: '/api/auth/recovery/challenge', name: request.name + '/challenge', headers: request.headers,
      expectStatus: 200, issued: 'challenge', expect: { '/user/id': role },
      save: { viewerChallengeKey: '/key', viewerChallenge: '/challenge' } }, request];
  }
  const path = operation !== 'passkeyLogin' ? '/api/account/passkey/challenge' : '/api/auth/passkey/challenge';
  // owner 登記之後就有 Passkey，登入超過五分鐘的那一次要先重新驗證。
  const headers = { Origin: 'https://example.test', Cookie: 'authToken={{staleToken}}' };
  const refused = { '/reauthRequired': true, '/reauth': 'passkey' };
  const stale = operation !== 'registerPasskey' || role !== 'owner' ? [] : [
    { method: 'GET', path, name: operation + '/stale-challenge', headers, expectStatus: 200, issued: 'challenge',
      expect: { '/reauth': 'passkey' }, save: { staleKey: '/key' } },
    { method: 'POST', path: request.path, name: operation + '/stale-register', headers, expectStatus: 403, expect: refused,
      body: { registration: { id: 'x' }, challengeKey: '{{staleKey}}' } },
    { method: 'POST', path: request.path, name: operation + '/stale-confirm', headers, expectStatus: 400, expect: refused,
      body: { authentication: { id: 'x' }, challengeKey: 'unknown' } },
    { method: 'GET', path: '/api/auth/google/state?purpose=link', name: operation + '/stale-google', headers, expectStatus: 200,
      issued: 'google', expect: { '/reauth': 'passkey' } },
  ];
  return [{ method: 'GET', path, name: request.name + '/challenge', headers: request.headers, expectStatus: 200,
    issued: 'challenge', save: { [role + 'ChallengeKey']: '/key', [role + 'Challenge']: '/challenge' } }, request, ...stale];
}
