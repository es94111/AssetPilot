import { budgetChanges, type BudgetRow } from './budgetPlan';
import { ApiResponseError } from './clientApi';
import { UnclearReply, type LedgerApi } from './saveOnce';

/** 打開之後，別處把這些分類改成別的金額了。amount 是現在的金額，0 是已經刪掉。總預算的 categoryId 是空字串。 */
export class BudgetConflict extends Error {
  readonly rows: { categoryId: string; amount: number }[];
  constructor(rows: { categoryId: string; amount: number }[]) {
    super('BudgetConflict');
    this.rows = rows;
  }
}

/** 使用者看過 conflict 現在的金額了，之後以它為準。 */
export function acceptBudgets(seen: Map<string, number>, conflict: BudgetConflict) {
  for (const { categoryId, amount } of conflict.rows) seen.set(categoryId, amount);
}

/**
 * 把這個月的預算改成 wanted。每次都先讀目前的內容，只送還沒改好的，所以存到一半斷線時再按一次會接著存。
 * seen 是打開時看到的金額（沒設是 0），和現在不同時一個都不送，丟出 BudgetConflict 讓使用者選。
 */
export async function saveBudgets(api: LedgerApi, yearMonth: string, wanted: ReadonlyMap<string, number>, seen: Map<string, number>): Promise<void> {
  for (let tries = 0; ; tries++) {
    try {
      return await sendChanges(api, yearMonth, wanted, seen);
    } catch (error) {
      // 讀完到送出之間又被改掉或刪掉：重讀一次，才知道變成什麼。
      if (tries >= 2 || !(error instanceof ApiResponseError && (error.status === 409 || error.status === 404))) throw error;
    }
  }
}

async function sendChanges(api: LedgerApi, yearMonth: string, wanted: ReadonlyMap<string, number>, seen: Map<string, number>): Promise<void> {
  const rows = await api.get(`/api/budgets?yearMonth=${yearMonth}`) as BudgetRow[];
  if (!Array.isArray(rows)) throw new UnclearReply();
  const changes = budgetChanges(rows, wanted);
  const changed = changes.map((change) => ({ categoryId: change.categoryId ?? '', amount: change.before })).filter((now) => now.amount !== (seen.get(now.categoryId) ?? 0));
  if (changed.length) throw new BudgetConflict(changed);
  for (const { kind, id, categoryId, amount } of changes) {
    const updatedAt = rows.find((row) => row.id === id)?.updatedAt, version = updatedAt ? { expectedUpdatedAt: updatedAt } : {};
    if (kind === 'remove') await api.send('DELETE', `/api/budgets/${id}`, version);
    else if (kind === 'update') await api.send('PUT', `/api/budgets/${id}`, { categoryId, amount, yearMonth, ...version });
    else await api.send('POST', '/api/budgets', { categoryId, amount, yearMonth });
    seen.set(categoryId ?? '', amount);
  }
}
