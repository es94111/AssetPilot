// 登入相關的資安檢查：Apple 登入停用、登入次數限制、Google 信箱驗證、設定檔不能夾帶換行。
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { NextRequest } from "next/server";
import { proxy } from "../../proxy";

const forwarded = (path: string, init: { method?: string; headers?: Record<string, string> } = {}) =>
  proxy(new NextRequest("http://localhost" + path, init)).headers.get("x-middleware-next") === "1";

test("Apple 登入已停用，沒有登入也得到 410，其他路徑仍要登入", async () => {
  for (const path of ["/api/auth/apple", "/api/auth/apple/state", "/api/account/link-apple", "/api/app/integrity/nonce"]) {
    assert.ok(forwarded(path), path);
  }
  for (const path of ["/api/auth/apple/other", "/api/auth/applesauce", "/api/account/unlink-apple"]) {
    assert.equal(proxy(new NextRequest("http://localhost" + path)).status, 401, path);
  }
  const handlers = [
    (await import("../../app/api/auth/apple/route")).POST,
    (await import("../../app/api/auth/apple/state/route")).GET,
    (await import("../../app/api/account/link-apple/route")).POST,
  ] as Array<() => Response>;
  for (const handler of handlers) {
    const res = handler();
    assert.equal(res.status, 410);
    assert.equal(res.headers.get("cache-control"), "no-store");
    assert.deepEqual(await res.json(), { error: "Apple 登入已停止提供，請改用 Google 或 Passkey", code: "apple_login_retired" });
  }
});

const signInRoutes = [
  "app/api/app/auth-ticket/exchange/route.ts", // 網頁用前兩種方式登入後，交回給 App
  "app/api/auth/google/route.ts",
  "app/api/auth/passkey/login/route.ts",
  "app/api/auth/recovery/complete/route.ts", // 用復原碼登記新的 Passkey
  "app/api/setup/passkey/register/route.ts", // 首次設定的管理員
];

// 只能用 Google 或 Passkey 登入，是維護者的決定。要增加時先取得同意，再加進這裡和
// server/internal/routes/login_methods_test.go。
test("會建立登入的端點只有這幾個，新增登入方式時這裡要失敗", () => {
  const root = path.resolve(import.meta.dirname, "../..");
  const found = ["app", "lib"].flatMap((dir) => readdirSync(path.join(root, dir), { recursive: true, encoding: "utf8" })
    .filter((name) => /\.tsx?$/.test(name))
    .map((name) => path.join(dir, name).replaceAll("\\", "/"))
    .filter((name) => /\bcreateLoginSession\b|\bsetAuthCookie\b|INTO login_sessions/.test(readFileSync(path.join(root, name), "utf8"))));
  assert.deepEqual(found.sort(), [
    ...signInRoutes,
    "lib/apiHelpers.ts", // setAuthCookie 本身
    "lib/sessionHelpers.ts", // createLoginSession 本身
  ]);
});

// 別的網站可以把攻擊者自己帳號的登入內容做成表單，讓訪客登入攻擊者的帳號。
test("會送出登入 Cookie 的端點都檢查來源，沒有 Origin 的 App 可以使用", async () => {
  process.env.APP_URL = "https://app.example.test";
  process.env.GOOGLE_CLIENT_ID = "test-id";
  process.env.GOOGLE_CLIENT_SECRET = "test-secret";
  delete process.env.ALLOWED_ORIGINS;
  process.env.GOOGLE_OAUTH_REDIRECT_URIS = "https://second.example/cb,assetpilot://callback";
  const send = async (route: string, origin: string | null, redirect_uri = "https://app.example.test/") => {
    const { POST } = await import(`../../${route}`);
    const res: Response = await POST(new NextRequest("https://app.example.test/", {
      method: "POST", headers: { "content-type": "application/json", ...(origin === null ? {} : { origin }) }, body: JSON.stringify({ redirect_uri }),
    }));
    return res.status === 403 && /請求來源/.test((await res.json()).error);
  };
  try {
    for (const route of signInRoutes) {
      for (const origin of ["https://evil.example", "null"]) assert.equal(await send(route, origin), true, `${route} ${origin}`);
    }
    const google = "app/api/auth/google/route.ts";
    for (const [origin, redirect, refused] of [
      [null, undefined, false], ["https://app.example.test", undefined, false], ["https://second.example", "https://second.example/cb", false],
      ["https://second.example", undefined, true], ["https://evil.example", "https://second.example/cb", true], ["null", "assetpilot://callback", true],
    ] as const) assert.equal(await send(google, origin, redirect), refused, `${origin} ${redirect}`);
  } finally {
    delete process.env.GOOGLE_OAUTH_REDIRECT_URIS;
  }
});

