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
  return [{ method: 'GET', path, name: request.name + '/challenge', headers: request.headers, expectStatus: 200,
    issued: 'challenge', save: { [role + 'ChallengeKey']: '/key', [role + 'Challenge']: '/challenge' } }, request];
}
