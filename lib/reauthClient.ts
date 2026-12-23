// lib/reauthClient.ts — 新增登入方式、更換復原碼與刪除帳號前，重新驗證身分的瀏覽器端流程。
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

/** 伺服器要求先驗證身分，要做的事還沒有開始。 */
export class ReauthNeeded extends Error {
  constructor(readonly kind: Exclude<Reauth, "none">) {
    super("reauth");
  }
}

/**
 * 更換復原碼與刪除帳號每一次都要驗證：五分鐘內登入過就直接成功，否則用 Passkey 驗證後再送一次。
 * 只有 Google 的人沒有 Passkey 可以用，丟出 ReauthNeeded，由畫面請他重新登入。
 */
export async function withStepUp(send: (proof: object) => Promise<Response>): Promise<any> {
  let response = await send({});
  let data = await response.json().catch(() => ({}));
  if (response.status === 403 && data.reauthRequired) {
    const { key, challenge, reauth } = await passkeyChallenge();
    if (reauth === "login" || !webauthnClient.isAvailable()) throw new ReauthNeeded("login");
    const authentication = await webauthnClient.authenticate({ challenge, userVerification: "required", timeout: 60000 })
      .catch(() => { throw new ReauthNeeded("passkey"); });
    response = await send({ authentication, challengeKey: key });
    data = await response.json().catch(() => ({}));
  }
  if (!response.ok) throw new Error(data.error);
  return data;
}

/** 重新登入之後回到帳號設定，並展開「帳號與安全」。 */
export const RELOGIN_URL = `/login?returnTo=${encodeURIComponent("/settings/account?open=security")}`;
