// lib/reauthClient.ts — 新增登入方式、更換復原碼、刪除帳號與超級管理員的危險操作前，重新驗證身分的瀏覽器端流程。
import { client as webauthnClient } from "@passwordless-id/webauthn";
import { apiGet, ApiResponseError, apiPost, badReply, errorText } from "@/lib/clientApi";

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
  let data = await response.json().catch(() => null);
  if (response.status === 403 && data?.reauthRequired) {
    const { key, challenge, reauth } = await passkeyChallenge();
    if (reauth === "login" || !webauthnClient.isAvailable()) throw new ReauthNeeded("login");
    const authentication = await webauthnClient.authenticate({ challenge, userVerification: "required", timeout: 60000 })
      .catch(() => { throw new ReauthNeeded("passkey"); });
    response = await send({ authentication, challengeKey: key });
    data = await response.json().catch(() => null);
  }
  // 5xx 或看不懂的內容代表不知道有沒有做完，畫面要說「不確定」，不能說失敗。
  if (!response.ok) throw new ApiResponseError(response.status, errorText(data ?? {}, response.status));
  if (data === null) throw badReply();
  return data;
}

/**
 * 超級管理員的危險操作前先確認身分，確認一次之後五分鐘內不必再確認。先確認再送出，大檔案才不會上傳到最後才被拒絕。
 * 要在按下按鈕時直接呼叫，Safari 才會顯示 Passkey 提示。要重新登入或沒有通過時丟出 ReauthNeeded。
 */
export async function confirmIdentity(): Promise<void> {
  const issued = await passkeyChallenge();
  if (issued.reauth === "none") return;
  if (issued.reauth === "login" || !webauthnClient.isAvailable()) throw new ReauthNeeded("login");
  await confirmWithPasskey(issued).catch(() => { throw new ReauthNeeded("passkey"); });
}

/**
 * 這個人要不要重新登入才能繼續。離開頁面會失去選好的檔案和填好的欄位，所以在開始填寫以前先問。
 * 有 Passkey 的人不必離開，到送出時再確認。
 */
export async function mustSignInAgain(): Promise<boolean> {
  const { reauth } = await passkeyChallenge();
  return reauth === "login" || (reauth === "passkey" && !webauthnClient.isAvailable());
}

/** 重新登入之後回到 returnTo，路徑要在 lib/loginReturn.ts 的清單內。 */
export const reloginUrl = (returnTo: string) => `/login?returnTo=${encodeURIComponent(returnTo)}&renew=1`;