test("停用的登入方式都回 410，不留下 Cookie", async () => {
  const retired: Array<[string, () => Response | Promise<Response>]> = [
    ["password_auth_disabled", (await import("../../app/api/auth/login/route")).POST],
    ["password_auth_disabled", (await import("../../app/api/auth/register/route")).POST],
    ["line_integration_retired", (await import("../../app/api/auth/line/route")).POST],
    ["line_integration_retired", (await import("../../app/api/auth/line/authorize/route")).GET],
    ["line_integration_retired", (await import("../../app/api/auth/line/state/route")).GET],
    ["apple_login_retired", (await import("../../app/api/auth/apple/route")).POST],
  ];
  for (const [code, handler] of retired) {
    const res = await handler();
    assert.equal(res.status, 410);
    assert.equal((await res.json()).code, code);
    assert.equal(res.headers.get("set-cookie"), null);
  }
});

test("登入次數限制帶著假的 Cookie 也一樣，已停用的 Apple 不佔用額度", () => {
  const send = (path: string) => proxy(new NextRequest("http://localhost" + path, {
    method: "POST", headers: { "x-forwarded-for": "198.51.100.9", cookie: "authToken=x" },
  })).status;
  for (let i = 0; i < 25; i++) assert.equal(send("/api/auth/apple"), 200);
  const statuses = Array.from({ length: 25 }, () => send("/api/auth/google"));
  assert.equal(statuses.filter((status) => status === 429).length, 5);
});

