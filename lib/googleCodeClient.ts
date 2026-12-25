// lib/googleCodeClient.ts — 開啟 Google 授權視窗，登入頁與帳號設定共用。先用 next/script 載入 GOOGLE_SCRIPT。
export const GOOGLE_SCRIPT = "https://accounts.google.com/gsi/client";

import { GoogleCodeError } from "@/lib/loginProblem";
import { ReauthNeeded } from "@/lib/reauthClient";

declare global {
  interface Window {
    google?: {
      accounts?: {
        oauth2?: {
          initCodeClient: (options: Record<string, any>) => {
            requestCode: () => void;
          };
        };
      };
    };
  }
}

export interface GoogleCode {
  code: string;
  state: string;
  redirect_uri: string;
}

/**
 * 使用者同意後回傳授權碼。link 為 true 時取得綁定用的 state，只有目前這次登入能用；
 * 要先驗證身分時丟出 ReauthNeeded，不會開啟視窗。
 */
export async function requestGoogleCode(
  clientId: string,
  t: (key: string) => string,
  { link = false } = {},
): Promise<GoogleCode> {
  const oauth2 = window.google?.accounts?.oauth2;
  if (!oauth2?.initCodeClient) throw new GoogleCodeError("blocked", t("auth.errors.googleComponentNotLoaded"));
  const response = await fetch("/api/auth/google/state" + (link ? "?purpose=link" : ""), { cache: "no-store" });
  const { state, reauth = "none" } = await response.json().catch(() => ({}));
  if (!state) throw new GoogleCodeError("state", t("auth.errors.googleStateFailed"));
  if (link && reauth !== "none") throw new ReauthNeeded(reauth);
  const redirect_uri = window.location.origin;
  return new Promise((resolve, reject) => {
    oauth2
      .initCodeClient({
        client_id: clientId,
        scope: "openid email profile",
        ux_mode: "popup",
        redirect_uri,
        state,
        callback: (result: any) =>
          result?.code
            ? resolve({ code: result.code, state, redirect_uri })
            : reject(new GoogleCodeError("failed", t("auth.errors.googleNoCode"))),
        error_callback: (error: any) =>
          reject(new GoogleCodeError(
            error?.type === "popup_closed" ? "cancelled" : error?.type === "popup_failed_to_open" ? "popup" : "failed",
            (error?.type !== "popup_closed" && error?.message) || t("auth.errors.googleCancelled"),
          )),
      })
      .requestCode();
  });
}
