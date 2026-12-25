import { apiFetch, isNetworkError, loginUrl } from '@/lib/clientApi';
import { RELAYED } from '../reply';
import type { Known } from './check';
import type { Row } from './mapping';
import type { ModuleRule } from './modules';

export interface Issue { row?: number; reason?: string; type?: string }
export interface ImportReply {
  imported: number;
  /** 沒有寫入的全部筆數，包含錯誤。畫面要分開顯示。 */
  skipped: number;
  errors: Issue[]; warnings: Issue[]; created?: { categories?: string[]; accounts?: string[] };
}
/** 匯入沒有完成。words 是說明的文字鍵，message 是伺服器寫給人看的說明。unsure 是不知道有沒有寫入。 */
export class ImportFailed extends Error {
  constructor(readonly words: string, message = '', readonly unsure = false) { super(message); }
}
const inBook = (ledgerId: string): Record<string, string> => (ledgerId ? { 'x-ledger-id': ledgerId } : {});

export async function sendRows(module: ModuleRule, rows: readonly Row[], ledgerId: string): Promise<ImportReply> {
  let res: Response;
  try {
    res = await fetch(module.importUrl, { method: 'POST', credentials: 'include', headers: { 'Content-Type': 'application/json', ...inBook(ledgerId) }, body: JSON.stringify({ rows, autoCreate: true }) });
  } catch (error) {
    throw new ImportFailed(isNetworkError(error) ? 'features.dataTransfer.messages.importOffline' : 'features.dataTransfer.messages.importFailed', '', true);
  }
  if (res.status === 401) window.location.href = loginUrl();
  const data = await res.json().catch(() => null);
  if (!res.ok) {
    // 我們的伺服器說失敗時已經整批還原。逾時或中間的機器回的錯誤沒有內容，伺服器可能還在寫。
    if (res.status >= 500) throw data?.error && !RELAYED.includes(res.status) ? new ImportFailed('features.dataTransfer.messages.importNotWritten') : new ImportFailed('ui.transfer.import.unsure', '', true);
    const reason = [data?.message, data?.error].find((text) => typeof text === 'string' && text && !/^[\w-]+$/.test(text));
    throw new ImportFailed(res.status === 413 ? 'features.dataTransfer.messages.importTooLarge' : 'features.dataTransfer.messages.importNotWritten', reason);
  }
  if (typeof data?.imported !== 'number') throw new ImportFailed('ui.transfer.import.unsure', '', true);
  return { ...data, skipped: data.skipped ?? 0, errors: data.errors ?? [], warnings: data.warnings ?? [] };
}

export interface ImportProgress { active: boolean; processed?: number; total?: number; phase?: string; completedAt?: number | null }
export const readProgress = (ledgerId: string): Promise<ImportProgress> => apiFetch('/api/imports/progress', { cache: 'no-store', headers: inBook(ledgerId) });

const PAGE = 500;
const MOST = 5000;
/** 檔案的期間裡帳上已經有的交易，用來估計會略過幾筆。太多時不估計，回傳 null。 */
export async function readBooked(dates: readonly string[], ledgerId: string): Promise<Known['transactions']> {
  if (!dates.length) return [];
  let from = dates[0];
  let to = dates[0];
  for (const date of dates) { if (date < from) from = date; if (date > to) to = date; }
  const items: NonNullable<Known['transactions']>[number][] = [];
  for (let page = 1; ; page += 1) {
    const reply = await apiFetch(`/api/transactions?dateFrom=${from}&dateTo=${to}&limit=${PAGE}&page=${page}`, { cache: 'no-store', headers: inBook(ledgerId) });
    if (Number(reply.total) > MOST) return null;
    items.push(...(reply.items ?? []));
    if (items.length >= Number(reply.total) || !reply.items?.length) return items;
  }
}
