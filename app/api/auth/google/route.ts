import { NextResponse } from "next/server";
import { getDB, queryOne, saveDB } from "../../../../lib/db";
import {
  normalizeEmail,
  getUserCount,
  canOAuthRegister,
  recordLoginAudit,
  recordLoginAttempt,
} from "../../../../lib/loginHelpers";
import {
  uid,
  todayStr,
  createDefaultsForUser,
  backfillDefaultsForUser,
} from "../../../../lib/userDefaults";
import {
  formatUser,
  isActiveUserFlag,
  setAuthCookie,
} from "../../../../lib/apiHelpers";
import { consumeGoogleOAuthStateEntry } from "@/lib/googleOAuthState";
import { createLoginSession } from "../../../../lib/sessionHelpers";
import {
  isPlayIntegrityConfigured,
  isPlayIntegrityEnforced,
  verifyIntegrity,
} from "../../../../lib/playIntegrity";
import { consumeIntegrityNonce } from "../../../../lib/playIntegrityNonce";
import {
  getTurnstileSiteKey,
  verifyTurnstileToken,
} from "../../../../lib/turnstile";
import { getConfiguredAppOrigin } from "../../../../lib/appOrigin";

const GOOGLE_CLIENT_ID = process.env.GOOGLE_CLIENT_ID || "";
const GOOGLE_CLIENT_SECRET = process.env.GOOGLE_CLIENT_SECRET || "";
const GOOGLE_OAUTH_REDIRECT_URIS = (
  process.env.GOOGLE_OAUTH_REDIRECT_URIS || ""
)
  .split(",")
  .map((s) => s.trim())
  .filter(Boolean);

function buildGoogleRedirectAllowlist() {
  const appOrigin = getConfiguredAppOrigin();
  const fallback = appOrigin ? [appOrigin, `${appOrigin}/`, `${appOrigin}/app/google-callback`] : [];
  if (process.env.NODE_ENV !== "production") {
    const localOrigin = `http://localhost:${process.env.PORT || 3000}`;
    fallback.push(localOrigin, `${localOrigin}/`);
  }
  return new Set([...fallback, ...GOOGLE_OAUTH_REDIRECT_URIS]);
}

function isAllowedGoogleRedirectUri(uri: string) {
  if (!uri) return false;
  const googleRedirectUriAllowlist = buildGoogleRedirectAllowlist();
  if (googleRedirectUriAllowlist.has(uri)) return true;
  const stripped = String(uri).replace(/\/$/, "");
  return (
    googleRedirectUriAllowlist.has(stripped) ||
    googleRedirectUriAllowlist.has(stripped + "/")
  );
}

const GOOGLE_OAUTH_TXN_COOKIE = "google_oauth_txn";

