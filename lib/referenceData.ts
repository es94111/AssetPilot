/**
 * 帳戶、分類、標籤：交易清單和記一筆共用同一份，只在記憶體，同時只發一次請求。
 * 以「使用者＋帳本」為鍵，換人、換帳本或登出後讀不到上一份。
 */
import { REFERENCE_SCOPE, DATA_CHANGED_EVENT, apiGet, finishedWrites } from './clientApi';

export interface ReferenceData {
  accounts: any[];
  categories: any[];
  /** null 是標籤還沒讀到，帳戶與分類仍然能用。 */
  tags: any[] | null;
}

let memory: { key: string; data: ReferenceData } | null = null;
let flight: { key: string; promise: Promise<ReferenceData> } | null = null;
let listening = false;
const watchers = new Set<() => void>();
const tell = () => { for (const watcher of [...watchers]) watcher(); };

/** 還不知道是誰、哪一本時是空字串，什麼都不讀。 */
export const referenceKey = (userId: string | null | undefined, ledgerId: string) => (userId && ledgerId ? `${userId}|${ledgerId}` : '');

/** 上次讀到的內容。 */
export const rememberedReference = (key: string) => (key && memory?.key === key ? memory.data : null);

export function watchReference(watcher: () => void) {
  watchers.add(watcher);
  return () => { watchers.delete(watcher); };
}

/** 剛讀好的帳戶可以再給別人用多久。只夠同一次開頁、同一次改完之後的幾個地方共用。 */
const SHARE_MS = 2000;
/** page 是頁面自己的清單，form 是記一筆、篩選等共用的那一份。 */
type Taker = 'page' | 'form';
let shared: { ledger: string; owner: string; writes: number; takers: Set<Taker>; promise: Promise<any> } | null = null;

/**
 * 讀帳戶。頁面的清單和記一筆的表單會在同一時間各要一次，這裡只送一次請求，兩邊拿同一份。
 * 同一個地方再要一次，就是要最新的，會真的再讀。送出之後有任何寫入、換帳本或換人，也不共用。
 */
export function readAccounts(taker: Taker, ledger: string, owner = ''): Promise<any> {
  listen();
  const usable = shared && shared.ledger === ledger && shared.writes === finishedWrites() && !shared.takers.has(taker)
    && (!owner || !shared.owner || shared.owner === owner);
  if (usable) {
    shared!.owner ||= owner;
    shared!.takers.add(taker);
    return shared!.promise;
  }
  const own: NonNullable<typeof shared> = { ledger, owner, writes: finishedWrites(), takers: new Set([taker]), promise: apiGet('/api/accounts') };
  shared = own;
  const drop = () => { if (shared === own) shared = null; };
  own.promise.then(() => { setTimeout(drop, SHARE_MS); }, drop);
  return own.promise;
}

/** 換人或登出：剛讀好的帳戶不能再給別人用。 */
export function forgetAccounts() { shared = null; }

/** 別的頁面改了帳戶、分類或標籤：正在路上的那一次可能是舊的，重新讀，看著這一份的畫面一起換。 */
function listen() {
  if (listening || typeof window === 'undefined') return;
  listening = true;
  window.addEventListener(DATA_CHANGED_EVENT, (event) => {
    const scope = (event as CustomEvent).detail?.scope;
    // 改帳戶一定先送過寫入，那時已經重讀了，跟著來的 accounts 通知可以用同一份。
    if (scope !== 'accounts') shared = null;
    const key = flight?.key ?? memory?.key;
    if (key && scope === REFERENCE_SCOPE) loadReference(key, true).catch(() => {});
  });
}

async function read(key: string): Promise<ReferenceData> {
  const [owner, ledger] = key.split('|');
  const [accounts, categories, tags] = await Promise.all([
    readAccounts('form', ledger, owner), apiGet('/api/categories'), apiGet('/api/tags').catch(() => null),
  ]);
  return { accounts, categories, tags: Array.isArray(tags) ? tags : rememberedReference(key)?.tags ?? null };
}

/** 重新讀取。同一份正在讀的話就等那一次。fresh 表示剛改過，不能用正在路上的那一次。 */
export function loadReference(key: string, fresh = false): Promise<ReferenceData> {
  listen();
  if (!fresh && flight?.key === key) return flight.promise;
  if (memory && memory.key !== key) memory = null;
  const own: { key: string; promise: Promise<ReferenceData> } = { key, promise: read(key).then((data) => {
    if (flight !== own) return follow(key) ?? data;
    flight = null;
    memory = { key, data };
    tell();
    return data;
  }, (error) => {
    const newer = flight !== own && follow(key);
    if (newer) return newer;
    if (flight === own) flight = null;
    throw error;
  }) };
  flight = own;
  return own.promise;
}

/** 被後來的一次取代了，以後來的為準。 */
const follow = (key: string) => (flight?.key === key ? flight.promise : rememberedReference(key));

/** 登出或換人：只留下這個人的，正在路上的也不要。 */
export function forgetReference(exceptUserId: string | null) {
  if (!exceptUserId || (shared?.owner && shared.owner !== exceptUserId)) shared = null;
  const mine = (key: string) => !!exceptUserId && key.startsWith(`${exceptUserId}|`);
  if (flight && !mine(flight.key)) flight = null;
  if (memory && !mine(memory.key)) { memory = null; tell(); }
}
