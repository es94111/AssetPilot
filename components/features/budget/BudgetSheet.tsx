'use client';

import Link from 'next/link';
import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants } from '@/components/ui/button';
import { SelectField } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { Presence } from '@/components/ui/Presence';
import { Sheet } from '@/components/ui/Sheet';
import { useToast } from '@/components/ui/Toast';
import { getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { evaluateAmount } from '@/lib/amountExpression';
import { acceptBudgets, BudgetConflict, saveBudgets } from '@/lib/budgetSave';
import type { Phase } from '@/lib/budgetPlan';
import { ledgerApi, Refused } from '@/lib/saveOnce';
import { useSay } from '../home/format';
import { transactionsHref, monthRange } from '../home/links';
import { useDates } from '../plan/dates';
import { AmountField, Facts, Failure, useLast } from '../plan/parts';
import { useSubmit } from '../plan/useSubmit';
import { ConflictDialog } from '../transactions/form/ConflictDialog';
import type { Category, Row } from './model';
import { isWarn, usePaceText } from './Rows';
import { useHistory } from './useHistory';

/** 看一個分類，或調整它的預算。打開時就固定是哪個月、哪本帳。 */
export interface Target {
  yearMonth: string;
  /** null 是總預算，undefined 是還沒選分類。 */
  categoryId: string | null | undefined;
  amount: number;
  row?: Row;
  /** 沒有設預算的分類，這個月花了多少。 */
  spent?: number;
}

interface Props { target: Target | null; today: string; phase: Phase; categories: readonly Category[]; taken: ReadonlySet<string>; canWrite: boolean; onClose: () => void; onDelete: (target: Target) => void }

export function BudgetSheet(props: Props) {
  const shown = useLast(props.target);
  if (!shown) return null;
  return <Panel key={`${shown.yearMonth}${shown.categoryId}`} {...props} shown={shown} />;
}

function Panel({ target, shown, today, phase, categories, taken, canWrite, onClose, onDelete }: Props & { shown: Target }) {
  const { t } = useT();
  const say = useSay();
  const show = useToast();
  const { day, away } = useDates(today);
  const paceText = usePaceText(phase);
  const { busy, failure, run, clear } = useSubmit();
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const [seen] = useState(() => new Map([[shown.categoryId ?? '', shown.amount]]));
  const [amount, setAmount] = useState(shown.amount ? String(Math.round(shown.amount)) : '');
  const [picked, setPicked] = useState(shown.categoryId ?? '');
  const [invalid, setInvalid] = useState('');
  const [conflict, setConflict] = useState<BudgetConflict | null>(null);
  const history = useHistory(shown.yearMonth, today.slice(0, 7), canWrite && target !== null);

  const choosing = shown.categoryId === undefined, row = shown.row;
  const id = choosing ? picked : shown.categoryId ?? '';
  const category = categories.find((item) => item.id === id) ?? null;
  const parent = category?.parentId ? categories.find((item) => item.id === category.parentId) ?? null : null;
  const month = Number(shown.yearMonth.slice(5, 7));
  const name = category?.name ?? (choosing ? '' : id ? row?.name || t('ui.budget.goneCategory') : t('ui.budget.totalName'));
  const children = categories.filter((item) => item.parentId === id && id);
  const spends = history.past ? history.spends(id) : [], usual = history.past ? history.usual(id) : 0;
  const editing = shown.amount > 0;

  async function save() {
    const result = evaluateAmount(amount, 0), value = Number(result.text);
    if (choosing && !id) { setInvalid('category'); return; }
    if (result.status !== 'ok' || !(value > 0)) { setInvalid('amount'); return; }
    setInvalid('');
    const done = await run(async () => {
      try {
        await saveBudgets(api, shown.yearMonth, new Map([[id, value]]), seen);
      } catch (error) {
        if (!(error instanceof BudgetConflict)) throw error;
        setConflict(error);
        notifyDataChanged('budgets');
        throw new Refused(t('ui.add.conflictTitle'));
      }
    });
    if (!done) return;
    show(t('ui.budget.saved', { month, name, amount: say(value) }), 'success');
    onClose();
    notifyDataChanged('budgets');
  }

  const accept = () => { acceptBudgets(seen, conflict!); setConflict(null); };
  const takeLatest = () => {
    const latest = conflict!.rows[0].amount;
    accept();
    setAmount(latest ? String(Math.round(latest)) : '');
    setInvalid('');
    clear();
  };

  const options = categories.filter((item) => !item.parentId).flatMap((top) => [top, ...categories.filter((item) => item.parentId === top.id)]).filter((item) => !taken.has(item.id));
  const href = transactionsHref(monthRange(shown.yearMonth), 'expense', id || undefined);
  return (
    <>
      <Sheet
        open={target !== null}
        onOpenChange={(open) => { if (!open && !busy) onClose(); }}
        title={choosing ? t('ui.budget.addCategory') : name}
        description={t('ui.budget.monthOf', { month })}
        footer={canWrite && (
          <>
            {editing && <Button type="button" variant="ghost" className="text-danger hover:bg-danger-soft hover:text-danger tablet:me-auto" disabled={busy} onClick={() => onDelete(shown)}>{t('ui.plan.delete')}</Button>}
            <Button type="submit" form="budget-form" loading={busy}>{t(failure ? 'ui.core.tryAgain' : editing ? 'ui.plan.saveChanges' : 'ui.plan.save')}</Button>
          </>
        )}
      >
        <div className="space-y-6">
          {row && (
            <div>
              <p className={`type-amount-large ${row.pace.state === 'over' ? 'text-warn' : ''}`}>
                <span className="type-body me-2">{t(row.pace.state === 'over' ? 'ui.budget.row.over' : 'ui.budget.row.left')}</span><Money value={Math.abs(row.pace.left)} />
              </p>
              {row.pace.state !== 'over' && <p className={`type-body mt-1 ${isWarn(row) ? 'font-medium text-warn' : 'text-text2'}`}>{paceText(row)}</p>}
            </div>
          )}
          {(row || shown.spent !== undefined) && (
            <Facts className="[--fact:6rem]" items={[
              { label: t('ui.route.spent'), value: <Money value={row ? row.budget.used : shown.spent} /> },
              ...(row ? [{ label: t('ui.budget.amount'), value: <Money value={row.amount} /> }, { label: t('ui.budget.usedPercent'), value: `${row.pace.percent}%` }] : []),
            ]} />
          )}
          {canWrite && (
            <form id="budget-form" onSubmit={(event) => { event.preventDefault(); void save(); }}>
              <fieldset disabled={busy} className="space-y-4">
                {choosing && (
                  <SelectField label={t('ui.budget.category')} value={picked} onChange={(event) => { setPicked(event.target.value); setInvalid(''); }} error={invalid === 'category' ? t('ui.budget.needCategory') : undefined}>
                    <option value="">{t('ui.budget.pickCategory')}</option>
                    {options.map((item) => <option key={item.id} value={item.id}>{item.parentId ? `　${item.name}` : item.name}</option>)}
                  </SelectField>
                )}
                <AmountField
                  label={t(id || choosing ? 'ui.budget.amount' : 'ui.budget.totalAmount')} value={amount} onChange={(value) => { setAmount(value); setInvalid(''); }}
                  error={invalid === 'amount' ? t('ui.budget.needAmount') : undefined}
                  hint={spends.length > 0 && (!choosing || id) ? t('ui.budget.history', { count: spends.length, amounts: spends.map((value) => say(value)).join('／') }) : undefined}
                />
                {usual > 0 && String(usual) !== amount && (!choosing || id) && <Button type="button" variant="outline" size="sm" onClick={() => { setAmount(String(usual)); setInvalid(''); }}>{t('ui.budget.useUsual', { amount: say(usual) })}</Button>}
                {children.length > 0 && <p className="type-sub text-text2">{t('ui.budget.includes', { names: children.slice(0, 4).map((item) => item.name).join('、') + (children.length > 4 ? t('ui.budget.etc', { count: children.length }) : '') })}</p>}
                {parent && taken.has(parent.id) && <p className="type-sub text-text2">{t('ui.budget.insideNote', { name: parent.name })}</p>}
                {editing && <p className="type-sub text-text2">{t('ui.budget.onlyMonth', { month })}</p>}
              </fieldset>
              <Failure text={failure} className="mt-4" />
            </form>
          )}
          {row && row.pending.length > 0 && (
            <section aria-labelledby="budget-pending">
              <h3 id="budget-pending" className="type-section">{t('ui.budget.pending')}</h3>
              <ul className="mt-1">
                {row.pending.map((item) => (
                  <li key={`${item.id}${item.date}`} className="flex items-baseline justify-between gap-3 border-b border-line py-2.5 last:border-b-0">
                    <span className="min-w-0 [overflow-wrap:anywhere]"><span className="type-row block">{item.title}</span><span className="type-sub text-text2">{day(item.date)}・{away(item.date)}</span></span>
                    <Money value={item.amount} className="type-amount-row" />
                  </li>
                ))}
              </ul>
            </section>
          )}
          {!choosing && (
            <p className="flex flex-wrap gap-2">
              <Link href={href} className={buttonVariants({ variant: 'outline' })}>{t(id ? 'ui.budget.seeTransactions' : 'ui.budget.seeAll')}</Link>
              {row && (row.posted > 0 || row.pending.length > 0) && <Link href="/finance/recurring" className={buttonVariants({ variant: 'outline' })}>{t('ui.shell.tabs.recurring')}</Link>}
            </p>
          )}
        </div>
      </Sheet>
      <Presence>{conflict && (
        <ConflictDialog
          rows={conflict.rows.map(({ amount: latest }) => [name, latest ? say(latest) : t('ui.budget.notSet'), say(Number(evaluateAmount(amount, 0).text) || 0), true] as const)}
          onLatest={takeLatest} onMine={() => { accept(); void save(); }} onClose={() => setConflict(null)}
        />
      )}</Presence>
    </>
  );
}