export async function POST(request: Request) {
  const body = await request.json().catch(() => ({}));
  const { code, redirect_uri, state, bindingToken: bodyBindingToken } = body;
  const turnstileToken = String(
    body.turnstileToken || body["cf-turnstile-response"] || "",
  );
  const headers = request.headers;

  if (!code)
    return NextResponse.json({ error: "invalid_code" }, { status: 400 });

  if (!isAllowedGoogleRedirectUri(String(redirect_uri || "").trim())) {
    recordLoginAttempt({
      email: "",
      headers,
      method: "google",
      isSuccess: false,
      failureReason: "invalid_redirect_uri",
    });
    return NextResponse.json(
      { error: "invalid_redirect_uri" },
      { status: 400 },
    );
  }

  if (getTurnstileSiteKey()) {
    const turnstile = await verifyTurnstileToken(
      turnstileToken,
      headers,
      "login",
    );
    if (!turnstile.ok) {
      recordLoginAttempt({
        email: "",
        headers,
        method: "google",
        isSuccess: false,
        failureReason: "turnstile_failed",
      });
      return NextResponse.json(
        { error: turnstile.error || "請先完成真人驗證" },
        { status: 403 },
      );
    }
  }

  const stateEntry = consumeGoogleOAuthStateEntry(state);
  if (!stateEntry)
    return NextResponse.json({ error: "state_mismatch" }, { status: 400 });
  // Browser/client binding: proves this request comes from the same party
  // that requested the state, not a relayed code+state pair submitted from a
  // different (victim) browser/session (AUTHZ-VULN-06).
  const cookieBindingToken = (request as any).cookies?.get?.(
    GOOGLE_OAUTH_TXN_COOKIE,
  )?.value;
  const providedBindingToken = String(bodyBindingToken || cookieBindingToken || "");
  if (
    !stateEntry.bindingToken ||
    providedBindingToken !== stateEntry.bindingToken
  ) {
    recordLoginAttempt({
      email: "",
      headers,
      method: "google",
      isSuccess: false,
      failureReason: "binding_mismatch",
    });
    return NextResponse.json({ error: "state_mismatch" }, { status: 400 });
  }
  if (!GOOGLE_CLIENT_ID)
    return NextResponse.json({ error: "Google SSO 未設定" }, { status: 400 });
  if (!GOOGLE_CLIENT_SECRET)
    return NextResponse.json(
      { error: "Google SSO 需設定 GOOGLE_CLIENT_SECRET" },
      { status: 400 },
    );

  // Play Integrity（軟性上線）：App 帶 token 且已設定憑證時驗證；預設僅記錄、放行。
  const integrityToken = String(body.integrityToken || "");
  if (integrityToken && isPlayIntegrityConfigured()) {
    const integrityNonce = String(body.integrityNonce || "");
    const result = await verifyIntegrity({
      token: integrityToken,
      expectedNonce: integrityNonce,
      nonceIsValid: consumeIntegrityNonce(integrityNonce),
      context: "google",
      headers,
    });
    if (!result.ok && isPlayIntegrityEnforced()) {
      return NextResponse.json(
        { error: "裝置完整性驗證未通過，請於 Google Play 安裝的官方 App 重試" },
        { status: 403 },
      );
    }
  }

  try {
    const originalRedirect = String(redirect_uri || "").trim();
    const redirectCandidates = originalRedirect
      ? [
          ...new Set([
            originalRedirect,
            originalRedirect.endsWith("/")
              ? originalRedirect.slice(0, -1)
              : originalRedirect + "/",
          ]),
        ]
      : [""];

    let tokenData: any = null;
    let tokenRes: Response | null = null;
    for (const ru of redirectCandidates) {
      tokenRes = await fetch("https://oauth2.googleapis.com/token", {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({
          code,
          client_id: GOOGLE_CLIENT_ID,
          client_secret: GOOGLE_CLIENT_SECRET,
          redirect_uri: ru,
          grant_type: "authorization_code",
        }),
      });
      tokenData = await tokenRes.json();
      if (tokenRes.ok && tokenData.id_token) break;
    }

    if (!tokenRes?.ok || !tokenData?.id_token) {
      return NextResponse.json(
        {
          error:
            "Google 授權碼交換失敗：" +
            (tokenData?.error_description || tokenData?.error || "未知錯誤"),
        },
        { status: 401 },
      );
    }

    const userinfoRes = await fetch(
      "https://www.googleapis.com/oauth2/v3/userinfo",
      {
        headers: { Authorization: `Bearer ${tokenData.access_token}` },
      },
    );
    const userinfo = await userinfoRes.json();
    const email = normalizeEmail(userinfo.email);
    const name = userinfo.name || email?.split("@")[0] || "Google User";
    const googleId = userinfo.sub;
    const picture = userinfo.picture || "";
    // 任何人都能用別人的信箱建立 Google 帳號而不完成驗證，所以沒驗證的信箱不能代表本人。
    const emailVerified =
      String(userinfo.email_verified).toLowerCase() === "true";

    if (!email || !googleId)
      return NextResponse.json(
        { error: "無法取得 Google 帳號 Email" },
        { status: 400 },
      );

    const db = getDB();
    let user = queryOne("SELECT * FROM users WHERE google_id = ?", [googleId]);
    if (!user) {
      user = queryOne("SELECT * FROM users WHERE email = ?", [email]);
      if (user && !emailVerified) {
        recordLoginAttempt({
          email,
          headers,
          method: "google",
          isSuccess: false,
          failureReason: "email_already_registered",
        });
        return NextResponse.json(
          {
            error:
              "此 Email 已存在其他登入方式的帳號。請改用原登入方式，或以原帳號身分登入後再綁定 Google 登入。",
            code: "email_already_registered",
          },
          { status: 409 },
        );
      }
      if (user?.google_id) {
        recordLoginAttempt({
          email,
          headers,
          method: "google",
          isSuccess: false,
          failureReason: "google_account_mismatch",
        });
        return NextResponse.json(
          {
            error:
              "這個信箱的帳號已連結另一個 Google 帳號，請用原本的 Google 帳號或 Passkey 登入，再到「帳號設定」更換。",
            code: "google_account_mismatch",
          },
          { status: 409 },
        );
      }
    }
    if (!user && !emailVerified) {
      return NextResponse.json(
        { error: "這個 Google 帳號的 Email 還沒有驗證，請先到 Google 完成驗證" },
        { status: 403 },
      );
    }
    if (!user) {
      const registerCheck = canOAuthRegister(email);
      if (!registerCheck.ok)
        return NextResponse.json(
          { error: registerCheck.error },
          { status: 403 },
        );
      const id = uid();
      const firstUser = getUserCount() === 0;
      const isAdmin = firstUser ? 1 : 0;
      const disabledPasswordHash = `disabled:${uid()}`;
      db.run(
        "INSERT INTO users (id, email, password_hash, display_name, google_id, avatar_url, is_admin, admin_role, has_password, created_at) VALUES (?,?,?,?,?,?,?,?,?,?)",
        [
          id,
          email,
          disabledPasswordHash,
          name,
          googleId,
          picture,
          isAdmin,
          // 非首位使用者不得留下潛伏的 super；首位使用者為超級管理員。
          isAdmin ? "super" : "",
          0,
          todayStr(),
        ],
      );
      createDefaultsForUser(id);
      saveDB();
      user = queryOne("SELECT * FROM users WHERE id = ?", [id]);
    } else {
      const updates = [];
      const vals = [];
      if (!user.google_id) {
        updates.push("google_id = ?");
        vals.push(googleId);
      }
      if (Number(user.has_password)) {
        updates.push("has_password = ?");
        vals.push(0);
      }
      if (picture && picture !== user.avatar_url) {
        updates.push("avatar_url = ?");
        vals.push(picture);
      }
      if (
        name &&
        (!user.display_name ||
          user.display_name === String(user.email || "").split("@")[0])
      ) {
        updates.push("display_name = ?");
        vals.push(name);
      }
      if (updates.length > 0) {
        db.run(`UPDATE users SET ${updates.join(", ")} WHERE id = ?`, [
          ...vals,
          user.id,
        ]);
        saveDB();
        user = queryOne("SELECT * FROM users WHERE id = ?", [user.id]);
      }
    }

    if (!user)
      return NextResponse.json({ error: "使用者不存在" }, { status: 401 });
    if (!isActiveUserFlag(user.is_active)) {
      recordLoginAttempt({
        email: String(user.email || ""),
        headers,
        method: "google",
        isSuccess: false,
        failureReason: "account_disabled",
      });
      return NextResponse.json({ error: "帳號已停用，請聯繫管理員" }, { status: 403 });
    }
    const loginUser = {
      id: String(user.id),
      email: String(user.email || ""),
      is_admin: Number(user.is_admin) || 0,
    };
    const currentLogin = recordLoginAudit(loginUser, headers, "google");
    recordLoginAttempt({
      user: loginUser,
      email: loginUser.email,
      headers,
      method: "google",
      isSuccess: true,
    });
    try {
      backfillDefaultsForUser(loginUser.id);
    } catch (e) {
      console.error("[backfill]", e);
    }

    const { token } = createLoginSession(
      loginUser.id,
      Number(user.token_version) || 0,
      headers,
    );
    const response = NextResponse.json({
      user: formatUser(user),
      currentLogin,
    });
    response.cookies.delete(GOOGLE_OAUTH_TXN_COOKIE);
    return setAuthCookie(response, token);
  } catch (e) {
    const message = e instanceof Error ? e.message : "未知錯誤";
    console.error("Google SSO 錯誤:", message);
    return NextResponse.json(
      { error: "Google 登入失敗：" + message },
      { status: 500 },
    );
  }
}