if (!process.env.DATABASE_URL) {
  test("需要 PostgreSQL 的登入資安測試", { skip: "未設定 DATABASE_URL" }, () => {});
} else {
  test("Apple 設定留著也不生效，Apple 綁定不算登入方式", async () => {
    process.env.APPLE_CLIENT_ID = "com.example.test";
    process.env.GOOGLE_CLIENT_ID = "test-id";
    process.env.GOOGLE_CLIENT_SECRET = "test-secret";
    const { initDB, getDB, queryOne } = await import("../../lib/db");
    await initDB();
    const config = await (await (await import("../../app/api/config/route")).GET()).json();
    assert.equal(config.appleClientId, null);
    assert.equal(config.appleEnabled, false);

    const { removeAccountLoginMethod } = await import("../../lib/accountLoginMethods");
    const db = getDB();
    const id = "apple-retired-" + crypto.randomUUID();
    db.run("INSERT INTO users (id, email, password_hash, display_name, google_id, apple_id) VALUES (?, ?, 'x', '測試', 'g', 'a')", [id, id + "@example.test"]);
    try {
      assert.equal(removeAccountLoginMethod(id, { provider: "google" }), "last_method");
      db.run("UPDATE users SET google_id = '' WHERE id = ?", [id]);
      assert.equal(removeAccountLoginMethod(id, { provider: "apple" }), "removed");
      assert.equal(queryOne("SELECT apple_id FROM users WHERE id = ?", [id])?.apple_id, "");
      assert.equal(removeAccountLoginMethod(id, { provider: "apple" }), "missing");
    } finally {
      db.run("DELETE FROM users WHERE id = ?", [id]);
    }
  });

  test("Google 沒有驗證的信箱不能登入、綁定或註冊", async () => {
    process.env.APP_URL = "https://app.example.test";
    process.env.GOOGLE_CLIENT_ID = "test-id";
    process.env.GOOGLE_CLIENT_SECRET = "test-secret";
    const { initDB, getDB, queryOne } = await import("../../lib/db");
    await initDB();
    // db 會從 .env 補上空的設定，這裡再關掉真人驗證。
    process.env.TURNSTILE_SITE_KEY = "";
    process.env.CLOUDFLARE_TURNSTILE_SITE_KEY = "";
    const { POST } = await import("../../app/api/auth/google/route");
    const { issueGoogleOAuthState } = await import("../../lib/googleOAuthState");
    const db = getDB();
    const id = "google-security-" + crypto.randomUUID();
    const before = queryOne("SELECT public_registration, allowed_registration_emails FROM system_settings WHERE id = 1")!;
    const originalFetch = globalThis.fetch;
    let profile: Record<string, unknown> = {};
    globalThis.fetch = async (url) => {
      if (String(url).startsWith("https://oauth2.googleapis.com/token")) return Response.json({ id_token: "t", access_token: "a" });
      if (String(url).startsWith("https://www.googleapis.com/oauth2/v3/userinfo")) return Response.json(profile);
      throw new Error("不應連到 " + url);
    };
    const signIn = async (next: Record<string, unknown>) => {
      profile = next;
      const { state, bindingToken } = issueGoogleOAuthState();
      const response = await POST(new Request("https://app.example.test/api/auth/google", {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ code: "c", redirect_uri: "https://app.example.test/", state, bindingToken }),
      }));
      return { status: response.status, body: await response.json(), cookie: response.headers.get("set-cookie") || "" };
    };
    const googleId = () => String(queryOne("SELECT google_id FROM users WHERE id = ?", [id])?.google_id || "");
    try {
      db.run("UPDATE system_settings SET public_registration = 1, allowed_registration_emails = '' WHERE id = 1");
      db.run("UPDATE system_bootstrap SET completed_at = 1 WHERE id = 1");
      db.run("INSERT INTO system_bootstrap (id, completed_at) VALUES (1, 1) ON CONFLICT (id) DO NOTHING");
      db.run("INSERT INTO users (id, email, password_hash, display_name) VALUES (?, ?, '', 'Owner')", [id, id + "@example.test"]);
      for (const email_verified of [false, "false", undefined, 1]) {
        const attack = await signIn({ sub: id + "-attacker", email: id + "@example.test", name: "x", email_verified });
        assert.equal(attack.status, 409, JSON.stringify(attack.body));
        assert.equal(attack.body.code, "email_already_registered");
        assert.doesNotMatch(attack.cookie, /authToken=/);
        assert.equal(googleId(), "");
        const stranger = await signIn({ sub: id + "-new", email: id + "-new@example.test", name: "x", email_verified });
        assert.equal(stranger.status, 403, JSON.stringify(stranger.body));
        assert.equal(queryOne("SELECT id FROM users WHERE email = ?", [id + "-new@example.test"]), null);
      }
      assert.equal((await signIn({ email: id + "@example.test", email_verified: true })).status, 400); // 沒有 sub
      const owner = await signIn({ sub: id + "-owner", email: id + "@example.test", name: "x", email_verified: true });
      assert.equal(owner.status, 200, JSON.stringify(owner.body));
      assert.equal(googleId(), id + "-owner");
      // 信箱相同、但不是原本連結的 Google 帳號。
      const other = { sub: id + "-other", email: id + "@example.test", name: "x", email_verified: true };
      const sessions = () => Number(queryOne("SELECT COUNT(*) AS n FROM login_sessions WHERE user_id = ?", [id])?.n);
      const before = sessions();
      const mismatch = await signIn(other);
      assert.equal(mismatch.status, 409);
      assert.deepEqual(mismatch.body, {
        error: "這個信箱的帳號已連結另一個 Google 帳號，請用原本的 Google 帳號或 Passkey 登入，再到「帳號設定」更換。",
        code: "google_account_mismatch",
      });
      assert.equal(mismatch.cookie, "");
      assert.equal(sessions(), before);
      assert.equal(googleId(), id + "-owner");
      assert.equal(Number(queryOne("SELECT COUNT(*) AS n FROM login_attempt_logs WHERE email = ? AND failure_reason = 'google_account_mismatch'", [id + "@example.test"])?.n), 1);
      // 已經綁定的帳號用 sub 辨識，信箱之後改成未驗證也不影響。
      assert.equal((await signIn({ sub: id + "-owner", email: "changed@example.test", name: "x", email_verified: false })).status, 200);
      // 解除綁定後，新的 Google 帳號就能連結。
      db.run("UPDATE users SET google_id = '' WHERE id = ?", [id]);
      assert.equal((await signIn(other)).status, 200);
      assert.equal(googleId(), id + "-other");
    } finally {
      globalThis.fetch = originalFetch;
      db.run("UPDATE system_settings SET public_registration = ?, allowed_registration_emails = ? WHERE id = 1",
        [before.public_registration, before.allowed_registration_emails]);
      db.run("DELETE FROM login_attempt_logs WHERE email LIKE ?", [id + "%"]);
      for (const table of ["login_sessions", "login_audit_logs", "login_attempt_logs"]) db.run(`DELETE FROM ${table} WHERE user_id = ?`, [id]);
      db.run("DELETE FROM users WHERE id = ?", [id]);
    }
  });
}

