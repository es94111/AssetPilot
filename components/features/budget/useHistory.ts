'use client';

import { useMemo } from 'react';
import { roundSuggestion, shiftMonth, usualSpend } from '@/lib/budgetPlan';
import { monthRange } from '../home/links';
import { useHomeData } from '../home/useHomeData';

/** 直接記在父分類的，categoryId 是 null。 */
interface Report { total: number; monthlyMap: Record<string, number>; categoryBreakdown: { categoryId: string | null; parentId: string; total: number }[] }
export interface PastMonth { yearMonth: string; expense: number; income: number; byCategory: Map<string, number> }

const url = (type: 'expense' | 'income', first: string, last = first) => `/api/reports?type=${type}&from=${monthRange(first).from}&to=${monthRange(last).to}`;

/** 最近三個完整的月份各花多少，父分類包含子分類。total 用空字串。有記帳的月份才算。 */
export function useHistory(yearMonth: string, thisMonth: string, on: boolean) {
  // 要設的月份之前、已經過完的最後一個月。
  const last = shiftMonth(yearMonth < thisMonth ? yearMonth : thisMonth, -1);
  const months = [last, shiftMonth(last, -1), shiftMonth(last, -2)];
  const a = useHomeData<Report>(on ? url('expense', months[0]) : null), b = useHomeData<Report>(on ? url('expense', months[1]) : null), c = useHomeData<Report>(on ? url('expense', months[2]) : null);
  const income = useHomeData<Report>(on ? url('income', months[2], months[0]) : null);
  const parts = [a, b, c, income];
  const key = months.join();
  const past = useMemo((): PastMonth[] | null => {
    const earned = income.data?.monthlyMap;
    if (!a.data || !b.data || !c.data || !earned) return null;
    return [a.data, b.data, c.data].map((report, index) => {
      const byCategory = new Map([['', report.total]]);
      for (const node of report.categoryBreakdown) {
        for (const id of new Set([node.parentId, node.categoryId ?? node.parentId])) byCategory.set(id, (byCategory.get(id) ?? 0) + node.total);
      }
      const yearMonth = key.split(',')[index];
      return { yearMonth, expense: report.total, income: earned[yearMonth] ?? 0, byCategory };
    }).filter((month) => month.expense > 0 || month.income > 0);
  }, [a.data, b.data, c.data, income.data, key]);
  return {
    past, error: past ? null : parts.find((part) => part.error)?.error ?? null, reload: () => parts.forEach((part) => part.reload()), lastMonth: last,
    /** 這個分類每個月花多少，由近到遠。 */
    spends: (id: string) => (past ?? []).map((month) => month.byCategory.get(id) ?? 0),
    usual: (id: string) => roundSuggestion(usualSpend((past ?? []).map((month) => month.byCategory.get(id) ?? 0))),
    latest: (id: string) => roundSuggestion(past?.find((month) => month.yearMonth === last)?.byCategory.get(id) ?? 0),
  };
}
export type History = ReturnType<typeof useHistory>;
