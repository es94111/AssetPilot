// lib/originPolicy.ts — WebAuthn 預期 origin 的信任來源（零相依，可測試）
//
// 安全背景：WebAuthn 驗證時的 expectedOrigin 若取自「請求本身的 Origin 標頭」，
// 等同自我比對，永遠通過。正確做法是與伺服器端設定的允許清單比對。
//
// 允許清單來源（擇一）：
//   1. ALLOWED_ORIGINS 環境變數（正式環境應設定，如 https://asset.example.com）
//   2. APP_URL（單一正式網址）
//   3. 開發模式（非 production）fallback 到請求 Origin，維持本機開發體驗；
//      production 未設定任何來源時回 null → 呼叫端應拒絕（fail-closed）。

import { getConfiguredAppOrigin } from "./appOrigin";

export type OriginHeadersLike = Headers | Record<string, string | undefined>;

function getHeader(headers: OriginHeadersLike, name: string): string {
  const maybeGet = (headers as Headers)?.get;
  if (typeof maybeGet === "function") {
    return String((headers as Headers).get(name) || "");
  }
  const value = (headers as Record<string, string | undefined>)[name];
  return String(value || "");
}

function configuredAllowedOrigins(): string[] {
  const fromList = String(process.env.ALLOWED_ORIGINS || "")
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean);
  if (fromList.length > 0) return fromList;
  const single = getConfiguredAppOrigin();
  return single ? [single] : [];
}

export interface PasskeyOriginResult {
  /** 傳給 webauthn 驗證的 expected origin；null 代表無法信任，必須拒絕 */
  origin: string | null;
  /** true 代表回退到請求 Origin（僅允許於開發模式） */
  fellBackToRequest: boolean;
}

export function resolvePasskeyExpectedOrigin(
  requestOrigin: string | null | undefined,
  nodeEnv?: string,
): PasskeyOriginResult {
  const allowed = configuredAllowedOrigins();
  if (allowed.length > 0) {
    // Origin header 完全符合清單時直接採用；否則取清單第一個（單一來源時與其一致）。
    const normalizedRequest = String(requestOrigin || "").trim();
    if (normalizedRequest && allowed.includes(normalizedRequest)) {
      return { origin: normalizedRequest, fellBackToRequest: false };
    }
    return { origin: allowed[0], fellBackToRequest: false };
  }

  const environment = nodeEnv || process.env.NODE_ENV || "development";
  if (environment !== "production" && requestOrigin) {
    return { origin: String(requestOrigin), fellBackToRequest: true };
  }
  // production 未設定來源：fail-closed
  return { origin: null, fellBackToRequest: false };
}

/**
 * 請求來源信任檢查（登入 CSRF 防護）：Origin 標頭必須存在且完全符合伺服器
 * 信任清單。用於「簽發工作階段」的瀏覽器端點；WebAuthn 的 clientData.origin
 * 檢查無法取代此關卡（被中繼的合法斷言仍會通過）。
 */
export function isTrustedBrowserOrigin(headers: OriginHeadersLike): boolean {
  const origin = getHeader(headers, "origin").trim();
  if (!origin) return false;
  const resolved = resolvePasskeyExpectedOrigin(origin);
  return !!resolved.origin && resolved.origin === origin;
}

/**
 * 會送出登入 Cookie 的端點使用：有 Origin 就必須在信任清單內，沙箱頁面送的 null 不通過。
 *
 * 攻擊者可以準備好自己帳號的登入內容，做成表單讓別人的瀏覽器送出。瀏覽器送出表單一定會帶 Origin，
 * 沒有 Origin 的不是瀏覽器，所以放行。
 */
export function isSignInOriginAllowed(headers: OriginHeadersLike): boolean {
  return !getHeader(headers, "origin").trim() || isTrustedBrowserOrigin(headers);
}
