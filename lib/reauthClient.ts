// lib/reauthClient.ts — 新增登入方式前重新驗證身分的瀏覽器端流程，伺服器端見 lib/reauth.ts。
import { client as webauthnClient } from "@passwordless-id/webauthn";
import { apiGet, apiPost } from "@/lib/clientApi";

export type Reauth = "none" | "passkey" | "login";

export interface PasskeyChallenge {
  key: string;
  challenge: string;
  /** 新增登入方式前要怎麼驗證。 */
  reauth: Reauth;
}

export const passkeyChallenge = (): Promise<PasskeyChallenge> => apiGet("/api/account/passkey/challenge");

/** 用既有的 Passkey 確認是本人，之後五分鐘內可以新增登入方式。 */
export async function confirmWithPasskey(issued?: PasskeyChallenge): Promise<void> {
  const { key, challenge } = issued ?? (await passkeyChallenge());
  const authentication = await webauthnClient.authenticate({ challenge, userVerification: "required", timeout: 60000 });
  await apiPost("/api/account/passkey/register", { authentication, challengeKey: key });
}

/** 伺服器要求先驗證身分，還沒有開始新增。 */
export class ReauthNeeded extends Error {
  constructor(readonly kind: Exclude<Reauth, "none">) {
    super("reauth");
  }
}

/** 重新登入之後回到帳號設定，並展開「帳號與安全」。 */
export const RELOGIN_URL = `/login?returnTo=${encodeURIComponent("/settings/account?open=security")}`;
