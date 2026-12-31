import { ApiResponseError } from '@/lib/clientApi';

/** 寄給我、還沒回覆的一份邀請。加入以前看得到的就這些，帳本識別碼、成員與金額要加入以後才有。 */
export interface ReceivedInvite {
  id: string;
  ledgerName: string;
  role: 'editor' | 'viewer';
  /** 沒有設定名稱時是空字串，畫面改用信箱。 */
  inviterName: string;
  inviterEmail: string;
  expiresAt: number;
}

/** 最近加入我的共用帳本的人。 */
export interface RecentJoin { ledgerId: string; ledgerName: string; name: string; email: string; joinedAt: number }

/** GET /api/ledgers/invitations，首頁、鈴鐺與帳本頁共用這一份。 */
export interface Received {
  /** 新的在前。 */
  invitations: readonly ReceivedInvite[];
  /** 寄到這個信箱、但還沒證明信箱是本人的份數。證明以後才看得到內容。 */
  unverified: number;
  joined: readonly RecentJoin[];
}
export const NOTHING: Received = { invitations: [], unverified: 0, joined: [] };

/** 名稱是別人自己取的。換行和會改變文字方向的字元拿掉，才不會排成像網站說的話。和 App 的 _plain 相同。 */
const plain = (text: string) => text.replace(/[\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]/g, '').replace(/\s+/g, ' ').trim();
/** 把伺服器給的一份內容裡，別人取的名稱都整理過。 */
export function plainNames<T extends object>(row: T): T {
  const names = ['ledgerName', 'inviterName', 'inviterEmail', 'name', 'email'];
  return Object.fromEntries(Object.entries(row).map(([key, value]) => [key, names.includes(key) && typeof value === 'string' ? plain(value) : value])) as T;
}
export const readReceived = (reply: Partial<Received> | null): Received => ({
  invitations: (reply?.invitations ?? []).map(plainNames), unverified: reply?.unverified ?? 0, joined: (reply?.joined ?? []).map(plainNames),
});

/** 剛加入的那一本。role 是現在的權限，重複加入時可能和邀請上的不同。 */
export interface JoinedLedger { ledgerId: string; ledgerName: string; role: string }

/** 清單裡的用識別碼回覆；從信裡打開的用權杖，順便證明信箱是本人的。 */
export type InviteKey = { invitationId: string } | { token: string };

export const inviterOf = ({ inviterName, inviterEmail }: Pick<ReceivedInvite, 'inviterName' | 'inviterEmail'>) => inviterName || inviterEmail;
export const joinerOf = ({ name, email }: Pick<RecentJoin, 'name' | 'email'>) => name || email;

/** 第一張卡片的標題，和首頁「待處理」那張卡片。原本按的按鈕不見時，焦點移到這裡。 */
export const FIRST_INVITE = 'first-invite';
export const HOME_TODO = 'home-todo';

/** 剩不到一天時，收起來的邀請再展開一次。 */
export const SOON_MS = 24 * 60 * 60_000;
export const isSoon = (expiresAt: number, now: number) => expiresAt - now < SOON_MS;
/** 下一個畫面會變的時間：進入最後一天，或到期。都過了就是 Infinity。 */
export const nextChange = (invites: readonly ReceivedInvite[], now: number) =>
  Math.min(...invites.flatMap(({ expiresAt }) => [expiresAt - SOON_MS, expiresAt]).filter((at) => at > now));

// ── 這台裝置記得的事 ──

/** 收起來的時候是剛收到（new），還是已經剩不到一天（soon）。 */
type PutAway = 'new' | 'soon';
export interface InviteMemory {
  /** 按過「晚點再說」的邀請。 */
  later: Readonly<Record<string, PutAway>>;
  /** 看過「誰加入了」的那幾則。 */
  joins: readonly string[];
}
const EMPTY: InviteMemory = { later: {}, joins: [] };

/** 存在瀏覽器裡的內容可能是舊版、被改過或壞掉的，讀不懂就當成什麼都沒記。 */
export function readMemory(text: string | null): InviteMemory {
  try {
    const { later, joins } = JSON.parse(text ?? '{}') ?? {};
    return {
      later: Object.fromEntries(Object.entries(later ?? {}).filter((entry): entry is [string, PutAway] => entry[1] === 'new' || entry[1] === 'soon')),
      joins: Array.isArray(joins) ? joins.filter((key) => typeof key === 'string') : [],
    };
  } catch {
    return EMPTY;
  }
}

/** 沒證明信箱以前看不到是哪幾份，用份數當名字：多一份就再提醒一次。 */
const unverifiedKey = (count: number) => `unverified:${count}`;

