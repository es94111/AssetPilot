// 定期定額的日期與推算。日期規則和伺服器的 stockapi/calendar.go（nextDate）相同，
// 說法和 App 的 recurring_plan.dart、plans_tab.dart 相同。不碰畫面，直接用 node 測試。
import { isDate, shiftDays, type Holding } from '../shared/model';
import { parseNumber, sum } from '../shared/tradeMath';

export const FREQUENCIES = ['daily', 'weekly', 'monthly', 'yearly'] as const;
export type Frequency = (typeof FREQUENCIES)[number];
export const STOPS = ['account', 'waiting', 'amount', 'skipped', 'noPrice'] as const;
export type Stop = (typeof STOPS)[number];

export interface Plan {
  id: string; stockId: string; symbol: string; name: string; currency: string;
  amount: number; frequency: Frequency; startDate: string;
  /** 上一次處理到哪一期。還沒扣過是空字串。 */
  lastGenerated: string;
  lastBought: string;
  accountId: string; note: string; active: boolean;
  /** 沒有買進的原因，沒有問題時是 null。 */
  stop: { reason: Stop; since: string } | null;
}

type Raw = Record<string, unknown>;
const text = (value: unknown) => (typeof value === 'string' ? value : '');
/** 新舊兩種欄位名稱都收。股票的名稱以清單上的為準。 */
export function readPlan(raw: Raw, stocks: readonly Holding[]): Plan {
  const stockId = text(raw.stockId ?? raw.stock_id), stock = stocks.find(({ id }) => id === stockId), active = raw.isActive ?? raw.is_active;
  const reason = (STOPS as readonly unknown[]).includes(raw.stopReason) ? raw.stopReason as Stop : null;
  return {
    id: text(raw.id), stockId, symbol: stock?.symbol ?? text(raw.symbol), name: stock?.name || text(raw.stockName ?? raw.stock_name) || stock?.symbol || text(raw.symbol),
    currency: stock?.currency || text(raw.currency) || 'TWD', amount: Number(raw.amount ?? 0),
    frequency: (FREQUENCIES as readonly unknown[]).includes(raw.frequency) ? raw.frequency as Frequency : 'monthly',
    startDate: text(raw.startDate ?? raw.start_date).slice(0, 10), lastGenerated: text(raw.lastGenerated ?? raw.last_generated).slice(0, 10), lastBought: text(raw.lastBoughtDate).slice(0, 10),
    accountId: text(raw.accountId ?? raw.account_id), note: text(raw.note), active: active === true || active === 1, stop: reason && { reason, since: text(raw.stopSince).slice(0, 10) },
  };
}
export const PLAN_KEYS = ['stockId', 'amount', 'frequency', 'startDate', 'accountId', 'note'] as const satisfies readonly (keyof Plan)[];

const iso = (year: number, month: number, day: number) => new Date(Date.UTC(year, month, day)).toISOString().slice(0, 10);
/** 那個月沒有這一天時用月底。month 從 0 算，可以超過 11。 */
const clamped = (year: number, month: number, day: number) => iso(year, month, Math.min(day, new Date(Date.UTC(year, month + 1, 0)).getUTCDate()));
/** 星期一是 0。 */
export const weekdayOf = (date: string) => (new Date(`${date}T00:00:00Z`).getUTCDay() + 6) % 7;

/** 下一次扣款的日子：還沒扣過是開始日，之後照週期往後推。遇到休市會延到下一個交易日，這裡不知道。 */
export function nextPlanDate({ lastGenerated, startDate, frequency }: Pick<Plan, 'lastGenerated' | 'startDate' | 'frequency'>): string | null {
  if (!isDate(startDate)) return null;
  if (!isDate(lastGenerated)) return startDate;
  const [year, month] = lastGenerated.split('-').map(Number), [, startMonth, startDay] = startDate.split('-').map(Number);
  const next = frequency === 'daily' ? shiftDays(lastGenerated, 1)
    : frequency === 'weekly' ? shiftDays(lastGenerated, 7 - weekdayOf(lastGenerated) + weekdayOf(startDate))
      : frequency === 'monthly' ? clamped(year, month, startDay) : clamped(year + 1, startMonth - 1, startDay);
  return next < startDate ? startDate : next;
}

/** 從今天起 30 天內，使用中的計畫會扣的金額，依幣別加總，台幣在最前面。 */
export function upcomingCost(plans: readonly Plan[], today: string): { currency: string; amount: number }[] {
  const until = shiftDays(today, 30), totals = new Map<string, number>();
  for (const plan of plans) {
    if (!plan.active) continue;
    let last = plan.lastGenerated;
    for (let next = nextPlanDate(plan); next !== null && next < until; next = nextPlanDate({ ...plan, lastGenerated: last })) {
      last = next;
      if (next >= today) totals.set(plan.currency, sum(totals.get(plan.currency) ?? 0, plan.amount));
    }
  }
  return [...totals].map(([currency, amount]) => ({ currency, amount })).sort((a, b) => Number(b.currency === 'TWD') - Number(a.currency === 'TWD') || a.currency.localeCompare(b.currency));
}

/** 今天以前還有幾期沒處理，伺服器會一次補買。最多數到 999。 */
export function missedPeriods(plan: Pick<Plan, 'lastGenerated' | 'startDate' | 'frequency'>, today: string): number {
  let count = 0, last = plan.lastGenerated;
  for (let next = nextPlanDate(plan); next !== null && next < today && count < 999; next = nextPlanDate({ ...plan, lastGenerated: last })) { count += 1; last = next; }
  return count;
}

/** 最快要扣的在前。 */
export const byNext = (a: Plan, b: Plan) => (nextPlanDate(a) ?? '9999').localeCompare(nextPlanDate(b) ?? '9999');

export interface PlanDraft { stockId: string; amount: string; frequency: Frequency; startDate: string; accountId: string; note: string }
export const planBody = (draft: PlanDraft) => ({
  stockId: draft.stockId, amount: parseNumber(draft.amount) ?? 0, frequency: draft.frequency, startDate: draft.startDate, accountId: draft.accountId || null, note: draft.note.trim(),
});
/** 清單裡是不是剛送出的那一個。 */
export const isSamePlan = (plan: Plan, body: ReturnType<typeof planBody>, known: ReadonlySet<string>) =>
  !known.has(plan.id) && plan.stockId === body.stockId && plan.amount === body.amount && plan.frequency === body.frequency && plan.startDate === body.startDate
  && (plan.accountId || null) === body.accountId && plan.note.trim() === body.note;
