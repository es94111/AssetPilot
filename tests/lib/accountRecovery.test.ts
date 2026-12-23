import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';

process.env.JWT_SECRET ||= 'test-secret-for-recovery';

const mod = await import('../../lib/accountRecovery.ts');
const challenge = await import('../../lib/passkeyChallenge.ts');

test('recovery code has >=128-bit entropy and is unique', () => {
  const a = mod.generateRecoveryCode();
  const b = mod.generateRecoveryCode();
  assert.notEqual(a, b);
  const raw = a.replace(/-/g, '');
  assert.ok(raw.length * 5 >= 128);
  assert.match(a, /^[0-9A-HJKMNP-TV-Z]{4}(-[0-9A-HJKMNP-TV-Z]{4})+$/);
});

test('normalize accepts case, separators and ambiguous characters', () => {
  const code = mod.generateRecoveryCode();
  const messy = ' ' + code.toLowerCase().replace(/-/g, ' - ') + ' ';
  assert.equal(mod.normalizeRecoveryCode(messy), mod.normalizeRecoveryCode(code));
});

test('hash is deterministic, one-way and never equals plaintext', () => {
  const code = mod.normalizeRecoveryCode(mod.generateRecoveryCode());
  const h = mod.hashRecoveryCode(code);
  assert.equal(h, mod.hashRecoveryCode(code));
  assert.notEqual(h, code);
  assert.match(h, /^[0-9a-f]{64}$/);
});

test('new recovery hashes are JWT-independent and legacy v1 hashes use their retained pepper', () => {
  const previousJwt = process.env.JWT_SECRET;
  const previousPepper = process.env.RECOVERY_CODE_LEGACY_PEPPER;
  const code = '01AB23CD45EF67GH89JKMNPQRSTVWXYZ';
  try {
    process.env.JWT_SECRET = 'legacy-jwt-secret';
    delete process.env.RECOVERY_CODE_LEGACY_PEPPER;
    const legacyHash = crypto.createHmac('sha256', process.env.JWT_SECRET)
      .update(`recovery-code:${code}`)
      .digest('hex');
    const v2Hash = mod.hashRecoveryCode(code);

    process.env.JWT_SECRET = 'rotated-jwt-secret';
    assert.equal(mod.hashRecoveryCode(code), v2Hash);
    assert.equal(mod.verifyRecoveryCodeHash(code, legacyHash, 1), false);
    process.env.RECOVERY_CODE_LEGACY_PEPPER = 'legacy-jwt-secret';
    assert.equal(mod.verifyRecoveryCodeHash(code, legacyHash, 1), true);
    assert.equal(mod.verifyRecoveryCodeHash(code, v2Hash, 2), true);
    assert.equal(mod.verifyRecoveryCodeHash(code, legacyHash, 2), false);
  } finally {
    if (previousJwt === undefined) delete process.env.JWT_SECRET;
    else process.env.JWT_SECRET = previousJwt;
    if (previousPepper === undefined) delete process.env.RECOVERY_CODE_LEGACY_PEPPER;
    else process.env.RECOVERY_CODE_LEGACY_PEPPER = previousPepper;
  }
});

test('throttle counts the source and the code, never the account a stranger can name', () => {
  mod.resetRecoveryThrottleForTests();
  const code = mod.normalizeRecoveryCode(mod.generateRecoveryCode());
  const results = [1, 2, 3, 4].map((i) => mod.checkRecoveryThrottle(`1.1.1.${i}`, code, 1000));
  assert.deepEqual(results, [true, true, true, false]);
  mod.resetRecoveryThrottleForTests();
  const bySource = Array.from({ length: 11 }, () =>
    mod.checkRecoveryThrottle('2.2.2.2', mod.normalizeRecoveryCode(mod.generateRecoveryCode()), 1000),
  );
  assert.deepEqual(bySource, [...Array(10).fill(true), false]);
  mod.resetRecoveryThrottleForTests();
});

