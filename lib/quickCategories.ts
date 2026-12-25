/**
 * 記一筆的分類建議，規則和手機 App 相同。
 *
 * 從近 90 天的交易整理出每個分類常在什麼時間用、上次用哪個帳戶。只留識別碼和次數，
 * 沒有金額與備註，存在這個瀏覽器。
 */
import { countAccountUses } from './accountOrder';
import { addCalendarDays } from './calendarDates';
import { partsInTz } from './userTime';

export type EntryType = 'expense' | 'income';

export interface QuickCategory {
  id: string;
  name: string;
  type: string;
  parentId?: string | null;
}

export interface HabitRow {
  type: string;
  date: string;
  createdAt?: number | string | null;
  categoryId?: string | null;
  accountId?: string | null;
  isFxFee?: boolean;
  sourceRecurringId?: string | null;
}

interface CategoryUse {
  total: number;
  account?: string;
  /** 每半小時一格，0～47。 */
  slots: Record<number, number>;
}

export interface Habits {
  samples: Record<EntryType, number>;
  uses: Record<string, CategoryUse>;
  /** 最近一次用的帳戶。 */
  account?: string;
  /** 每個帳戶最近 30 天用了幾次，排帳戶的順序用。以前存的沒有這一項。 */
  accountUses?: Record<string, number>;
  /** 第二排固定的分類，一個月最多換一次。 */
  pinned: Partial<Record<EntryType, string[]>>;
  month: string;
}

export interface Arrangement {
  /** 第一排：這個時間常用，不含第二排的。 */
  now: string[];
  /** 第二排：最常用的，位置固定。 */
  fixed: string[];
  /** 矮螢幕只有一排時，同樣十個依這個時間最可能用到的順序。 */
  likely: string[];
  /** 依使用者的紀錄排的。false 是紀錄還太少，用預設順序。 */
  personal: boolean;
}

export const HABIT_DAYS = 90;
/** 少於這個筆數就用預設的分類。 */
const ENOUGH = 20;
const ROW = 5;
const NEAR_MINUTES = 90;

/** 還沒有足夠紀錄時，先放大家常用的，再照分類清單的順序。 */
const COMMON = ['早餐', '午餐', '晚餐', '飲料', '咖啡', '點心', '捷運', '大眾運輸', '公車', '日用品', '超市', '食材', '停車', '加油'];

export function buildHabits(rows: readonly HabitRow[], today: string, timezone: string, previous?: Habits | null): Habits {
  const habits: Habits = { samples: { expense: 0, income: 0 }, uses: {}, accountUses: countAccountUses(rows, today), pinned: {}, month: today.slice(0, 7) };
  const recent = addCalendarDays(today, -30) ?? today;
  const latest = new Map<string, string>();
  const types = new Map<string, string>();
  let lastSeen = '';
  for (const row of rows) {
    if ((row.type !== 'expense' && row.type !== 'income') || !row.categoryId) continue;
    // 未來的、手續費、固定收支都不是使用者當下記的，不代表習慣。
    if (row.date > today || row.isFxFee || row.sourceRecurringId) continue;
    habits.samples[row.type] += 1;
    types.set(row.categoryId, row.type);
    const use = (habits.uses[row.categoryId] ??= { total: 0, slots: {} });
    const weight = row.date >= recent ? 2 : 1;
    use.total += weight;
    const created = row.createdAt ? new Date(row.createdAt).getTime() : NaN;
    if (Number.isFinite(created)) {
      const at = partsInTz(timezone, created);
      const day = `${at.year}-${String(at.month).padStart(2, '0')}-${String(at.day).padStart(2, '0')}`;
      // 事後補記的帳，建立時間不是消費時間。
      if (day === row.date) {
        const slot = Math.floor((at.hour * 60 + at.minute) / 30);
        use.slots[slot] = (use.slots[slot] ?? 0) + weight;
      }
    }
    if (!row.accountId) continue;
    const seen = `${row.date} ${String(Number.isFinite(created) ? created : 0).padStart(15, '0')}`;
    if (seen > (latest.get(row.categoryId) ?? '')) {
      latest.set(row.categoryId, seen);
      use.account = row.accountId;
    }
    if (seen > lastSeen) {
      lastSeen = seen;
      habits.account = row.accountId;
    }
  }
  for (const type of ['expense', 'income'] as const) {
    const kept = previous?.month === habits.month ? previous.pinned[type] : undefined;
    if (kept?.length) {
      habits.pinned[type] = kept;
    } else if (habits.samples[type] >= ENOUGH) {
      habits.pinned[type] = Object.keys(habits.uses)
        .filter((id) => types.get(id) === type)
        .sort((a, b) => habits.uses[b]!.total - habits.uses[a]!.total || (a < b ? -1 : 1))
        .slice(0, ROW);
    }
  }
  return habits;
}

