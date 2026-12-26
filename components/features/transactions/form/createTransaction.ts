import { bookedId, justInserted, matchesBooked } from '@/lib/bookedContent';
import { ApiResponseError, BAD_REPLY, apiDelete, apiGet, apiPost, apiPut, badReply, isNetworkError, isUncertain } from '@/lib/clientApi';
import { newQueueId } from '@/lib/offlineQueueCore';

export type CreateRequest = { url: string; body: Record<string, unknown> };

/**
 * 一次新增。unsure 是送出後沒有收到回應的內容，伺服器可能已經記好。
 * changed 表示那一筆後來可能又被改成別的內容，這時就算內容和 unsure 相同也要再更新一次。
 */
export type CreateAttempt = { ref: string; unsure: CreateRequest | null; changed: boolean };

export const newCreateAttempt = (): CreateAttempt => ({ ref: newQueueId(), unsure: null, changed: false });

const sameRequest = (a: CreateRequest, b: CreateRequest) => JSON.stringify(a) === JSON.stringify(b);

/** 伺服器看過內容後拒絕，確定沒有記下來。登入過期或太頻繁不算，因為還沒看內容。 */
const isRefused = (error: unknown) => error instanceof ApiResponseError && [400, 404, 409, 413, 422].includes(error.status);

export interface CreateOptions {
  /** 帳上可能已經變了，重新讀取後面的畫面。 */
  reload: () => void;
  /** 上次那一筆還不確定、現在又連不上時的說明。 */
  unsureMessage: () => string;
  /** 固定的識別碼。關掉網頁再來、換到 App，伺服器都認得是同一筆。 */
  ref?: string;
  /** 不是這次送出的那一筆就留著原樣，回傳的 existed 是 true。它後來可能又改過，不能蓋掉。 */
  keepExisting?: boolean;
}

/** 新增一筆，並保證不會因為沒收到回應而記成兩筆。每次開啟表單用一個新的。 */
export function createTransactionSender({ reload, unsureMessage, ref, keepExisting }: CreateOptions) {
  // 內容沒改時，重按儲存沿用同一個識別碼，伺服器才認得是同一筆。
  let attempt = { ...newCreateAttempt(), ...(ref && { ref }) };
  /** 識別碼是從留下的內容接續來的，別的分頁可能也用它記過。 */
  let resumed = false;
  const renew = () => { attempt = newCreateAttempt(); resumed = false; };

  /**
   * 送出新增。上次沒有收到回應時，伺服器可能已經記好：
   * 內容沒改就用同一個識別碼重送，伺服器不會再新增。內容改過就先處理上次那一筆。
   *
   * remember 把識別碼和這次的內容一起存進瀏覽器。每次送出以前、換識別碼的當下都要存，
   * 任何一步中斷（分頁當掉、一直等不到回應），下次接續才知道帳上可能已經有哪一筆。
   */
  async function create(request: CreateRequest, remember: (attempt: CreateAttempt) => void = () => {}): Promise<any> {
    const { unsure, changed } = attempt;
    const mark = () => remember({ ...attempt, unsure: attempt.unsure ?? request });
    mark();
    if (unsure && (changed || !sameRequest(unsure, request))) {
      const updated = await settleUnsure(unsure, request, mark);
      if (updated) return updated;
      mark();
    }
    const known = !resumed && !attempt.unsure;
    let reply: any;
    try {
      reply = await apiPost(request.url, { ...request.body, clientRef: attempt.ref });
      if (!bookedId(reply)) throw badReply();
    } catch (error) {
      if (isRefused(error)) attempt.unsure = null;
      else if (isUncertain(error)) {
        attempt.unsure = request;
        if (!isNetworkError(error)) reload(); // 其實已經記好時，後面的清單看得到
      }
      throw error;
    }
    if (keepExisting && !unsure && reply.inserted === false) return { ...reply, existed: true };
    if (justInserted(reply, request.body) && (known || !request.body.fromAccountId)) return reply;
    attempt.unsure = request;
    try {
      return await checkBooked(reply, request, remember, mark);
    } catch (error) {
      reload();
      // 帳上已經有這個識別碼，內容可能不同。離線佇列分不清楚，所以留在表單，請使用者連線後再存。
      throw isNetworkError(error) ? new Error(unsureMessage()) : error;
    }
  }

  /** 伺服器說早就有這一筆：讀帳上的內容核對，和這次的不同就改成這次的。 */
  async function checkBooked(reply: any, request: CreateRequest, remember: (attempt: CreateAttempt) => void, mark: () => void): Promise<any> {
    const id = bookedId(reply);
    const booked = await apiGet(`/api/transactions/${id}`);
    const same = matchesBooked({ ...booked, fxFee: reply.fxFee }, request.body);
    if (!request.body.fromAccountId) {
      if (!same) {
        attempt.changed = true;
        mark();
        await apiPut(`/api/transactions/${id}`, { ...request.body, expectedUpdatedAt: booked.updatedAt });
      }
      return { ...reply, inserted: false };
    }
    if (same) return { ...reply, inserted: false };
    await apiDelete(`/api/transactions/${id}`); // 轉帳不能改帳戶，刪掉重記
    renew();
    return create(request, remember);
  }

  /** 弄清楚上次那一筆有沒有記好。直接更新成新內容時回傳那一筆，否則回傳 null，由呼叫端重新新增。 */
  async function settleUnsure(unsure: CreateRequest, request: CreateRequest, mark: () => void): Promise<any> {
    try {
      let earlier: any;
      try {
        earlier = await apiPost(unsure.url, { ...unsure.body, clientRef: attempt.ref });
        if (!bookedId(earlier)) throw badReply();
      } catch (error) {
        if (!isRefused(error)) throw error;
        attempt.unsure = null; // 舊的內容不合規定，表示沒有記下來
        return null;
      }
      if (unsure.url === request.url && !earlier.transferOut) {
        attempt.changed = true;
        mark();
        try {
          await apiPut(`/api/transactions/${earlier.id}`, request.body); // 發票與照片留在同一筆
        } catch (error) {
          reload(); // 沒收到回應時可能已經改好
          throw error;
        }
        return { ...earlier, inserted: false };
      }
      // 轉帳不能改幣別與對方帳戶，收支也不能改成轉帳，所以刪掉重記。
      await apiDelete(`/api/transactions/${bookedId(earlier)}`);
    } catch (error) {
      if (isUncertain(error)) reload();
      // 離線佇列不知道要先處理上次那一筆，所以留在表單，請使用者連線後再存。
      throw isNetworkError(error) ? new Error(unsureMessage()) : error;
    }
    renew();
    reload();
    return null;
  }

  return {
    create,
    /** 離線佇列要用同一個識別碼。 */
    get ref() { return attempt.ref; },
    /** 上次送出沒有收到回應，可能已經記好。 */
    get unsure() { return attempt.unsure !== null; },
    snapshot: (): CreateAttempt => ({ ...attempt }),
    restore: (saved: CreateAttempt) => { attempt = { ...saved }; resumed = true; },
    /** 下一筆要用新的識別碼。 */
    renew,
  };
}

/** 回應不是我們的伺服器給的。 */
export const isBadReply = (error: unknown) => error instanceof ApiResponseError && error.code === BAD_REPLY;
