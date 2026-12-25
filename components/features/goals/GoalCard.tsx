'use client';

import { useEffect, useState } from 'react';
import { KawaiiEmptyState } from '@/components/icons/KawaiiIcons';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Money } from '@/components/ui/Money';
import { Progress } from '@/components/ui/Progress';
import { isLagging, monthGap, monthlyNeed, monthlyPace, monthsLeft, monthsToFinish } from '@/lib/goalPlan';
import { addMonthsClamped } from '@/lib/savingsGoal';
import { useSay } from '../home/format';
import { useDates } from '../plan/dates';
import { Facts, Notice } from '../plan/parts';
import { isLinked, type Goal } from './model';

interface Props { goal: Goal; source: string; today: string; canWrite: boolean; onEdit: () => void; onTry: () => void }

/** 一個目標：存到哪、還差多少、每月要存多少、照現在的速度什麼時候存到。 */
export function GoalCard({ goal, source, today, canWrite, onEdit, onTry }: Props) {
  const { t } = useT();
  const say = useSay();
  const { day, month, span } = useDates(today);
  const need = monthlyNeed(goal, today), pace = isLinked(goal) ? monthlyPace(goal, today) : null;
  const months = pace === null ? null : monthsToFinish(goal.remainingAmount, pace);
  const finish = months === null ? null : addMonthsClamped(today, months), gap = finish ? monthGap(goal.targetDate, finish) : 0;
  const left = Math.round(monthsLeft(today, goal.targetDate)), lagging = isLagging(goal, today);

  const speed = !isLinked(goal) ? null
    : pace === null ? t('ui.goals.paceSoon')
      : pace <= 0 ? t(goal.contributedAmount > 0 ? 'ui.goals.paceFlat' : 'ui.goals.paceNone')
        : finish ? t('ui.goals.finish', { month: month(finish) }) : t('ui.goals.paceFar');
  const speedNote = finish ? gap > 0 ? t('ui.goals.later', { span: span(gap) }) : gap < 0 ? t('ui.goals.sooner', { span: span(-gap) }) : t('ui.goals.onTime') : undefined;

  return (
    <Card aria-labelledby={`goal-${goal.id}`} data-goal={goal.achieved ? 'achieved' : goal.overdue ? 'overdue' : lagging ? 'behind' : 'ok'} className="desktop:p-6">
      {goal.achieved && <Achieved goal={goal} />}
      <div className="flex items-baseline justify-between gap-3">
        <h3 id={`goal-${goal.id}`} className="type-section min-w-0 [overflow-wrap:anywhere]">{goal.name}</h3>
        <span className="type-amount-mid shrink-0">{Math.floor(goal.progressPercent)}%</span>
      </div>
      <p className="type-sub mt-0.5 mb-3 text-text2 [overflow-wrap:anywhere]">{t('ui.goals.until', { date: day(goal.targetDate) })}・{source}</p>
      <Progress kind="goal" label={t('ui.goals.progress', { name: goal.name })} value={goal.contributedAmount} max={goal.targetAmount} valueText={t('ui.goals.saved', { saved: say(goal.contributedAmount), target: say(goal.targetAmount) })}>
        <span>{t('ui.goals.saved', { saved: say(goal.contributedAmount), target: say(goal.targetAmount) })}</span>
        {!goal.achieved && <span className="font-medium text-text">{t('ui.goals.remaining', { amount: say(goal.remainingAmount) })}</span>}
      </Progress>
      {!goal.achieved && (need !== null || speed) && (
        <Facts
          className="mt-4"
          items={[
            ...(need !== null ? [{ label: t('ui.goals.need'), value: <Money value={need} />, note: t(left < 1.5 ? 'ui.goals.lastMonth' : 'ui.goals.monthsLeft', { span: span(left) }) }] : []),
            ...(speed ? [{ label: t('ui.goals.pace'), value: speed, note: speedNote }] : []),
          ]}
        />
      )}
      {!goal.achieved && !isLinked(goal) && <Notice className="mt-4">{t(canWrite ? 'ui.goals.noSource' : 'ui.goals.noSourceViewer')}</Notice>}
      {isLinked(goal) && lagging && <Notice className="mt-4">{t('ui.goals.behind', { amount: say(goal.shortfallAmount), need: say(need ?? 0) })}</Notice>}
      {goal.overdue && <Notice className="mt-4">{t(canWrite ? 'ui.goals.overdue' : 'ui.goals.overdueViewer', { amount: say(goal.remainingAmount) })}</Notice>}
      {(canWrite || !goal.achieved) && (
        <div className="mt-4 flex flex-wrap gap-2">
          {!goal.achieved && <Button type="button" variant="outline" size="sm" aria-label={`${t('ui.goals.try')}：${goal.name}`} onClick={onTry}>{t('ui.goals.try')}</Button>}
          {canWrite && <Button type="button" variant="ghost" size="sm" aria-label={`${t('ui.plan.edit')}：${goal.name}`} onClick={onEdit}>{t('ui.plan.edit')}</Button>}
        </div>
      )}
    </Card>
  );
}

const SEEN = 'assetpilot.goals-achieved';
const seenList = (): string[] => { try { const list = JSON.parse(localStorage.getItem(SEEN) ?? '[]'); return Array.isArray(list) ? list : []; } catch { return []; } };

/** 存到了。動畫每個目標只播一次。 */
function Achieved({ goal }: { goal: Goal }) {
  const { t } = useT();
  const [fresh] = useState(() => typeof window !== 'undefined' && !seenList().includes(goal.id));
  useEffect(() => {
    if (!fresh) return;
    try { localStorage.setItem(SEEN, JSON.stringify([...new Set([...seenList(), goal.id])].slice(-100))); } catch { /* 不能存時，下次再播一次 */ }
  }, [fresh, goal.id]);
  return (
    <div className="mb-4 flex flex-wrap items-center gap-x-4 gap-y-2 rounded-control bg-accent-soft px-4 py-3 forced-colors:border" data-fresh={fresh || undefined}>
      <KawaiiEmptyState variant="pilot" size={72} aria-hidden="true" className="goal-cheer shrink-0" />
      <p className="min-w-0 flex-1 basis-32"><b className="type-section block">{t('ui.goals.achieved')}</b><span className="type-body text-text2">{t('ui.goals.achievedHint')}</span></p>
    </div>
  );
}