/** 首頁要展開哪一張：最新的、還沒收起來的那一張。剛收到時收過的，剩不到一天時再展開一次。 */
export function toExpand({ invitations, unverified }: Received, { later }: InviteMemory, now: number): ReceivedInvite | 'unverified' | null {
  const open = invitations.find(({ id, expiresAt }) => !later[id] || (later[id] === 'new' && isSoon(expiresAt, now)));
  return open ?? (unverified > 0 && !later[unverifiedKey(unverified)] ? 'unverified' : null);
}

/**
 * 按了「晚點再說」。卡片上寫了還有幾個，所以其他的一起收，不會關一張又跳一張；
 * 但剩不到一天的那幾張還是會各自展開一次。只留現在還在的，舊的跟著清掉。
 */
export function putAway({ invitations, unverified }: Received, memory: InviteMemory, now: number, shown?: ReceivedInvite): InviteMemory {
  const later: Record<string, PutAway> = Object.fromEntries(invitations.map(({ id }) => [id, memory.later[id] ?? 'new']));
  if (shown) later[shown.id] = isSoon(shown.expiresAt, now) ? 'soon' : 'new';
  if (unverified) later[unverifiedKey(unverified)] = 'new';
  return { ...memory, later };
}

export const joinKey = ({ ledgerId, email, joinedAt }: RecentJoin) => `${ledgerId}|${email}|${joinedAt}`;
export const unseenJoins = ({ joined }: Received, { joins }: InviteMemory) => joined.filter((join) => !joins.includes(joinKey(join)));
/** 清單裡的都看過了。伺服器只給七天內的，更早的不用留。 */
export const seeJoins = ({ joined }: Received, memory: InviteMemory): InviteMemory => ({ ...memory, joins: joined.map(joinKey) });

// ── 從連結打開 ──

/** POST /api/ledgers/invitations/preview。mine 是 false 時只有前五項，state 一定是 pending。 */
export interface InvitePreview extends Partial<Omit<ReceivedInvite, 'expiresAt'>> {
  state: 'pending' | 'expired' | 'declined' | 'revoked' | 'accepted';
  /** 現在登入的信箱就是受邀的信箱。 */
  mine: boolean;
  /** 遮住一部分的受邀信箱。 */
  emailHint: string;
  /** 這個信箱照現在的規則能不能建立帳號，不代表有沒有帳號。 */
  canRegister: boolean;
  expiresAt: number;
  /** 已經是成員才有。 */
  ledgerId?: string;
}

/** 打開連結看到哪一種畫面。legacy 是伺服器還沒更新，只知道有這個連結。 */
export type LinkState = 'offer' | 'wrong' | 'expired' | 'revoked' | 'refused' | 'already' | 'gone' | 'broken' | 'legacy' | 'unread';

const MINE: Record<InvitePreview['state'], LinkState> = { pending: 'offer', expired: 'expired', declined: 'refused', revoked: 'revoked', accepted: 'already' };
export const linkState = ({ mine, state }: InvitePreview): LinkState => (mine ? MINE[state] ?? 'gone' : 'wrong');

/** 伺服器還沒有這個 API。我們自己回的錯誤一定有原因，沒有的就是找不到這個網址。 */
export const isMissingApi = (error: unknown) => error instanceof ApiResponseError && (error.status === 405 || (error.status === 404 && !error.code));

export function linkProblem(error: unknown): LinkState {
  if (isMissingApi(error)) return 'legacy';
  return error instanceof ApiResponseError && error.status === 404 ? 'gone' : 'unread';
}

/** 按下加入時伺服器說不行。409 是還沒更新的伺服器，新的會直接當成加入。其他的錯誤不在這裡處理。 */
export type JoinProblem = 'wrong' | 'gone' | 'already';
export function joinProblem(error: unknown, key: InviteKey): JoinProblem | null {
  if (!(error instanceof ApiResponseError)) return null;
  if (error.status === 403 && 'token' in key) return 'wrong'; // 只有連結可能是寄給別人的
  return error.status === 404 ? 'gone' : error.status === 409 ? 'already' : null;
}

/** Apple「隱藏我的電子郵件」產生的轉寄信箱，一定和邀請上寫的不一樣。 */
export const isRelay = (email: string) => /@(?:privaterelay\.appleid|private\.icloud)\.com$/i.test(email);

// ── 傳給對方 ──

/** 看邀請的那一頁。沒有權杖，轉傳出去也不會讓別人加入。 */
export const INVITED_PATH = '/settings/ledgers?invited=1';
/** LINE 看到最後那個參數，會改用手機的瀏覽器打開；在 LINE 裡面登不進去。 */
export const shareUrl = (origin: string) => `${origin}${INVITED_PATH}&openExternalBrowser=1`;
/** 打開 LINE 選要傳給誰。只有手機的 LINE 認得，電腦只會看到 LINE 的首頁。 */
export const lineShareUrl = (text: string) => `https://line.me/R/share?text=${encodeURIComponent(text)}`;