test('recovery challenge carries purpose and binding; normal ones do not', () => {
  const normal = challenge.issuePasskeyChallenge('u1');
  const recovery = challenge.issuePasskeyChallenge('u1', { purpose: mod.RECOVERY_CHALLENGE_PURPOSE, bindingId: 's1' });
  const n = challenge.consumePasskeyChallenge(normal.key);
  const r = challenge.consumePasskeyChallenge(recovery.key);
  assert.equal(n?.purpose, undefined);
  assert.equal(r?.purpose, 'recovery');
  assert.equal(r?.bindingId, 's1');
  assert.equal(challenge.consumePasskeyChallenge(recovery.key), null);
});

test('recovery session cookie is not accepted as an auth session token', () => {
  assert.notEqual(mod.RECOVERY_COOKIE_NAME, 'authToken');
  assert.equal(mod.verifyRecoverySession(undefined), null);
});

if (!process.env.DATABASE_URL) {
  test('復原後撤銷 API Token 與 AI 工具連線（略過：需要 PostgreSQL）', { skip: true }, () => {});
} else {
  const origin = 'https://recovery-tests.example';
  process.env.APP_URL = origin;
  const { NextRequest } = await import('next/server');
  const { getDB, initDB, queryOne } = await import('../../lib/db.ts');
  const { createLoginSession, revokeAllLoginSessions } = await import('../../lib/sessionHelpers.ts');
  const { registerMcpOAuthClient } = await import('../../lib/mcpOAuth.ts');
  const tickets = await import('../../lib/appAuthTicket.ts');
  await initDB();
  test.after(() => getDB().close());

  const newUser = (t: { after: (fn: () => void) => void }) => {
    const db = getDB();
    const id = `recovery-${crypto.randomUUID()}`;
    db.run('INSERT INTO users (id, email, password_hash, display_name, created_at) VALUES (?,?,?,?,?)', [id, `${id}@example.test`, 'x', 'x', '2026-12-24']);
    t.after(() => {
      for (const table of ['api_tokens', 'mcp_credentials', 'mcp_oauth_tokens', 'mcp_oauth_authorization_codes', 'mcp_oauth_connections', 'passkey_credentials',
        'webhook_deliveries', 'webhook_subscriptions', 'web_push_subscriptions', 'login_sessions', 'account_recovery_codes']) db.run(`DELETE FROM ${table} WHERE user_id = ?`, [id]);
      db.run('DELETE FROM users WHERE id = ?', [id]);
    });
    return id;
  };

  test('復原後撤銷 API Token 與 AI 工具連線、解除 Google、停用 Webhook、刪除推播，筆數只算原本有效的，別人的不受影響', (t) => {
    const db = getDB();
    const now = Date.now();
    const users = [newUser(t), newUser(t)];
    for (const user of users) {
      for (const [n, expires, revoked] of [['1', 0, 0], ['2', now + 1e6, 0], ['3', 1, 0], ['4', 0, 7]]) {
        db.run('INSERT INTO api_tokens (id, user_id, name, token_hash, created_at, expires_at, revoked_at) VALUES (?,?,?,?,1,?,?)', [user + n, user, 'x', user + n, expires, revoked]);
      }
      for (const [n, expires, revoked] of [['1', 0, 0], ['2', 1, 0], ['3', 0, 7]]) {
        db.run('INSERT INTO mcp_credentials (id, user_id, name, token_hash, created_at, expires_at, revoked_at) VALUES (?,?,?,?,1,?,?)', [user + n, user, 'x', user + n, expires, revoked]);
      }
      for (const [n, client, expires, revoked] of [['1', 'a', now + 1e6, 0], ['2', 'a', now + 1e6, 0], ['3', 'b', now + 1e6, 0], ['4', 'c', now + 1e6, 7], ['5', 'd', 1, 0]]) {
        db.run(`INSERT INTO mcp_oauth_tokens (token_hash, token_type, family_id, user_id, client_id, client_name, resource, scope, issued_at, expires_at, revoked_at)
          VALUES (?,'refresh','f',?,?,'x','r','mcp:read',1,?,?)`, [user + n, user, client, expires, revoked]);
      }
      db.run(`INSERT INTO mcp_oauth_authorization_codes (code_hash, user_id, client_id, client_name, redirect_uri, code_challenge, resource, scope, created_at, expires_at)
        VALUES (?,?,'e','x','r','c','r','mcp:read',1,?)`, [user, user, now + 1e6]);
      db.run("UPDATE users SET google_id = ? WHERE id = ?", [user + '-google', user]);
      for (const [n, active] of [['1', 1], ['2', 1], ['3', 0]]) {
        db.run("INSERT INTO webhook_subscriptions (id, user_id, url, secret_encrypted, events, active, created_at, updated_at) VALUES (?,?,'https://hook.example/x','x','transaction.created',?,1,1)", [user + n, user, active]);
      }
      for (const [n, hook, status, retry] of [['1', '1', 'pending', 0], ['2', '2', 'pending', now + 30_000], ['3', '1', 'success', 0], ['4', '3', 'pending', 0]]) {
        db.run("INSERT INTO webhook_deliveries (id, subscription_id, user_id, event_type, payload, status, created_at, updated_at, next_retry_at) VALUES (?,?,?,'transaction.created','{}',?,1,1,?)", [user + n, user + hook, user, status, retry]);
      }
      for (const [n, disabled] of [['1', 0], ['2', 7]]) {
        db.run("INSERT INTO web_push_subscriptions (id, user_id, endpoint, p256dh, auth, created_at, updated_at, disabled_at) VALUES (?,?,?,'x','x',1,1,?)", [user + n, user, 'https://fcm.googleapis.com/' + user + n, disabled]);
      }
      db.run("INSERT INTO mcp_oauth_connections (user_id, client_id, client_name, first_connected_at, last_used_at) VALUES (?,'a','x',1,1)", [user]);
    }
    const state = (user: string) => queryOne(`SELECT
      (SELECT COUNT(*) FROM api_tokens WHERE user_id = ? AND revoked_at > 7) AS tokens,
      (SELECT COUNT(*) FROM mcp_credentials WHERE user_id = ? AND revoked_at > 7) AS credentials,
      (SELECT COUNT(*) FROM mcp_oauth_tokens WHERE user_id = ? AND revoked_at > 7) AS oauth,
      (SELECT COUNT(*) FROM mcp_oauth_authorization_codes WHERE user_id = ? AND consumed_at = 0) AS codes,
      (SELECT COUNT(*) FROM mcp_oauth_connections WHERE user_id = ?) AS connections,
      (SELECT COUNT(*) FROM users WHERE id = ? AND google_id <> '') AS google,
      (SELECT COUNT(*) FROM webhook_subscriptions WHERE user_id = ? AND active = 1) AS webhooks,
      (SELECT COUNT(*) FROM webhook_deliveries WHERE user_id = ? AND (status = 'pending' OR next_retry_at > 0)) AS waiting,
      (SELECT COUNT(*) FROM web_push_subscriptions WHERE user_id = ?) AS pushes`, Array(9).fill(user));
    const numbers = (row: ReturnType<typeof state>) => Object.values(row || {}).map(Number);

    assert.deepEqual(mod.revokeExternalAccess(users[0]), { apiTokens: 2, aiConnections: 3, google: true, webhooks: 2, pushes: 2 });
    assert.deepEqual(numbers(state(users[0])), [2, 1, 3, 0, 0, 0, 0, 0, 0]);
    assert.deepEqual(numbers(state(users[1])), [0, 0, 0, 1, 1, 1, 2, 3, 2]);
    assert.deepEqual(mod.revokeExternalAccess(users[0]), { apiTokens: 0, aiConnections: 0, google: false, webhooks: 0, pushes: 0 });
  });

  // 請求送到一半時帳號剛好復原：登入檢查已經通過，內容還沒讀完。
  test('讀取內容期間登入被撤銷時，不能再發出新的憑證', async (t) => {
    const user = newUser(t);
    const client = registerMcpOAuthClient({ redirect_uris: ['https://client.example/callback'], client_name: '測試工具' });
    t.after(() => getDB().run('DELETE FROM mcp_oauth_clients WHERE client_id = ?', [client.client_id]));
    const consent = new URLSearchParams({
      client_id: client.client_id, redirect_uri: 'https://client.example/callback', response_type: 'code', code_challenge_method: 'S256',
      code_challenge: 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM', scope: 'mcp:read', resource: `${origin}/api/mcp`, decision: 'allow',
    }).toString();
    const json = 'application/json';
    const cases: [string, string, string, string][] = [
      ['user/api-tokens', json, JSON.stringify({ name: 'x', scopes: ['accounts:read'] }), 'api_tokens'],
      ['user/mcp-credentials', json, JSON.stringify({ name: 'x' }), 'mcp_credentials'],
      ['oauth/authorize', 'application/x-www-form-urlencoded', consent, 'mcp_oauth_authorization_codes'],
    ];
    for (const [path, type, body, table] of cases) {
      const { POST } = await import(`../../app/api/${path}/route.ts`);
      const saved = () => Number(queryOne(`SELECT COUNT(*) AS n FROM ${table} WHERE user_id = ?`, [user])?.n);
      const send = (revoke: boolean) => POST(new NextRequest(`${origin}/api/${path}`, {
        method: 'POST', duplex: 'half',
        headers: { origin, 'content-type': type, cookie: `authToken=${createLoginSession(user, 0, {}).token}` },
        body: new ReadableStream({
          pull(stream) {
            if (revoke) revokeAllLoginSessions(user);
            stream.enqueue(new TextEncoder().encode(body));
            stream.close();
          },
        }, { highWaterMark: 0 }),
      } as ConstructorParameters<typeof NextRequest>[1]));
      const denied = await send(true);
      assert.equal(denied.status, 401, path);
      assert.deepEqual(await denied.json(), { error: '登入已失效，請重新登入' }, path);
      assert.equal(saved(), 0, path);
      assert.ok((await send(false)).ok, `${path} 平常可以使用`);
      assert.ok(saved() > 0, path);
    }
  });

  test('讀取內容期間登入或 API Token 被撤銷時，不能新增或啟用 Webhook，也不能登記推播', async (t) => {
    const user = newUser(t);
    const db = getDB();
    process.env.API_TOKEN_ENCRYPTION_KEY = 'ab'.repeat(32);
    db.run("INSERT INTO webhook_subscriptions (id, user_id, url, secret_encrypted, events, active, created_at, updated_at) VALUES (?,?,'https://hook.example/x','x','transaction.created',0,1,1)", [user, user]);
    const hook = { url: 'https://example.com/x', events: ['transaction.created'] };
    const push = { endpoint: 'https://fcm.googleapis.com/fcm/send/' + user, keys: { p256dh: 'A'.repeat(87), auth: 'B'.repeat(22) } };
    const cases = [
      ['user/webhooks', 'POST', hook], ['user/webhooks/[id]', 'PATCH', { active: true }], ['push/subscriptions', 'POST', push],
      ['v1/webhooks', 'POST', hook], ['v1/webhooks/[id]', 'PATCH', { active: true }],
    ] as const;
    for (const [path, method, body] of cases) {
      const handler = (await import(`../../app/api/${path}/route.ts`))[method];
      const live = () => Number(queryOne(`SELECT (SELECT COUNT(*) FROM webhook_subscriptions WHERE user_id = ? AND active = 1)
        + (SELECT COUNT(*) FROM web_push_subscriptions WHERE user_id = ?) AS n`, [user, user])?.n);
      const send = (revoke: boolean) => {
        const secret = 'ap_api_' + crypto.randomUUID();
        db.run("INSERT INTO api_tokens (id, user_id, name, token_hash, scopes, created_at, expires_at, revoked_at) VALUES (?,?,'x',?,'webhooks:manage',1,0,0)",
          [secret, user, crypto.createHash('sha256').update(secret).digest('hex')]);
        return handler(new NextRequest(`${origin}/api/${path}`, {
          method, duplex: 'half',
          headers: { origin, 'content-type': 'application/json',
            ...(path.startsWith('v1/') ? { authorization: 'Bearer ' + secret } : { cookie: `authToken=${createLoginSession(user, 0, {}).token}` }) },
          body: new ReadableStream({
            pull(stream) {
              if (revoke) {
                revokeAllLoginSessions(user);
                mod.revokeExternalAccess(user);
              }
              stream.enqueue(new TextEncoder().encode(JSON.stringify(body)));
              stream.close();
            },
          }, { highWaterMark: 0 }),
        } as ConstructorParameters<typeof NextRequest>[1]), { params: Promise.resolve({ id: user }) });
      };
      assert.equal((await send(true)).status, 401, path);
      assert.equal(live(), 0, path);
      assert.ok((await send(false)).ok, `${path} 平常可以使用`);
      assert.equal(live(), 1, path);
    }
  });

  // 偷到舊登入的人若能直接新增 Passkey 或 Google，就能換掉復原碼、刪掉本人的 Passkey。
  test('登入超過五分鐘時，新增登入方式前要重新驗證，沒有任何登入方式的人放行', async (t) => {
    const { addMethodReauth } = await import('../../lib/reauth.ts');
    const { GET } = await import('../../app/api/account/passkey/challenge/route.ts');
    const { POST } = await import('../../app/api/account/passkey/register/route.ts');
    const { POST: link } = await import('../../app/api/account/link-google/route.ts');
    const db = getDB();
    const user = newUser(t);
    process.env.GOOGLE_CLIENT_ID = 'test-id';
    process.env.GOOGLE_CLIENT_SECRET = 'test-secret';
    const { token, sessionId } = createLoginSession(user, 0, {});
    const auth = { actorUserId: user, sessionId };
    const request = (body?: unknown) => new NextRequest(`${origin}/api/account`, {
      method: body ? 'POST' : 'GET', headers: { origin, 'content-type': 'application/json', cookie: `authToken=${token}` }, body: body ? JSON.stringify(body) : undefined,
    });
    const register = async () => {
      const { key, reauth } = await (await GET(request())).json();
      const res = await POST(request({ challengeKey: key, registration: { id: 'x' } }));
      return [reauth, res.status, (await res.json()).reauth];
    };
    assert.equal(addMethodReauth(auth), 'none');
    db.run('UPDATE login_sessions SET login_at = login_at - 300001 WHERE id = ?', [sessionId]);
    assert.deepEqual(await register(), ['none', 400, undefined]); // 放行之後才檢查登記內容
    db.run("UPDATE users SET google_id = ? WHERE id = ?", [user, user]);
    assert.deepEqual(await register(), ['login', 403, 'login']);
    delete process.env.GOOGLE_CLIENT_SECRET;
    assert.equal(addMethodReauth(auth), 'none');
    process.env.GOOGLE_CLIENT_SECRET = 'test-secret';
    db.run("INSERT INTO passkey_credentials (credential_id, user_id, public_key, algorithm, created_at) VALUES (?, ?, 'k', 'ES256', '2026-12-24')", [user, user]);
    assert.deepEqual(await register(), ['passkey', 403, 'passkey']);
    const res = await link(request({ credential: 'x' }));
    assert.deepEqual([res.status, (await res.json()).reauth], [403, 'passkey']);
  });

  test('發出 App 登入票券的登入被撤銷後，票券也失效', async (t) => {
    const user = newUser(t);
    const { POST } = await import('../../app/api/app/auth-ticket/exchange/route.ts');
    const exchange = (sessionId: string) => POST(new NextRequest(`${origin}/api/app/auth-ticket/exchange`, {
      method: 'POST', headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ ticket: tickets.issueAppAuthTicket(user, 'd', sessionId), deviceNonce: 'd' }),
    }));
    const { sessionId } = createLoginSession(user, 0, {}, 12345);
    assert.equal((await exchange(sessionId)).status, 200);
    // 票券只是交接同一次登入，不能變成剛登入，否則舊登入可以繞過重新驗證。
    assert.equal(Number(queryOne('SELECT MAX(login_at) AS at FROM login_sessions WHERE user_id = ?', [user])?.at), 12345);
    revokeAllLoginSessions(user);
    assert.equal((await exchange(sessionId)).status, 401);
    getDB().run('DELETE FROM login_audit_logs WHERE user_id = ?', [user]);
    getDB().run('DELETE FROM login_attempt_logs WHERE user_id = ?', [user]);
  });
}
