import { daysBetween } from '@/lib/chartScale';
import { ACCOUNT_GROUPS, ACCOUNT_KINDS, OTHER_ACCOUNT_KIND, type AccountGroupId, type AccountKindId } from '@/lib/generated/accountKinds';

export type AccountKind = AccountKindId;
/** 種類的分組、圖示與顏色，和 App 用同一份 shared/design/account-kinds.json。 */
export const kindOf = (category: string) => ACCOUNT_KINDS.find(({ id }) => id === category) ?? OTHER_ACCOUNT_KIND;
/** 新增帳戶時可以選的種類。 */
export const KIND_IDS: readonly string[] = ACCOUNT_KINDS.map(({ id }) => id);

/** GET /api/accounts 的一列，只列出畫面用得到的欄位。 */
export interface Account {
  id: string;
  name: string;
  /** 舊資料可能有不認得的類型，會歸到「其他」。 */
  category: AccountKind | (string & {});
  currency: string;
  /** 帳戶幣別的餘額。信用卡欠款是負數。 */
  balance: number;
  /** 換成台幣。沒有匯率時伺服器用 1 計算，要先用 hasNoRate 判斷。 */
  twdAccumulated: number;
  initialBalance: number | null;
  excludeFromTotal: boolean;
  isActive: boolean;
  /** 信用卡由哪個銀行帳戶扣款。 */
  linkedBankId: string | null;
  overseasFeeRate: number | null;
  statementClosingDay: number | null;
  /** 還沒結帳的這一期，cycleEnd 是下一個結帳日。沒有設定結帳日時都是 null。 */
  cycleStart: string | null;
  cycleEnd: string | null;
  cycleSpending: number | null;
  lastCycleStart: string | null;
  lastCycleEnd: string | null;
  lastCycleSpending: number | null;
  /** 上一期帳單在這一期內已經還的。 */
  lastCyclePayment: number | null;
  created_at?: string;
  updatedAt: number;
}

/** GET /api/exchange-rates */
export interface Rates {
  rates: { currency: string; rateToTwd: number }[];
  settings: { autoUpdate: boolean; lastSyncedAt?: number; sharedLedger?: boolean };
}

export const isCard = (account: Pick<Account, 'category'>) => account.category === 'credit_card';
export const round2 = (value: number) => Math.round((value + Number.EPSILON * Math.sign(value)) * 100) / 100;
/** 欠多少，帳戶幣別。沒有欠款是 0。 */
export const debtOf = (account: Pick<Account, 'balance'>) => Math.max(0, -(Number(account.balance) || 0));

/** 這個帳戶沒有匯率，換算的台幣不能用。內建的預設匯率不在清單裡，但換算後的數字會和原幣不同。 */
export function hasNoRate(account: Pick<Account, 'currency' | 'balance' | 'twdAccumulated'>, rates: Rates['rates']) {
  return account.currency !== 'TWD' && Number(account.balance) !== 0 && Number(account.twdAccumulated) === Number(account.balance)
    && !rates.some(({ currency }) => currency === account.currency);
}

export type GroupId = AccountGroupId;

export function groupOf(account: Pick<Account, 'category' | 'isActive'>): GroupId {
  return isCard(account) && !account.isActive ? 'inactive' : kindOf(account.category).group;
}

export type SortBy = 'manual' | 'balance' | 'name';
export interface Arrangement { sort: SortBy; ids: string[] }
export const DEFAULT_ARRANGEMENT: Arrangement = { sort: 'manual', ids: [] };

/** 沒有排過的放在排過的後面，先照種類，再照加入的先後。同一天加入的再看 id，每次讀取才會一樣。 */
export function sortAccounts(accounts: readonly Account[], { sort, ids }: Arrangement): Account[] {
  const place = new Map(ids.map((id, at) => [id, at]));
  const kindAt = ({ category }: Account) => { const at = KIND_IDS.indexOf(category); return at < 0 ? KIND_IDS.length : at; };
  const added = (a: Account, b: Account) => (a.created_at ?? '').localeCompare(b.created_at ?? '') || a.id.localeCompare(b.id);
  return [...accounts].sort((a, b) => {
    if (sort === 'name') return a.name.localeCompare(b.name, 'zh-Hant-TW', { numeric: true }) || added(a, b);
    if (sort === 'balance') {
      // 信用卡是欠得多的在前面。
      const size = (account: Account) => (isCard(account) ? -1 : 1) * (Number(account.twdAccumulated) || 0);
      return size(b) - size(a) || added(a, b);
    }
    return (place.get(a.id) ?? Infinity) - (place.get(b.id) ?? Infinity) || kindAt(a) - kindAt(b) || added(a, b);
  });
}

export interface Group { id: GroupId; accounts: Account[]; /** 台幣合計，只算計入總資產又有匯率的。 */ total: number }

export function groupAccounts(accounts: readonly Account[], arrangement: Arrangement, rates: Rates['rates']): Group[] {
  return ACCOUNT_GROUPS.flatMap((id) => {
    const members = sortAccounts(accounts.filter((account) => groupOf(account) === id), arrangement);
    if (!members.length) return [];
    const counted = members.filter((account) => !account.excludeFromTotal && !hasNoRate(account, rates));
    // 信用卡只加欠款，多繳的算在現金那邊，和總資產的算法相同。
    const total = counted.reduce((sum, account) => sum + (isCard(account) ? Math.min(0, Number(account.twdAccumulated)) : Number(account.twdAccumulated)), 0);
    return [{ id, accounts: members, total: round2(total) }];
  });
}

/**
 * 「現金與銀行」的數字裡，不在同名那一組的部分：證券帳戶、其他帳戶的現金和信用卡多繳的錢。
 * 寫出來，上面的數字和下面的小計才對得起來。
 */
export function cashElsewhere(accounts: readonly Account[], rates: Rates['rates']) {
  let securities = 0, other = 0, prepaid = 0;
  for (const account of accounts) {
    if (account.excludeFromTotal || hasNoRate(account, rates)) continue;
    const value = Number(account.twdAccumulated) || 0;
    if (isCard(account)) prepaid += Math.max(0, value);
    else if (groupOf(account) === 'securities') securities += value;
    else if (groupOf(account) === 'other') other += value;
  }
  return { securities: round2(securities), other: round2(other), prepaid: round2(prepaid) };
}

/** 下一個結帳日和還有幾天，今天結帳是 0。沒有設定結帳日時是 null。 */
export function closingOf(account: Pick<Account, 'cycleEnd'>, today: string) {
  if (!account.cycleEnd || !today) return null;
  return { date: account.cycleEnd, days: Math.max(0, daysBetween(today, account.cycleEnd)) };
}

/** 上一期帳單還差多少，帳戶幣別。沒有設定結帳日時是 null。 */
export function lastBillLeft(account: Pick<Account, 'lastCycleSpending' | 'lastCyclePayment'>) {
  if (account.lastCycleSpending === null || account.lastCycleSpending === undefined) return null;
  return Math.max(0, round2(account.lastCycleSpending - (account.lastCyclePayment ?? 0)));
}

/** `12/24`，和今天不同年時加上年份。 */
export function shortDate(date: string, today = date) {
  const [year, month, day] = date.split('-').map(Number);
  return `${date.slice(0, 4) === today.slice(0, 4) ? '' : `${year}/`}${month}/${day}`;
}
