import type { GoalNumbers } from '@/lib/goalPlan';

export interface Goal extends GoalNumbers {
  id: string; name: string; accountId: string | null; categoryId: string | null;
  progressPercent: number; expectedAmount: number; behind: boolean; overdue: boolean; daysRemaining: number; updatedAt: number;
}
export interface Plan {
  id: string; name: string; startDate: string; accountId: string | null; principal: number; annualRatePercent: number; periods: number;
  monthlyPayment: number; totalPayment: number; totalInterest: number; elapsedPeriods: number; remainingBalance: number; remainingInterest: number;
  nextDueDate: string | null; nextPaymentAmount: number; finalDueDate: string; scheduleComplete: boolean; progressPercent: number; scheduleValid: boolean; updatedAt: number;
}
export interface Payment { period: number; payment: number; principal: number; interest: number; remainingBalance: number }
export interface PlanDetail extends Plan { schedule: { payments: Payment[] } }
export interface Option { id: string; name: string; type?: string; parentId?: string | null }

/** 表單上看得到的內容，用來看別的地方有沒有改過。 */
export const goalContents = (goal: Pick<Goal, 'name' | 'targetAmount' | 'targetDate' | 'accountId' | 'categoryId'>) => [goal.name, Number(goal.targetAmount), goal.targetDate, goal.accountId || null, goal.categoryId || null];
export const planContents = (plan: Pick<Plan, 'name' | 'principal' | 'annualRatePercent' | 'periods' | 'startDate'>) => [plan.name, Number(plan.principal), Number(plan.annualRatePercent), Number(plan.periods), plan.startDate];

/** 沒有選來源的目標，伺服器一律算成 0。 */
export const isLinked = (goal: Goal) => Boolean(goal.accountId || goal.categoryId);
