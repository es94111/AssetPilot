import { ApiResponseError, BAD_REPLY, badReply, errorText, isUncertain } from '@/lib/clientApi';

/** 逾時或中間的機器回的錯誤。伺服器可能還在做，就算附了說明也不知道結果。 */
export const RELAYED = [408, 502, 504];

/**
 * 不知道伺服器有沒有做完。備份、還原與匯入失敗時，伺服器自己會回說明（有錯誤代碼），那是確定沒有做，
 * 其他的沒收到回應、逾時、內容看不懂都要說不確定，不能說失敗。
 */
export const isUnsure = (error: unknown) => isUncertain(error)
  && !(error instanceof ApiResponseError && error.code && error.code !== BAD_REPLY && !RELAYED.includes(error.status));

/** 讀出回應的內容，不成功時丟出 ApiResponseError。explain 決定要顯示的說明。 */
export async function readReply<T extends object>(res: Response, explain: (status: number, data: object) => string = (status, data) => errorText(data, status)): Promise<T> {
  const data = await res.json().catch(() => undefined);
  if (!res.ok) throw new ApiResponseError(res.status, explain(res.status, data ?? {}), String(data?.code || data?.error || ''));
  if (!data || typeof data !== 'object') throw badReply();
  return data as T;
}
