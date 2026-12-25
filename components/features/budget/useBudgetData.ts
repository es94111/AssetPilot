'use client';

import { useMemo } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import type { HomeData } from '@/types/api';
import { useHomeData } from '../home/useHomeData';
import { budgetRows, categoryOnly, fixedAhead, looseSpending, type Budget, type Category, type Rule } from './model';

/** 一個月的預算要用到的資料。主數字用 GET /api/home 的 budget，和首頁是同一個數字。 */
export function useBudgetData(yearMonth: string, today: string) {
  const { t } = useT();
  const home = useHomeData<HomeData>(yearMonth ? `/api/home?yearMonth=${yearMonth}` : null);
  const budgets = useHomeData<Budget[]>(yearMonth ? `/api/budgets?yearMonth=${yearMonth}` : null);
  const categories = useHomeData<Category[]>('/api/categories');
  const rules = useHomeData<Rule[]>('/api/recurring');
  const error = home.error || budgets.error || categories.error || rules.error;

  const view = useMemo(() => {
    if (!home.data || !budgets.data || !categories.data || !rules.data || !today) return null;
    const list = categories.data.filter((category) => category.type === 'expense');
    const names = new Map(list.map((category) => [category.id, category.name]));
    const ahead = fixedAhead(rules.data, yearMonth, (rule) => rule.note || names.get(rule.categoryId ?? '') || t('ui.home.uncategorized'));
    const rows = budgetRows({ yearMonth, today, days: home.data.daysInMonth, budgets: budgets.data, categories: list, rules: rules.data, ahead });
    const total = budgets.data.find((budget) => !budget.categoryId) ?? null;
    return {
      home: home.data, budgets: budgets.data, categories: list, rules: rules.data, ahead, rows, total,
      sum: categoryOnly(rows, budgets.data, list, home.data.daysLeft), loose: looseSpending(home.data, budgets.data, list),
    };
  }, [home.data, budgets.data, categories.data, rules.data, today, yearMonth, t]);

  const parts = [home, budgets, categories, rules];
  const reload = () => { for (const part of parts) part.reload(); };
  // 畫面上的內容最早是什麼時候讀到的。
  const at = Math.min(...parts.map((part) => part.at));
  return { view, error, at, reload };
}
export type BudgetView = NonNullable<ReturnType<typeof useBudgetData>['view']>;
