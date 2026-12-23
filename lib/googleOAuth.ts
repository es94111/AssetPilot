// lib/googleOAuth.ts — Google 授權碼的共用流程：登入（/api/auth/google）與綁定（/api/account/link-google）。
import { getConfiguredAppOrigin } from "./appOrigin";
import { normalizeEmail } from "./loginHelpers";

export const GOOGLE_EMAIL_UNVERIFIED =
  "這個 Google 帳號的 Email 還沒有驗證，請先到 Google 完成驗證";

export function isAllowedGoogleRedirectUri(uri: string): boolean {
  if (!uri) return false;
  const appOrigin = getConfiguredAppOrigin();
  const allowed = new Set(
    appOrigin ? [appOrigin, `${appOrigin}/`, `${appOrigin}/app/google-callback`] : [],
  );
  if (process.env.NODE_ENV !== "production") {
    const localOrigin = `http://localhost:${process.env.PORT || 3000}`;
    allowed.add(localOrigin).add(`${localOrigin}/`);
  }
  for (const item of (process.env.GOOGLE_OAUTH_REDIRECT_URIS || "").split(",")) {
    if (item.trim()) allowed.add(item.trim());
  }
  const stripped = uri.replace(/\/$/, "");
  return allowed.has(uri) || allowed.has(stripped) || allowed.has(stripped + "/");
}

export interface GoogleProfile {
  googleId: string;
  email: string;
  name: string;
  picture: string;
  /** 任何人都能用別人的信箱建立 Google 帳號而不完成驗證，所以沒驗證的信箱不能代表本人。 */
  emailVerified: boolean;
}

/** 用授權碼換取 Google 帳號資料。連線失敗時丟出例外，Google 拒絕時回傳 error。 */
export async function exchangeGoogleCode(
  code: string,
  redirectUri: string,
): Promise<{ profile: GoogleProfile } | { error: string; status: number }> {
  const redirect = redirectUri.trim();
  // 結尾斜線可能和 Google 後台登記的不同，兩種寫法各試一次。
  const candidates = redirect
    ? [redirect, redirect.endsWith("/") ? redirect.slice(0, -1) : redirect + "/"]
    : [""];

  let tokenData: any = null;
  let ok = false;
  for (const candidate of candidates) {
    const response = await fetch("https://oauth2.googleapis.com/token", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        code,
        client_id: process.env.GOOGLE_CLIENT_ID || "",
        client_secret: process.env.GOOGLE_CLIENT_SECRET || "",
        redirect_uri: candidate,
        grant_type: "authorization_code",
      }),
    });
    tokenData = await response.json();
    ok = response.ok && !!tokenData.id_token;
    if (ok) break;
  }
  if (!ok) {
    return {
      error:
        "Google 授權碼交換失敗：" +
        (tokenData?.error_description || tokenData?.error || "未知錯誤"),
      status: 401,
    };
  }

  const response = await fetch("https://www.googleapis.com/oauth2/v3/userinfo", {
    headers: { Authorization: `Bearer ${tokenData.access_token}` },
  });
  const info = await response.json();
  const email = normalizeEmail(info.email);
  if (!email || !info.sub) return { error: "無法取得 Google 帳號 Email", status: 400 };
  return {
    profile: {
      googleId: info.sub,
      email,
      name: info.name || email.split("@")[0] || "Google User",
      picture: info.picture || "",
      emailVerified: String(info.email_verified).toLowerCase() === "true",
    },
  };
}
