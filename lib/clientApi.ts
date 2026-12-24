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
  const res = await fetch(url, {
    ...fetchOptions,
    credentials: fetchOptions.credentials || 'include',
    headers,
  });
  if (res.status === 401) { window.location.href = loginUrl(); throw new ApiResponseError(401, '請先登入'); }
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new ApiResponseError(res.status, errorText(data, res.status), String(data.code || data.error || ''));
  return data;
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
