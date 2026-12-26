// lib/clientApi.ts — 前端 API 呼叫工具（client-side only）
import { isLedgerDataPath, ledgerFileUrl } from './ledgerPolicy';
import { safeOAuthReturnTo } from './loginReturn';

export const ACTIVE_LEDGER_STORAGE_KEY = 'assetpilot.active-ledger-id';
export const LEDGER_CHANGED_EVENT = 'assetpilot:ledger-changed';

export class ApiResponseError extends Error {
  readonly status: number;
  /** 伺服器的錯誤代碼。程式要判斷原因時用它，不要比對給人看的 message。 */
  readonly code: string;

  constructor(status: number, message: string, code = '') {
    super(message);
    this.status = status;
    this.code = code;
  }
}

/** 成功的狀態碼，內容卻不是 JSON。多半是公共 Wi-Fi 的登入頁，我們的伺服器根本沒有收到。 */
export const BAD_REPLY = 'BadReply';
/** 狀態碼用 502：寫入的呼叫端本來就把 5xx 當成「不知道有沒有做完」。 */
export const badReply = () => new ApiResponseError(502, '收到的回應不對，可能是公共 Wi-Fi 要先登入。連上網路後再試一次。', BAD_REPLY);

/** 帳本已經刪掉，或自己被移出。這時的狀態碼是 403。 */
export const LEDGER_GONE = 'LedgerGone';
/**
 * 不是成員時，伺服器回的也是 404，只有說明不同。各頁刪除時把 404 當成「那一筆已經不在了」，
 * 照原樣交出去就會說成「已刪除」，其實什麼都沒有做。
 */
const NOT_MEMBER = '找不到帳本或沒有存取權';

/**
 * 回應裡給人看的錯誤說明。有些回應的 error 是英文代碼（例如 OptimisticLockConflict），說明放在 message；
 * 有些相反，message 是英文原文。顯示有中文的那一個，都沒有時用 fallback 說明，再附上代碼。
 */
export function errorText(data: { error?: unknown; message?: unknown }, status: number, fallback = '操作失敗，請重新整理後再試'): string {
  const texts = [data.message, data.error].filter(Boolean).map(String);
  return texts.find((text) => /[^\x00-\x7f]/.test(text)) ?? `${fallback}（${texts.at(-1) ?? `HTTP ${status}`}）`;
}

/** 登入頁網址。帳本邀請與 OAuth 授權頁會帶上原網址，登入後才能接著完成。 */
export function loginUrl(): string {
  const returnTo = safeOAuthReturnTo(window.location.pathname + window.location.search);
  return returnTo ? `/login?returnTo=${encodeURIComponent(returnTo)}` : '/login';
}

let redirectPaused = false;
/** 登出前先呼叫。還在路上的其他請求會收到 401，不能讓它們搶先帶著 returnTo 跳頁，否則下一位登入的人會被帶到上一位的頁面。 */
export function pauseLoginRedirect(paused: boolean) { redirectPaused = paused; }

export function setActiveLedgerId(ledgerId: string): void {
  window.localStorage.setItem(ACTIVE_LEDGER_STORAGE_KEY, ledgerId);
  document.cookie = `activeLedgerId=${encodeURIComponent(ledgerId)}; Path=/; SameSite=Strict${window.location.protocol === 'https:' ? '; Secure' : ''}`;
  window.dispatchEvent(new CustomEvent(LEDGER_CHANGED_EVENT, { detail: { ledgerId } }));
}

export function getActiveLedgerId(): string {
  if (typeof window === 'undefined') return '';
  try {
    return window.localStorage.getItem(ACTIVE_LEDGER_STORAGE_KEY) || '';
  } catch {
    return '';
  }
}

export function getActiveLedgerHeaders(): Record<string, string> {
  const ledgerId = getActiveLedgerId();
  return ledgerId ? { 'x-ledger-id': ledgerId } : {};
}

export function activeLedgerFileUrl(url: string): string {
  return ledgerFileUrl(url, getActiveLedgerId());
}

/**
 * 多久沒有回應就不再等。公共 Wi-Fi 常常連得上卻沒有回應，不設的話畫面會一直轉圈。
 * 只用在本來就很快的記帳、清單與首頁；AI 辨識、匯入、同步股價可能比較久，不設上限。
 */
export const TIMEOUT_MS = 30_000;
const QUICK_PATH = /^\/api\/(?:home|net-worth|accounts|categories|tags|budgets|goals|transactions)(?!\/(?:import|export|receipt-ocr|category-suggestions))(?=[/?]|$)/;

let writes = 0;
/** 到現在為止結束了幾次寫入。讀取送出之後這個數字變了，讀到的就可能是舊的。 */
export const finishedWrites = () => writes;

