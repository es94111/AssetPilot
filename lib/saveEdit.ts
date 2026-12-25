// 修改與刪除既有的一筆。送出打開時的版本，別的地方剛改過就停下來讓使用者選，不會默默蓋掉。
import { ApiResponseError } from './clientApi';
import { UnclearReply, type LedgerApi } from './saveOnce';

/** 別的地方剛改過同一筆，latest 是帳上現在的內容。 */
export class EditConflict<Row = unknown> extends Error {
  readonly latest: Row;
  constructor(latest: Row) {
    super('EditConflict');
    this.latest = latest;
  }
}

interface Versioned { id: string; updatedAt?: number | null }

export interface EditTarget<Row extends Versioned> {
  api: LedgerApi;
  /** 這一筆的網址是 url/id。 */
  url: string;
  /** 清單的網址，預設和 url 相同。 */
  list?: string;
  /** 打開時看到的內容和版本。 */
  base: Row;
  /** 使用者看得到、改得了的內容。只有這些不一樣才算別人改過；自動入帳也會換版本，不必問使用者。 */
  contents: (row: Row) => readonly unknown[];
  /** 上一次送出、沒收到回應的內容。帳上變成這樣是自己存的，不是別人改的。 */
  sent?: readonly unknown[] | null;
}

const same = (a: readonly unknown[], b: readonly unknown[]) => JSON.stringify(a) === JSON.stringify(b);
const isStale = (error: unknown) => error instanceof ApiResponseError && error.code === 'OptimisticLockConflict';
const isGone = (error: unknown) => error instanceof ApiResponseError && error.status === 404;

/** 送出 work，版本不對時重讀。settled 是帳上已經是要的樣子，上一次其實有做完。 */
async function attempt<Row extends Versioned>({ api, url, list = url, base, contents, sent }: EditTarget<Row>, work: (version: { expectedUpdatedAt?: number }) => Promise<unknown>, settled: (latest: Row | undefined) => boolean): Promise<void> {
  let version = base.updatedAt;
  for (let tries = 0; ; tries++) {
    try {
      await work(version ? { expectedUpdatedAt: version } : {});
      return;
    } catch (error) {
      if (!isStale(error)) throw error;
      const rows = await api.get(list);
      if (!Array.isArray(rows)) throw new UnclearReply();
      const latest = (rows as Row[]).find((row) => row.id === base.id);
      if (settled(latest)) return;
      if (!latest) throw error;
      const now = contents(latest);
      if (!(same(now, contents(base)) || (sent && same(now, sent))) || tries >= 2) throw new EditConflict(latest);
      version = latest.updatedAt;
    }
  }
}

/** 修改一筆。wanted 是 body 存好之後 contents 會是什麼。 */
export const saveEdit = <Row extends Versioned>(target: EditTarget<Row>, body: object, wanted: readonly unknown[]) =>
  attempt(target, (version) => target.api.send('PUT', `${target.url}/${target.base.id}`, { ...body, ...version }), (latest) => latest !== undefined && same(target.contents(latest), wanted));

/** 刪除一筆。已經不在了也算刪好。 */
export const removeEdit = <Row extends Versioned>(target: EditTarget<Row>) =>
  attempt(target, (version) => target.api.send('DELETE', `${target.url}/${target.base.id}`, version).catch((error: unknown) => { if (!isGone(error)) throw error; }), (latest) => latest === undefined);
