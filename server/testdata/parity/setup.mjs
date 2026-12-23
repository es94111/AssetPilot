// An instance with a ledger member is necessarily initialized. Run the
// viewer writes on an initialized pair, and first-run requests on an empty pair.
export function setup(cases) {
  const identity = { email: 'first@example.test', displayName: '初始測試', token: '{{setupToken}}' };
  const challenge = 'createSetupPasskeyChallenge';
  const register = 'createSetupPasskeyRegister';
  function add(operation, kind, expectStatus, fields) {
    const headers = { Origin: 'https://example.test' };
    if (kind === 'viewer') {
      headers.Cookie = 'authToken={{viewerToken}}';
      headers['X-Ledger-Id'] = '{{ledger}}';
    }
    cases.push({ name: operation + '/' + kind, operation, kind, headers, method: 'POST', expectStatus,
      path: '/api/setup/passkey/' + (operation === challenge ? 'challenge' : 'register'), ...fields });
  }
  add(challenge, 'anonymous', 401, { body: {} });
  add(challenge, 'invalid', 400, { body: { ...identity, email: 'invalid' } });
  add(challenge, 'success', 200, { body: identity, issued: 'challenge',
    save: { ownerChallengeKey: '/key', ownerChallenge: '/challenge', firstUser: '/user/id' },
    expect: { '/user/name': identity.email, '/user/displayName': identity.displayName } });
  add(register, 'anonymous', 400, { body: {} });
  add(register, 'invalid', 400, { body: { ...identity, registration: {}, challengeKey: 'missing' } });
  add(register, 'success', 200, { passkey: 'owner', save: { firstLogin: '/currentLogin/id' },
    expect: { '/user/id': '{{firstUser}}', '/user/email': identity.email, '/user/isSuperAdmin': true } });
  const closed = { '/error': '系統已完成初始化' };
  add(challenge, 'viewer', 404, { body: identity, expect: closed });
  add(register, 'viewer', 404, { passkey: 'viewer', expect: closed });
}
