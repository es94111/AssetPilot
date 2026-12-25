'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { Money } from '@/components/ui/Money';
import { Progress } from '@/components/ui/Progress';
import type { Phase } from '@/lib/budgetPlan';
import { useSay } from '../home/format';
import type { Row } from './model';

const WARN = new Set<Row['pace']['state']>(['over', 'short', 'fast']);
export const isWarn = (row: Row) => WARN.has(row.pace.state);

/** 一列右下角那句話：會不會超出，或固定支出付了幾筆。 */
export function usePaceText(phase: Phase) {
  const { t } = useT();
  const say = useSay();
  return (row: Row): string => {
    const { state, excess, percent } = row.pace;
    if (state === 'short') return t('ui.budget.row.short', { amount: say(excess) });
    if (state === 'fast') return t('ui.budget.row.fast', { amount: say(excess) });
    if (state === 'fixed' && (row.posted || row.pending.length)) {
      return row.pending.length ? t(row.posted ? 'ui.budget.row.fixedSome' : 'ui.budget.row.fixedNone', { posted: row.posted, pending: row.pending.length }) : t('ui.budget.row.fixedDone', { posted: row.posted });
    }
    if (state === 'done') return t('ui.budget.row.done');
    if (state === 'ok' && phase === 'current' && row.pace.steady && row.pace.percent > 0) return t('ui.budget.row.enough');
    return t('ui.budget.row.used', { percent });
  };
}

/** 清單：需要看的在前，固定支出自成一段。整列都能按，打開後可以調整。 */
export function Rows({ rows, phase, onOpen }: { rows: readonly Row[]; phase: Phase; onOpen: (row: Row) => void }) {
  const { t } = useT();
  const text = usePaceText(phase);
  // 固定支出排最後，子分類跟著父分類走。
  const firstFixed = rows.findIndex((row) => !row.inside && row.pace.state === 'fixed');
  return (
    <ul className="budget-list pb-1">
      {rows.flatMap((row, index) => [
        index === firstFixed && index > 0 ? <li key="fixed" className="budget-group">{t('ui.budget.fixedGroup')}</li> : null,
        <li key={row.key}><Line row={row} text={text(row)} onOpen={() => onOpen(row)} /></li>,
      ])}
    </ul>
  );
}

function Line({ row, text, onOpen }: { row: Row; text: string; onOpen: () => void }) {
  const { t } = useT();
  const say = useSay();
  const { pace, budget, category, parent } = row;
  const over = pace.state === 'over', warn = isWarn(row);
  const name = row.name || t('ui.budget.goneCategory');
  return (
    <button type="button" className="budget-row" data-state={pace.state} onClick={onOpen}>
      <span className="flex items-start gap-3">
        <CategoryIcon name={row.name} parent={parent?.name} color={category?.color} size={row.inside ? 'sm' : 'md'} className={row.inside ? 'mx-1 mt-1' : undefined} />
        <span className="min-w-0 flex-1">
          <span className="flex flex-wrap items-baseline justify-end gap-x-3">
            <span className="type-row min-w-0 grow basis-[6.5rem] [overflow-wrap:anywhere]">
              {name}
              {parent && <span className="type-sub ms-1.5 text-text2">{t(row.inside ? 'ui.budget.row.inside' : 'ui.budget.row.under', { name: parent.name })}</span>}
            </span>
            <span className={`shrink-0 ${over ? 'text-warn' : ''}`}>
              <span className="type-sub me-1.5">{t(over ? 'ui.budget.row.over' : 'ui.budget.row.left')}</span>
              <Money value={Math.abs(pace.left)} className="type-amount-row" />
            </span>
          </span>
          <Progress
            className="mt-2 block [--progress-size:0.5rem]" label={name} value={Number(budget.used)} max={row.amount} today={pace.today} tone={warn ? 'warn' : 'text'}
            kept={row.pending.reduce((sum, item) => sum + item.amount, 0)} valueText={t('ui.budget.bar', { spent: say(Number(budget.used)), total: say(row.amount) })}
          />
          <span className="type-sub mt-1.5 flex flex-wrap justify-between gap-x-3 text-text2">
            <span><Money value={budget.used} />／<Money value={row.amount} /></span>
            {over ? <span className="font-medium text-accent-text">{t('ui.budget.adjust')}</span> : <span className={warn ? 'font-medium text-warn' : undefined}>{text}</span>}
          </span>
        </span>
      </span>
    </button>
  );
}
