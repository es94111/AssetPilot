import { ApiResponseError } from '@/lib/clientApi';
import { isUnsure, UnclearReply, type LedgerApi } from '@/lib/saveOnce';

interface Options<Row extends { id: string }, Reply> {
  api: LedgerApi;
  url: string;
  /** 從清單的回應取出還有效的那幾筆。 */
  rows: (reply: any) => Row[];
  /** 剛才建立的是不是這一筆。 */
  matches: (row: Row, body: any) => boolean;
  /** 只顯示一次的內容。拿不到就等於沒有建立。 */
  secretOf: (reply: Reply) => unknown;
}

/**
 * 建立只顯示一次的權杖或密鑰。沒收到回應時，伺服器可能已經建好，但內容再也看不到，
 * 所以再試一次會先把那一個刪掉再重新建立，不會留下沒有人拿到、卻一直有效的權杖。
 */
export function createSecretOnce<Row extends { id: string }, Reply>({ api, url, rows, matches, secretOf }: Options<Row, Reply>) {
  let known: Set<string> | null = null;
  const lost: unknown[] = [];
  const read = async () => {
    const reply = await api.get(url);
    if (!reply || typeof reply !== 'object') throw new UnclearReply();
    return rows(reply);
  };
  return async function create(body: object): Promise<Reply> {
    if (known && lost.length) {
      const before = known;
      for (const row of (await read()).filter((item) => !before.has(item.id) && lost.some((sent) => matches(item, sent)))) {
        await api.send('DELETE', `${url}/${encodeURIComponent(row.id)}`).catch((error) => { if (!(error instanceof ApiResponseError && error.status === 404)) throw error; });
      }
      lost.length = 0;
    }
    known ??= new Set((await read()).map(({ id }) => id));
    try {
      const reply = await api.send('POST', url, body) as Reply;
      if (!secretOf(reply)) throw new UnclearReply();
      return reply;
    } catch (error) {
      if (isUnsure(error)) lost.push(body);
      throw error;
    }
  };
}
