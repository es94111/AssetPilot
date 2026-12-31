import { kindOf, type Account } from '@/components/features/accounts/model';
import type { HomeStart, StartStep } from '@/types/api';

/** 第一筆記好以後的三件事，照這個順序帶。 */
export const STEPS: readonly StartStep[] = ['budget', 'balance', 'recurring'];

/** 小圖演哪一段，名稱是 shared/guide/cards.json 的鍵。 */
export type Film = 'start' | 'recorded' | StartStep | 'done' | 'back';

/** 已經做完幾件，含第一筆。 */
export const doneCount = (steps: HomeStart['steps']) => 1 + STEPS.filter((step) => steps?.[step]).length;

/** 上一次在首頁看到的樣子。只放在記憶體：重新整理後不知道哪一件是剛做的，圖就不動。 */
export interface Seen { owner: string; start: HomeStart; worth: number }

/** 剛做完的那一件，recorded 是第一筆。一次做完好幾件時只演最後一件，不是剛做的就是 null。 */
export function justDone(before: Seen | null, owner: string, { card, steps }: HomeStart): 'recorded' | StartStep | null {
  if (!before || before.owner !== owner || !steps) return null;
  if (before.start.card === 'start') return card === 'list' ? 'recorded' : null;
  return STEPS.findLast((step) => steps[step] && !before.start.steps?.[step]) ?? null;
}

/** 沒有剛做完的事時，圖停在哪一段的最後。 */
export const restingFilm = ({ card, steps }: HomeStart): Film => (card === 'list' ? STEPS.findLast((step) => steps?.[step]) ?? 'recorded' : card);

/** 演這一段以前已經完成幾件，飛機從那一站出發。 */
export const doneBefore = (film: Film, steps: HomeStart['steps']) => (film === 'start' || film === 'recorded' || film === 'back' ? 0 : doneCount(steps) - 1);

/** 月底只剩這幾天時，預算連下個月一起設。預算不會自己延續，不然隔天就不見了。 */
const MONTH_END_DAYS = 5;
export const budgetMonths = (yearMonth: string, daysLeft: number) => {
  const [year, month] = yearMonth.split('-').map(Number);
  return daysLeft > MONTH_END_DAYS ? [yearMonth] : [yearMonth, month === 12 ? `${year + 1}-01` : `${year}-${String(month + 1).padStart(2, '0')}`];
};

/** 「現在有多少錢」填的是哪一個帳戶：台幣的現金，沒有就用第一個銀行或電子錢包。 */
export function pocketOf(accounts: readonly Account[]): Account | null {
  const usable = accounts.filter(({ isActive, currency, category }) => isActive && currency === 'TWD' && kindOf(category).group === 'cash');
  return usable.find(({ category }) => category === 'cash') ?? usable[0] ?? null;
}

/** 填的是現在的金額，存的是開始記帳以前的：把記過的收支扣回去。 */
export const openingBalance = ({ balance, initialBalance }: Pick<Account, 'balance' | 'initialBalance'>, now: number) => Math.round(now - (Number(balance) - Number(initialBalance ?? 0)));
