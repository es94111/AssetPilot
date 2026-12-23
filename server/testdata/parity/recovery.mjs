import assert from 'node:assert/strict';

// 復原前仍有效的憑證。owner 兩種都有，viewer 只有 API Token；另外各有已過期和已撤銷的，不能算進去。
const grants = { owner: { tokens: 2, connections: 3 }, viewer: { tokens: 1, connections: 0 } };

export function seedGrants(db) {
  const later = Date.now() + 86400000;
  for (const [role, { tokens, connections }] of Object.entries(grants)) {
    const token = (id, expires, revoked) => db.run(
      `INSERT INTO api_tokens (id,user_id,name,token_hash,created_at,expires_at,revoked_at) VALUES (?,?,'復原測試',?,1,?,?)`,
      [`${role}-api-${id}`, role, `${role}-api-${id}`, expires, revoked]);
    for (let i = 0; i < tokens; i++) token(i, i ? later : 0, 0);
    token('expired', 1, 0);
    token('revoked', 0, 7);
    const oauth = (id, client, expires, revoked) => db.run(
      `INSERT INTO mcp_oauth_tokens (token_hash,token_type,family_id,user_id,client_id,client_name,resource,scope,issued_at,expires_at,revoked_at)
       VALUES (?,'refresh',?,?,?,'復原測試','local','mcp:read',1,?,?)`, [`${role}-oauth-${id}`, id, role, client, expires, revoked]);
    oauth('expired', 'old', 1, 0);
    oauth('revoked', 'old', later, 7);
    if (!connections) continue;
    // 一組手動憑證，加上兩個 AI 工具。同一個工具有兩個權杖，只算一個連線。
    for (const [id, expires] of [['live', 0], ['expired', 1]]) {
      db.run(`INSERT INTO mcp_credentials (id,user_id,name,token_hash,created_at,expires_at) VALUES (?,?,'復原測試',?,1,?)`,
        [`${role}-mcp-${id}`, role, `${role}-mcp-${id}`, expires]);
    }
    for (const [id, client] of [['1', 'first'], ['2', 'first'], ['3', 'second']]) oauth(id, client, later, 0);
    db.run(`INSERT INTO mcp_oauth_authorization_codes (code_hash,user_id,client_id,client_name,redirect_uri,code_challenge,resource,scope,created_at,expires_at)
            VALUES (?,?,'third','復原測試','local','local','local','mcp:read',1,?)`, [role + '-code', role, later]);
    db.run(`INSERT INTO mcp_oauth_connections (user_id,client_id,client_name,first_connected_at,last_used_at) VALUES (?,'first','復原測試',1,1)`, [role]);
  }
}

export async function verifyRecovery(db) {
  for (const [role, prior] of [['owner', 2], ['viewer', 1]]) {
    const result = await db.query(`SELECT
      (SELECT count(*) FROM account_recovery_sessions WHERE user_id=$1 AND consumed_at > 0) AS consumed,
      (SELECT count(*) FROM account_recovery_codes WHERE user_id=$1 AND used_at > 0) AS used,
      (SELECT count(*) FROM account_recovery_codes WHERE user_id=$1 AND revoked_at > 0) AS revoked,
      (SELECT count(*) FROM passkey_credentials WHERE user_id=$1) AS credentials,
      (SELECT count(*) FROM login_sessions WHERE user_id=$1 AND revoked_at > 0) AS old,
      (SELECT count(*) FROM login_sessions WHERE user_id=$1 AND revoked_at = 0) AS current,
      (SELECT count(*) FROM api_tokens WHERE user_id=$1 AND revoked_at > 7) AS tokens,
      (SELECT count(*) FROM api_tokens WHERE user_id=$1 AND revoked_at = 0 AND expires_at <> 1)
        + (SELECT count(*) FROM mcp_credentials WHERE user_id=$1 AND revoked_at = 0 AND expires_at <> 1)
        + (SELECT count(*) FROM mcp_oauth_tokens WHERE user_id=$1 AND revoked_at = 0 AND expires_at <> 1)
        + (SELECT count(*) FROM mcp_oauth_authorization_codes WHERE user_id=$1 AND consumed_at = 0)
        + (SELECT count(*) FROM mcp_oauth_connections WHERE user_id=$1) AS live`, [role]);
    assert.deepEqual(result.rows, [{ consumed: '1', used: '1', revoked: '9', credentials: '1', old: String(prior), current: '1',
      tokens: String(grants[role].tokens), live: '0' }]);
  }
}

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
        expect: { '/user/id': role, '/currentLogin/loginMethod': 'passkey', '/removedPasskeys': 0,
          '/revokedApiTokens': grants[role].tokens, '/revokedAiConnections': grants[role].connections } } : { body: {} }) });
  }
}
