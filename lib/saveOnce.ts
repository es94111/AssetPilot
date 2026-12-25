// 新增、修改時分清楚「確定沒存」和「不確定有沒有存」。沒收到回應就直接重送會變成兩筆，有兩道保護：
// 重試前先讀清單核對；再送時用同一個 clientRef，第一次晚一點才存好時，伺服器認得出是同一次。
import { ApiResponseError, apiFetch, isUncertain, TIMEOUT_MS } from './clientApi';
import { newQueueId } from './offlineQueueCore';

/** 固定寫進同一本帳的請求。表單開著時換了帳本，也不會存到別本。 */
export interface LedgerApi {
  get: (url: string) => Promise<any>;
  send: (method: 'POST' | 'PUT' | 'PATCH' | 'DELETE', url: string, body?: unknown) => Promise<any>;
}

/** 伺服器說完成了，內容卻看不懂，例如中間的代理回了網頁。 */
export class UnclearReply extends Error {}
/** 畫面自己擋下來的，文字直接給人看。 */
export class Refused extends Error {}

/** 太久沒有回應就不再等，當成沒收到回應。不設的話，儲存中的表單會一直鎖著。 */
async function fetchInTime(url: string, init: RequestInit): Promise<any> {
  const wait = new AbortController(), timer = setTimeout(() => wait.abort(), TIMEOUT_MS);
  try {
    return await apiFetch(url, { ...init, signal: wait.signal });
  } catch (error) {
    throw wait.signal.aborted ? new TypeError('伺服器沒有回應') : error;
  } finally {
    clearTimeout(timer);
  }
}

export function ledgerApi(ledgerId: string): LedgerApi {
  const ledger: Record<string, string> = ledgerId ? { 'x-ledger-id': ledgerId } : {};
  return {
    get: (url) => fetchInTime(url, { cache: 'no-store', headers: ledger }),
    async send(method, url, body) {
      const reply = await fetchInTime(url, {
        method, headers: { ...ledger, 'Content-Type': 'application/json' }, body: body === undefined ? undefined : JSON.stringify(body),
      });
      if (!reply || typeof reply !== 'object' || !Object.keys(reply).length) throw new UnclearReply();
      return reply;
    },
  };
}

/** 不知道有沒有存好：沒收到回應、伺服器出錯、內容看不懂。 */
export const isUnsure = (error: unknown) => error instanceof UnclearReply || isUncertain(error);

export interface OnceOptions<Row extends { id: string; updatedAt?: number | null }, Body> {
  api: LedgerApi;
  url: string;
  /** 清單裡的這一筆是不是剛才送出的內容。 */
  matches: (row: Row, body: Body) => boolean;
  /** 可以直接改成新的內容。不行、伺服器也不接受時，刪掉重新新增。 */
  canUpdate?: (sent: Body, next: Body) => boolean;
}

const rejected = (error: unknown, status: number) => error instanceof ApiResponseError && error.status === status;

/** 新增一筆，重試也只會有一筆，內容是最後送出的那一次。每次打開表單用一個新的。 */
export function createOnce<Row extends { id: string; updatedAt?: number | null }, Body>({ api, url, matches, canUpdate = () => true }: OnceOptions<Row, Body>) {
  const clientRef = newQueueId();
  let known: Set<string> | null = null;
  /** 送出過、不知道結果的內容，新增和修改都算。 */
  const sent: Body[] = [];
  let saved = '', at = 0;

  const rows = async (): Promise<Row[]> => {
    const list = await api.get(url);
    if (!Array.isArray(list)) throw new UnclearReply();
    return list;
  };
  /** clientRefAt 分辨先後：先送的比後送的晚到時，伺服器不會蓋回舊的內容。 */
  const tagged = (body: Body) => ({ ...body, clientRef, clientRefAt: at = Math.max(at + 1, Date.now()) });
  const send = async (method: 'POST' | 'PUT', to: string, body: Body, version = {}) => {
    try {
      return await api.send(method, to, { ...tagged(body), ...version });
    } catch (error) {
      if (isUnsure(error)) sent.push(body);
      throw error;
    }
  };

  /** 把上次其實存好的那一筆換成 body。那一筆已經不在時回傳 false，要重新新增。 */
  async function replace(body: Body): Promise<boolean> {
    // 送出過的都是這個內容，帳上就是它。只要送過別的，改回原本的內容也要送，因為不知道帳上是哪一次的。
    if (sent.every((other) => JSON.stringify(other) === JSON.stringify(body))) return true;
    for (let tries = 1; ; tries += 1) {
      const now = (await rows()).find((row) => row.id === saved);
      if (!now) return false;
      try {
        await send('PUT', `${url}/${saved}`, body, now.updatedAt ? { expectedUpdatedAt: now.updatedAt } : {});
        return true;
      } catch (error) {
        if (rejected(error, 409) && tries < 3) continue; // 讀完到送出之間換了版本，例如自動入帳或上一次的修改才剛做完
        if (!rejected(error, 400) || sent.every((other) => canUpdate(other, body))) throw error;
        await api.send('DELETE', `${url}/${saved}`).catch((reason) => { if (!rejected(reason, 404)) throw reason; });
        return false;
      }
    }
  }

  return async function save(body: Body): Promise<string> {
    if (sent.length && !saved) {
      saved = (await rows()).find((row) => !known?.has(row.id) && sent.some((other) => matches(row, other)))?.id ?? '';
    }
    if (saved) {
      if (await replace(body)) return saved;
      saved = '';
      sent.length = 0;
    }
    known ??= new Set((await rows()).map((row) => row.id));
    const reply = await send('POST', url, body);
    const id = String(reply.id ?? '');
    if (reply.inserted !== false || reply.current === true) return id;
    // 查清單的時候還沒寫完、這次送到時才寫好的那一筆，內容可能是之前的。
    saved = id;
    if (!(await replace(body))) throw new UnclearReply();
    return saved;
  };
}