export async function apiFetch(
  url: string,
  options: RequestInit & { skipActiveLedger?: boolean } = {},
) {
  const { skipActiveLedger = false, ...fetchOptions } = options;
  const headers = new Headers(fetchOptions.headers);
  if (!skipActiveLedger && isLedgerDataPath(url.split('?')[0])) {
    const ledgerId = getActiveLedgerHeaders()['x-ledger-id'];
    if (ledgerId && !headers.has('x-ledger-id')) headers.set('x-ledger-id', ledgerId);
  }
  // 呼叫端自己會取消的（例如換頁就不要了），不另外計時。
  const wait = !fetchOptions.signal && QUICK_PATH.test(url) ? new AbortController() : null;
  const timer = wait ? setTimeout(() => wait.abort(), TIMEOUT_MS) : undefined;
  try {
    const res = await fetch(url, {
      ...fetchOptions,
      credentials: fetchOptions.credentials || 'include',
      headers,
      signal: wait?.signal ?? fetchOptions.signal,
    }).finally(() => {
      if ((fetchOptions.method ?? 'GET') === 'GET') return;
      // 沒收到回應時也可能已經改好，一樣要重讀。
      writes += 1;
      if (REFERENCE_PATH.test(url)) notifyDataChanged(REFERENCE_SCOPE);
    });
    if (res.status === 401) { if (!redirectPaused) window.location.href = loginUrl(); throw new ApiResponseError(401, '請先登入'); }
    if (res.status === 204) return {};
    // 讀到一半斷線也會走到這裡，和內容不是 JSON 一樣，不能當成已經成功。
    const data = await res.json().catch((error) => { if (error?.name === 'AbortError') throw error; });
    if (res.status === 404 && data?.error === NOT_MEMBER && isLedgerDataPath(url.split('?')[0])) throw new ApiResponseError(403, NOT_MEMBER, LEDGER_GONE);
    if (!res.ok) throw new ApiResponseError(res.status, errorText(data ?? {}, res.status), String(data?.code || data?.error || ''));
    if (data === undefined) throw badReply();
    return data;
  } catch (error) {
    // 等太久和斷線一樣處理：讀取的就是讀不到，寫入的不知道有沒有做完。
    if (wait?.signal.aborted) throw new TypeError('伺服器沒有回應');
    throw error;
  } finally {
    clearTimeout(timer);
  }
}

/**
 * 只把 fetch 的連線層錯誤分類為可進離線佇列。
 *
 * 不以 `navigator.onLine` 判斷：該屬性在 LAN-only、VPN、captive portal 等情境常不可靠，
 * 若伺服器已回覆 4xx 但瀏覽器仍回報 offline，會把驗證失敗誤當成已儲存的離線交易。
 * 原生 fetch 的網路／DNS／離線失敗會 reject `TypeError`；HTTP 非 2xx 則由 apiFetch
 * 拋出一般 `Error`，必須讓使用者看到真正的伺服器訊息。
 */
export function isNetworkError(error: unknown): boolean {
  return error instanceof TypeError;
}

/** 不知道伺服器有沒有做完：沒收到回應，或回應是伺服器端的錯誤。 */
export const isUncertain = (error: unknown) => isNetworkError(error) || (error instanceof ApiResponseError && (error.status >= 500 || error.status === 408));

export async function apiGet(url: string) {
  return apiFetch(url, { cache: 'no-store' });
}

/** Read a personal-scoped resource without inheriting the currently selected shared ledger. */
export async function apiGetPersonal(url: string) {
  return apiFetch(url, { cache: 'no-store', skipActiveLedger: true });
}

export async function apiPost(url: string, body?: any) {
  return apiFetch(url, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
}

export async function apiPut(url: string, body?: any) {
  return apiFetch(url, { method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
}

export async function apiDelete(url: string) {
  return apiFetch(url, { method: 'DELETE' });
}

export async function apiPatch(url: string, body?: any) {
  return apiFetch(url, { method: 'PATCH', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
}

export const DATA_CHANGED_EVENT = 'assetpilot:data-changed';
/** 帳戶、分類或標籤改過了，由 apiFetch 送出，lib/referenceData.ts 會重讀。 */
export const REFERENCE_SCOPE = 'reference';
const REFERENCE_PATH = /^\/api\/(accounts|categories|tags)(?=[/?]|$)/;

export function notifyDataChanged(scope: string) {
  if (typeof window === 'undefined') return;
  window.dispatchEvent(new CustomEvent(DATA_CHANGED_EVENT, { detail: { scope } }));
}

/** 格式化金額 */
export function fmtMoney(n: number | string, currency = 'TWD') {
  const num = Math.round(Number(n) || 0);
  if (currency === 'TWD') return 'NT$ ' + num.toLocaleString('zh-TW');
  return num.toLocaleString('zh-TW') + ' ' + currency;
}

/** 格式化數字 */
export function fmtNum(n: number | string, decimals = 2) {
  return (Number(n) || 0).toFixed(decimals);
}