/** 一天中某個時間前後 90 分鐘的次數，跨過午夜也算。 */
function usesAround(use: CategoryUse | undefined, minute: number) {
  let sum = 0;
  for (const [slot, count] of Object.entries(use?.slots ?? {})) {
    const gap = Math.abs(Number(slot) * 30 + 15 - minute);
    if (Math.min(gap, 1440 - gap) <= NEAR_MINUTES) sum += count;
  }
  return sum;
}

/** 可以記帳的分類：底下沒有子分類的。伺服器只收子分類，所以沒有父分類的也不列。 */
export function selectableCategories<T extends QuickCategory>(categories: readonly T[], type: string): T[] {
  return categories.filter((category) => category.type === type && category.parentId);
}

function defaults(type: string, available: readonly QuickCategory[]) {
  if (type !== 'expense') return available.map((category) => category.id);
  const rank = (name: string) => {
    const index = COMMON.findIndex((word) => name.includes(word));
    return index < 0 ? COMMON.length : index;
  };
  // sort 不會打亂同分的順序。
  return [...available].sort((a, b) => rank(a.name) - rank(b.name)).map((category) => category.id);
}

/** 記一筆要排出的兩排分類。第一排跟著時間變，第二排固定，兩排不重複。 */
export function arrangeCategories(
  habits: Habits | null, type: EntryType, categories: readonly QuickCategory[], minute: number,
): Arrangement {
  const available = selectableCategories(categories, type);
  const fallback = defaults(type, available);
  if (!habits || habits.samples[type] < ENOUGH) {
    return { now: fallback.slice(0, ROW), fixed: fallback.slice(ROW, ROW * 2), likely: fallback.slice(0, ROW * 2), personal: false };
  }
  const known = new Set(fallback);
  const pinned = (habits.pinned[type] ?? []).filter((id) => known.has(id)).slice(0, ROW);
  const score = new Map(fallback.map((id) => [id, usesAround(habits.uses[id], minute)]));
  const byTime = (a: string, b: string) => score.get(b)! - score.get(a)!;
  const rest = fallback.filter((id) => !pinned.includes(id))
    .sort((a, b) => byTime(a, b) || (habits.uses[b]?.total ?? 0) - (habits.uses[a]?.total ?? 0));
  const now = rest.slice(0, ROW);
  const fixed = [...pinned, ...rest.slice(ROW)].slice(0, ROW);
  return { now, fixed, likely: [...now, ...fixed].sort(byTime), personal: true };
}

const PREFIX = 'assetpilot.quickCategories.v1.';
const keyOf = (userId: string, ledgerId: string) => `${PREFIX}${userId}.${ledgerId}`;

export function loadHabits(userId: string, ledgerId: string): Habits | null {
  try {
    const habits = JSON.parse(localStorage.getItem(keyOf(userId, ledgerId)) ?? 'null') as Habits | null;
    return habits && habits.uses && habits.samples && habits.pinned ? habits : null;
  } catch {
    return null;
  }
}

export function saveHabits(userId: string, ledgerId: string, habits: Habits) {
  try {
    localStorage.setItem(keyOf(userId, ledgerId), JSON.stringify(habits));
  } catch {
    // 記不住時，下次再整理一次就好。
  }
}
