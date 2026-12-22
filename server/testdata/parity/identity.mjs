import { push } from './push.mjs';

// All changes affect synthetic accounts in this suite's two disposable databases.
export function identity(cases, group) {
  for (const [operation, path, issued] of [
    ['getAppIntegrityNonce', '/api/app/integrity/nonce', 'nonce'],
    ['authGoogleState', '/api/auth/google/state', 'google'],
    ['getAuthAppleState', '/api/auth/apple/state', 'apple'],
    ['getPasskeyChallenge', '/api/auth/passkey/challenge', 'challenge'],
  ]) {
    for (const kind of ['anonymous', 'invalid', 'success']) {
      const headers = kind === 'anonymous' ? {} : { Cookie: kind === 'invalid' ? 'authToken=invalid-test-session' : 'authToken={{ownerToken}}' };
      const link = issued === 'apple' && kind !== 'anonymous';
      const protectedPath = ['nonce', 'apple'].includes(issued);
      const expectStatus = (protectedPath && kind === 'anonymous') || (link && kind === 'invalid') ? 401 : 200;
      cases.push({ operation, method: 'GET', path: path + (link ? '?flow=link' : ''), headers, kind, name: operation + '/' + kind,
        expectStatus, ...(expectStatus === 200 ? { issued } : {}) });
    }
  }
  group('getPasskeyRegisterChallenge', 'GET', '/api/account/passkey/challenge', {
    anonymous: 401, invalid: { invalidSession: true, status: 401 }, status: 200, issued: 'challenge',
  });
  const ticket = '/api/app/auth-ticket';
  const deviceNonce = 'parity-local-handoff';
  group('createAppAuthTicket', 'POST', ticket + '?deviceNonce=' + deviceNonce, {
    anonymous: 401, viewer: 200, invalid: { path: ticket, status: 400 }, status: 200, issued: 'ticket',
    save: { ownerTicket: '/ticket' }, viewerSave: { viewerTicket: '/ticket' },
  });
  const exchange = 'createAppAuthTicketExchange';
  for (const kind of ['anonymous', 'invalid', 'viewer', 'success']) {
    const role = kind === 'viewer' ? 'viewer' : 'owner';
    const authorized = kind === 'success' || kind === 'viewer';
    const headers = { Origin: 'https://example.test' };
    if (kind !== 'anonymous') headers.Cookie = 'authToken={{' + role + 'Token}}';
    if (kind === 'viewer') headers['X-Ledger-Id'] = '{{ledger}}';
    cases.push({ name: exchange + '/' + kind, operation: exchange, method: 'POST', path: ticket + '/exchange', headers, kind,
      body: authorized ? { ticket: '{{' + role + 'Ticket}}', deviceNonce } : kind === 'anonymous' ? {} : { ticket: 'invalid', deviceNonce },
      expectStatus: authorized ? 200 : 401, ...(authorized ? {
        save: { [role + 'Login']: '/currentLogin/id' }, expect: { '/user/id': role, '/currentLogin/loginMethod': 'passkey' },
      } : {}) });
  }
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
        save: { recoveryKey: '/key', recoveryChallenge: '/challenge' } } : {}) });
  }
  push(group);
  const success = { '/success': true };
  const remove = { anonymous: 401, viewer: 404, status: 200, expect: success };
  group('renamePasskey', 'PUT', '/api/account/passkey/local-key-1', {
    ...remove, body: { deviceName: '測試手機' }, invalid: { body: { deviceName: ' ' }, status: 400 },
  });
  for (const [op, path, id] of [['deletePasskey', '/api/account/passkey/', 1], ['deletePasskeysId', '/api/passkeys/', 2]]) {
    group(op, 'DELETE', path + 'local-key-' + id, { ...remove, invalid: { path: path + 'unknown', status: 404 } });
  }
  const unlink = { anonymous: 401, viewer: 400, invalid: { invalidSession: true, status: 401 }, status: 200, expect: success };
  group('createAccountUnlinkApple', 'POST', '/api/account/unlink-apple', unlink);
  group('unlinkGoogle', 'POST', '/api/account/unlink-google', unlink);
  group('deleteAccountSettingsGoogle', 'DELETE', '/api/account/settings/google', { ...unlink, role: 'guest', expect: { '/ok': true } });
  for (const [op, method, path, role] of [
    ['deleteAccount', 'POST', '/api/account/delete', 'guest'],
    ['deleteAccountSettingsDelete', 'DELETE', '/api/account/settings/delete', 'disposable'],
  ]) {
    group(op, method, path, { role, anonymous: 401, viewer: 400, invalid: { body: {}, status: 400 },
      body: { confirmEmail: role + '@example.test' }, status: 200, expect: success });
  }
  group('authLogout', 'POST', '/api/auth/logout', {
    anonymous: 200, viewer: 200, invalid: { invalidSession: true, status: 200 }, status: 200, expect: { '/ok': true },
  });
}
