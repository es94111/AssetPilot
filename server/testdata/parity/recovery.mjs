export function recovery(cases, group) {
  group('generateRecoveryCodes', 'POST', '/api/account/recovery-codes', {
    anonymous: 401, viewer: 200, invalid: { invalidSession: true, status: 401 }, status: 200,
    issued: 'recovery-codes', save: { ownerCode: '/codes/0' }, viewerSave: { viewerCode: '/codes/0' },
    expect: { '/remaining': 10, '/total': 10, '/generated': true },
  });
  for (const kind of ['anonymous', 'invalid', 'viewer', 'success']) {
    const role = kind === 'viewer' ? 'viewer' : 'owner';
    const valid = kind === 'success' || kind === 'viewer';
    const headers = { Origin: 'https://example.test' };
    if (kind !== 'anonymous') headers.Cookie = 'authToken={{' + role + 'Token}}';
    if (kind === 'viewer') headers['X-Ledger-Id'] = '{{ledger}}';
    cases.push({ name: 'verifyRecoveryCode/' + kind, operation: 'verifyRecoveryCode', method: 'POST', path: '/api/auth/recovery/verify',
      kind, headers, expectStatus: valid ? 200 : 401,
      body: valid ? { email: role + '@example.test', code: '{{' + role + 'Code}}' } : kind === 'anonymous' ? {} : { code: 'short' },
      ...(valid ? { issued: 'recovery-session', save: { [role + 'Recovery']: '@recoveryToken' },
        expect: { '/success': true, '/expiresInSeconds': 600 } } : {}) });
  }
  for (const kind of ['anonymous', 'invalid', 'success']) {
    const valid = kind === 'success';
    cases.push({ name: 'getRecoveryChallenge/' + kind, operation: 'getRecoveryChallenge', method: 'GET', path: '/api/auth/recovery/challenge',
      kind, headers: kind === 'anonymous' ? {} : { Cookie: 'recoveryToken=' + (valid ? '{{ownerRecovery}}' : 'expired') },
      expectStatus: valid ? 200 : 401, ...(valid ? { issued: 'challenge', expect: { '/user/id': 'owner' },
        save: { ownerChallengeKey: '/key', ownerChallenge: '/challenge' } } : {}) });
  }
  // Completing recovery revokes all prior sessions. Isolate this from logout
  // and account settings tests so they still have live credentials.
  for (const kind of ['anonymous', 'invalid', 'viewer', 'success']) {
    const role = kind === 'viewer' ? 'viewer' : 'owner';
    const headers = { Origin: 'https://example.test' };
    if (kind !== 'anonymous') headers.Cookie = 'authToken={{' + role + 'Token}}; recoveryToken={{' + role + 'Recovery}}';
    if (kind === 'viewer') headers['X-Ledger-Id'] = '{{ledger}}';
    const valid = kind === 'viewer' || kind === 'success';
    cases.push({ name: 'completeRecovery/' + kind, operation: 'completeRecovery', kind, headers,
      method: 'POST', path: '/api/auth/recovery/complete', expectStatus: valid ? 200 : kind === 'anonymous' ? 401 : 400,
      ...(valid ? { passkey: role, save: { [role + 'Login']: '/currentLogin/id' },
        expect: { '/user/id': role, '/currentLogin/loginMethod': 'passkey', '/removedPasskeys': 0 } } : { body: {} }) });
  }
}
