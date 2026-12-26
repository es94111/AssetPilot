import { ApiResponseError, isNetworkError, LEDGER_GONE } from '@/lib/clientApi';
import { newQueueId } from '@/lib/offlineQueueCore';

/**
 * 股票、股利、定期定額的新增。沒有收到明確的回應時（斷線、逾時、伺服器出錯、內容不是預期的格式），
 * 兩道保護讓重按不會變成兩筆：先查清單裡有沒有剛才那一筆；再送時用同一個 clientRef，伺服器認得出是同一次。
 */
export type SaveOutcome =
  /** 確定存好了。earlier：是上一次送出的那一筆，已經換成現在的內容，沒有多一筆。 */
  | { status: 'saved'; id: string; earlier: boolean }
  /** 查過了，確定沒有存到。 */
  | { status: 'absent' }
  /** 沒有網路，根本沒有送出。 */
  | { status: 'offline' }
  /** 送出了，但查不到有沒有存好。 */
  | { status: 'unsure' }
  /** 上一次有存到，但不知道有沒有換成現在的內容。再按一次會重做，結果相同。 */
  | { status: 'changing' };

export interface SaveOnceOptions {
  /** 現在有沒有網路。 */
  online: () => boolean;
  /** 查不到時隔多久再查一次，伺服器可能還在寫。 */
  wait: () => Promise<void>;
}

export interface NewRecord {
  /** 送出。ref 要放進內容的 clientRef。 */
  send: (ref: string) => Promise<unknown>;
  /** 清單裡和這次內容相同、而且之前沒有的那一筆的識別碼，沒有就是 null。 */
  find: () => Promise<string | null>;
  /** 把上一次存到的那一筆換成現在的內容。 */
  update: (id: string) => Promise<unknown>;
}

const pause = () => new Promise<void>((resolve) => { setTimeout(resolve, 1500); });

/** 伺服器看過內容後拒絕，確定沒有存。說明直接給使用者看。 */
export const isRefused = (error: unknown) => error instanceof ApiResponseError && error.status >= 400 && error.status < 500 && error.status !== 408;

/** 只能看、不能改的帳本。帳本不在了也是 403，但要照伺服器的說明寫。 */
export const isReadOnly = (error: unknown) => error instanceof ApiResponseError && error.status === 403 && error.code !== LEDGER_GONE;

/** 每次打開表單用一個新的。 */
export function createSaveOnce({ online, wait }: SaveOnceOptions = { online: () => navigator.onLine !== false, wait: pause }) {
  let ref = newQueueId();
  /** 上次送出、還不知道有沒有存好的那一筆要怎麼找。 */
  let pending: (() => Promise<string | null>) | null = null;
  /** 上次其實有存到的那一筆，之後只修改它。 */
  let earlier: string | null = null;
  let tied = false;

  function saved(id: string, again: boolean): SaveOutcome {
    ref = newQueueId(); // 之後再存是另一筆
    pending = earlier = null;
    tied = false;
    return { status: 'saved', id, earlier: again };
  }

  /** 查上一次送出的有沒有存好。 */
  async function look(tries: number): Promise<string | 'absent' | 'unsure'> {
    for (let attempt = 1; ; attempt += 1) {
      let id: string | null;
      try {
        id = await pending!();
      } catch {
        return 'unsure';
      }
      if (id) return id;
      if (attempt >= tries) return 'absent';
      await wait();
    }
  }

  async function check(tries = 1): Promise<SaveOutcome> {
    if (!pending) return { status: 'absent' };
    const found = await look(tries);
    return found === 'absent' || found === 'unsure' ? { status: found } : saved(found, true);
  }

  /** 換成現在的內容。那一筆後來又被刪掉時回傳 null，要重新新增。 */
  async function rewrite(id: string, update: NewRecord['update']): Promise<SaveOutcome | null> {
    try {
      const reply = await update(id) as { ok?: unknown } | null;
      return reply?.ok === true ? saved(id, true) : { status: 'changing' };
    } catch (error) {
      if (error instanceof ApiResponseError && error.status === 404) {
        earlier = null;
        return null;
      }
      if (isRefused(error)) throw error;
      return { status: 'changing' };
    }
  }

  return {
    get unsure() { return pending !== null; },
    /** 有一次送出後沒收到回應，那一筆可能晚一點才存好。這時不能換股票，否則會改到別檔的紀錄。 */
    get tied() { return tied; },
    check: () => check(),
    /** 送出一筆。伺服器拒絕時丟出原本的錯誤。 */
    async save({ send, find, update }: NewRecord): Promise<SaveOutcome> {
      if (!earlier && pending) {
        // 上次查過沒有，但伺服器可能晚一點才寫完，再送以前一定再查一次。
        const found = await look(1);
        if (found === 'unsure') return { status: 'unsure' };
        if (found !== 'absent') earlier = found;
      }
      const rewritten = earlier && await rewrite(earlier, update);
      if (rewritten) return rewritten;

      pending = null;
      const connected = online();
      try {
        const reply = await send(ref) as { id?: unknown; inserted?: unknown } | null;
        if (typeof reply?.id === 'string' && reply.id) {
          if (reply.inserted !== false) return saved(reply.id, false);
          // 查的時候還沒寫完、送出時才寫好的那一筆。內容可能是之前的。
          earlier = reply.id;
          return await rewrite(earlier, update) ?? { status: 'absent' };
        }
      } catch (error) {
        if (isRefused(error)) throw error;
        if (isNetworkError(error) && !connected) return { status: 'offline' };
      }
      pending = find;
      tied = true;
      return check(2);
    },
  };
}
export type SaveOnce = ReturnType<typeof createSaveOnce>;