if (process.env.DATABASE_URL) {
  test("綁定 Google 的 state 只給同一次登入使用，用過、登入用的和別人的都拒絕", async () => {
    process.env.APP_URL = "https://app.example.test";
    process.env.GOOGLE_CLIENT_ID = "test-id";
    process.env.GOOGLE_CLIENT_SECRET = "test-secret";
    const { initDB, getDB, queryOne } = await import("../../lib/db");
    await initDB();
    const { createLoginSession } = await import("../../lib/sessionHelpers");
    const { POST: link } = await import("../../app/api/account/link-google/route");
    const { POST: login } = await import("../../app/api/auth/google/route");
    const { GET: issue } = await import("../../app/api/auth/google/state/route");
    const db = getDB();
    const ids = ["me", "you"].map((name) => `google-link-${name}-${crypto.randomUUID()}`);
    for (const id of ids) db.run("INSERT INTO users (id, email, password_hash, display_name) VALUES (?, ?, 'x', 'x')", [id, id + "@example.test"]);
    const [me, again, you] = [ids[0], ids[0], ids[1]].map((id) => "authToken=" + createLoginSession(id, 0, {}).token);
    const originalFetch = globalThis.fetch;
    let profile: Record<string, unknown> = {};
    let tokenOk = true;
    globalThis.fetch = async (url) => {
      if (String(url).startsWith("https://oauth2.googleapis.com/token")) {
        return tokenOk ? Response.json({ id_token: "t", access_token: "a" }) : Response.json({ error: "invalid_grant" }, { status: 400 });
      }
      if (String(url).startsWith("https://www.googleapis.com/oauth2/v3/userinfo")) return Response.json(profile);
      throw new Error("不應連到 " + url);
    };
    const state = async (cookie: string, purpose = "?purpose=link") => {
      const res = await issue(new NextRequest("https://app.example.test/api/auth/google/state" + purpose, { headers: { cookie } }));
      return { status: res.status, ...(await res.json()) };
    };
    const send = async (issued: unknown, cookie = me, handler: (request: NextRequest) => Promise<Response> = link, extra = {}) => {
      const res = await handler(new NextRequest("https://app.example.test/api/account/link-google", {
        method: "POST", headers: { cookie, origin: "https://app.example.test", "content-type": "application/json" },
        body: JSON.stringify({ code: "c", redirect_uri: "https://app.example.test", state: issued, ...extra }),
      }));
      const body = await res.json();
      return [res.status, body.code ?? body.error ?? body.googleEmail];
    };
    const googleId = () => String(queryOne("SELECT google_id FROM users WHERE id = ?", [ids[0]])?.google_id || "");
    try {
      profile = { sub: ids[0] + "-g", email: "Other@Example.test", email_verified: true };
      assert.equal((await state("")).status, 401);
      for (const issued of [undefined, (await state(me, "")).state, (await state(you)).state, (await state(again)).state]) {
        assert.deepEqual(await send(issued), [400, "state_mismatch"]);
      }
      const bound = await state(me);
      assert.deepEqual(await send(bound.state, "", login, { bindingToken: bound.bindingToken }), [400, "state_mismatch"]);
      assert.deepEqual(await send((await state(me)).state, me, link, { redirect_uri: "https://evil.example" }), [400, "invalid_redirect_uri"]);
      tokenOk = false;
      assert.deepEqual(await send((await state(me)).state), [400, "Google 授權碼交換失敗：invalid_grant"]);
      tokenOk = true;
      profile.email_verified = false;
      assert.deepEqual(await send((await state(me)).state), [403, "這個 Google 帳號的 Email 還沒有驗證，請先到 Google 完成驗證"]);
      assert.equal(googleId(), "");

      profile.email_verified = "true";
      const good = (await state(me)).state;
      assert.deepEqual(await send(good), [200, "other@example.test"]);
      assert.deepEqual(await send(good), [400, "state_mismatch"]);
      assert.equal(googleId(), ids[0] + "-g");
      assert.deepEqual(await send((await state(you)).state, you), [400, "此 Google 帳號已被其他使用者綁定"]);
      profile.sub = ids[0] + "-second";
      assert.deepEqual(await send((await state(me)).state), [409, "google_already_linked"]);
      assert.equal(googleId(), ids[0] + "-g");
    } finally {
      globalThis.fetch = originalFetch;
      for (const id of ids) {
        db.run("DELETE FROM login_sessions WHERE user_id = ?", [id]);
        db.run("DELETE FROM users WHERE id = ?", [id]);
      }
    }
  });
}

test("寫入設定檔時不能夾帶換行", async () => {
  const { writeEnvVars } = await import("../../lib/envSecrets");
  for (const value of ["a\nJWT_SECRET=x", "a\rb"]) assert.throws(() => writeEnvVars({ MEGA_S4_BUCKET: value }), /不能包含換行/);
});
