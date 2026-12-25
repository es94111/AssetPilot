// 目標頁的試算：每月要存多少、照現在的速度什麼時候達成、每月多存一點會提早多久。
import { addMonthsClamped, daysBetween } from './savingsGoal';

const DAYS_PER_MONTH = 365.25 / 12;
/** 再久就沒有參考價值，寫「很久以後」。 */
export const MAX_MONTHS = 600;

export interface GoalNumbers {
  targetAmount: number;
  targetDate: string;
  startDate: string;
  contributedAmount: number;
  /** 設定目標那天已經有多少。舊伺服器沒有，不知道時是 null。 */
  savedAtStart?: number | null;
  remainingAmount: number;
  achieved: boolean;
  shortfallAmount: number;
}

/** 到目標日期還有幾個月，最少算 1 個月。 */
export const monthsLeft = (today: string, targetDate: string) => Math.max(1, daysBetween(today, targetDate) / DAYS_PER_MONTH);

/** 從現在起每月要存多少才來得及，無條件進位。日期已過或達成時是 null。 */
export function monthlyNeed(goal: GoalNumbers, today: string): number | null {
  if (goal.achieved || goal.targetDate <= today) return null;
  return Math.ceil(goal.remainingAmount / monthsLeft(today, goal.targetDate));
}

/** 設定目標後平均一個月存多少，帳戶原有的不算。前兩週還看不出來，是 null；領出來用了是負的。 */
export function monthlyPace(goal: GoalNumbers, today: string): number | null {
  const days = daysBetween(goal.startDate, today);
  if (days < 14) return null;
  return ((goal.contributedAmount - (goal.savedAtStart ?? 0)) / days) * DAYS_PER_MONTH;
}

/** 每月存 monthly，還要幾個月。存不到是 null。 */
export function monthsToFinish(remaining: number, monthly: number): number | null {
  if (remaining <= 0) return 0;
  if (!(monthly > 0)) return null;
  const months = Math.ceil(remaining / monthly - 1e-9);
  return months <= MAX_MONTHS ? months : null;
}

export interface Trial {
  months: number | null;
  /** 哪一天存到。 */
  date: string | null;
  /** 不調整時還要幾個月。 */
  baseMonths: number | null;
  /** 正的是提早幾個月，負的是延後。兩邊有一邊算不出來時是 null。 */
  earlier: number | null;
}

/** 每月比現在多存（或少存）adjust，會提早多久。 */
export function goalTrial(remaining: number, pace: number, adjust: number, today: string): Trial {
  const baseMonths = monthsToFinish(remaining, pace), months = monthsToFinish(remaining, pace + adjust);
  return { baseMonths, months, date: months === null ? null : addMonthsClamped(today, months), earlier: months === null || baseMonths === null ? null : baseMonths - months };
}

/** b 比 a 晚幾個月，看日曆上的月份。 */
export function monthGap(a: string, b: string): number {
  const at = (date: string) => Number(date.slice(0, 4)) * 12 + Number(date.slice(5, 7));
  return at(b) - at(a);
}

/** 落後超過一個月該存的金額才提醒，差一點點不用擔心。 */
export function isLagging(goal: GoalNumbers & { behind: boolean }, today: string): boolean {
  const whole = goal.targetAmount / Math.max(1, daysBetween(goal.startDate, goal.targetDate) / DAYS_PER_MONTH);
  return !goal.achieved && goal.targetDate > today && goal.behind && goal.shortfallAmount > whole;
}
