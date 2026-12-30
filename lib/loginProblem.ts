// lib/loginProblem.ts — 登入失敗時要說什麼：原因和下一步。文字在 ui.entry.problem.<名稱>。

export const PROBLEMS = [
  'network', 'server', 'tooMany', 'disabled', 'setupUnfinished', 'originSetup', 'human', 'humanDown',
  'googleCancelled', 'googlePopup', 'googleBlocked', 'googleExpired', 'googleRejected', 'googleSetup', 'googleUnverified', 'otherGoogle',
  'appleCancelled', 'appleLinkRequired', 'appleWrongAccount', 'appleRegistrationUnavailable', 'apple', 'emailNotAllowed', 'registrationClosed', 'google',
  'insecure', 'unsupported', 'address', 'passkeyCancelled', 'passkeyTimeout', 'passkeyExpired', 'passkeyUnknown', 'passkeyRejected', 'passkey',
] as const;
export type ProblemName = typeof PROBLEMS[number];

/** title 有值時代替文案的標題：伺服器說得出原因，但這裡沒有準備對應的說明。 */
export interface LoginProblem { name: ProblemName; title?: string }

/** 登入相關的 API 回了錯誤。message 是回應裡的 error，沒有就是空字串。 */
export class LoginResponseError extends Error {
  readonly status: number;
  constructor(status: number, message: string) { super(message); this.status = status; }
}

/** Google 視窗沒有給授權碼。reason 用來判斷原因，message 是給人看的說明，帳號設定的綁定會直接顯示。 */
export class GoogleCodeError extends Error {
  readonly reason: 'blocked' | 'state' | 'popup' | 'cancelled' | 'failed';
  constructor(reason: GoogleCodeError['reason'], message: string) { super(message); this.reason = reason; }
}

/** 回應不是 2xx 時丟出 LoginResponseError，內容不是 JSON 也算伺服器的問題。 */
export async function readReply<T>(response: Response): Promise<T> {
  const data = await response.json().catch(() => null);
  if (!response.ok) throw new LoginResponseError(response.status, String(data?.error ?? ''));
  if (data === null) throw new LoginResponseError(502, '');
  return data as T;
}

/**
 * 伺服器的登入錯誤沒有代碼，只能看文字。這些文字都在 server/internal 裡，
 * tests/lib/loginProblem.test.ts 會確認它們還在，改了那邊的文字測試就會失敗。
 */
export const SERVER_TEXTS: readonly (readonly [text: string, name: ProblemName])[] = [
  ['此 Email 未被管理員允許註冊', 'emailNotAllowed'],
  ['目前已關閉第三方服務註冊', 'registrationClosed'],
  ['系統初始化尚未完成', 'setupUnfinished'],
  ['帳號已停用', 'disabled'],
  ['已連結另一個 Google 帳號', 'otherGoogle'],
  ['Email 還沒有驗證', 'googleUnverified'],
  ['state_mismatch', 'googleExpired'],
  ['invalid_code', 'googleExpired'],
  ['invalid_redirect_uri', 'googleSetup'],
  ['Google SSO', 'googleSetup'],
  ['Google 授權碼交換失敗', 'googleRejected'],
  ['無法取得 Google 帳號 Email', 'googleRejected'],
  ['Google 登入失敗', 'googleRejected'],
  ['真人驗證服務暫時無法使用', 'humanDown'],
  ['Turnstile 尚未設定完成', 'humanDown'],
  ['真人驗證', 'human'],
  ['Challenge 已過期或無效', 'passkeyExpired'],
  ['找不到對應的 Passkey 憑證', 'passkeyUnknown'],
  ['使用者不存在', 'passkeyUnknown'],
  ['Passkey 驗證失敗', 'passkeyRejected'],
  ['伺服器未設定允許的網域', 'originSetup'],
  ['不被信任的請求來源', 'originSetup'],
];

function fromReply({ status, message }: LoginResponseError, fallback: ProblemName): LoginProblem {
  if (status === 429) return { name: 'tooMany' };
  const known = SERVER_TEXTS.find(([text]) => message.includes(text));
  if (known) return { name: known[1] };
  const name = status >= 500 ? 'server' : fallback;
  // 沒見過的說明照樣顯示，英文代碼就不顯示。
  return /[^\x00-\x7f]/.test(message) ? { name, title: message } : { name };
}

export function googleProblem(error: unknown): LoginProblem {
  if (error instanceof GoogleCodeError) {
    return { name: ({ blocked: 'googleBlocked', state: 'server', popup: 'googlePopup', cancelled: 'googleCancelled', failed: 'google' } as const)[error.reason] };
  }
  if (error instanceof LoginResponseError) return fromReply(error, 'google');
  return { name: error instanceof TypeError ? 'network' : 'google' };
}

export function appleCallbackProblem(reason: string): LoginProblem {
  switch (reason) {
    case 'cancelled': return { name: 'appleCancelled' };
    case 'link_required': return { name: 'appleLinkRequired' };
    case 'wrong_account': return { name: 'appleWrongAccount' };
    case 'registration_unavailable': return { name: 'appleRegistrationUnavailable' };
    default: return { name: 'apple' };
  }
}

export function appleProblem(error: unknown): LoginProblem {
  if (error instanceof LoginResponseError) return fromReply(error, 'apple');
  return { name: error instanceof TypeError ? 'network' : 'apple' };
}

/** Passkey 的提示開多久沒有完成就算逾時。 */
export const PASSKEY_TIMEOUT = 60_000;

/** waited 是系統的 Passkey 提示開了多久。取消和逾時瀏覽器給的是同一種錯誤，只能用時間分辨。 */
export function passkeyProblem(error: unknown, waited = 0): LoginProblem {
  if (error instanceof LoginResponseError) return fromReply(error, 'passkey');
  switch ((error as { name?: string } | null)?.name) {
    case 'NotAllowedError': return { name: waited >= PASSKEY_TIMEOUT - 2_000 ? 'passkeyTimeout' : 'passkeyCancelled' };
    case 'AbortError': return { name: 'passkeyCancelled' };
    case 'TimeoutError': return { name: 'passkeyTimeout' };
    case 'SecurityError': return { name: 'address' };
    case 'NotSupportedError': return { name: 'unsupported' };
    case 'TypeError': return { name: 'network' };
    default: return { name: 'passkey' };
  }
}

/** 這個瀏覽器、這個網址能不能用 Passkey。不是 https 時瀏覽器會把整個功能藏起來，看起來像不支援。 */
export function passkeyBlocker(view: Pick<Window, 'isSecureContext'> & { PublicKeyCredential?: unknown }): LoginProblem | null {
  if (view.PublicKeyCredential) return null;
  return { name: view.isSecureContext ? 'unsupported' : 'insecure' };
}
