'use client';

import { useMemo, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { SelectField } from '@/components/ui/Field';
import { ErrorState } from '@/components/ui/AsyncState';
import { Money } from '@/components/ui/Money';
import { Presence } from '@/components/ui/Presence';
import { Segmented } from '@/components/ui/Segmented';
import { Sheet } from '@/components/ui/Sheet';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useToast } from '@/components/ui/Toast';
import { evaluateAmount } from '@/lib/amountExpression';
import { budgetChanges, roundSuggestion, shiftMonth } from '@/lib/budgetPlan';
import { acceptBudgets, BudgetConflict, saveBudgets } from '@/lib/budgetSave';
import { getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { ledgerApi, Refused } from '@/lib/saveOnce';
import { useSay } from '../home/format';
import { useHomeData } from '../home/useHomeData';
import { AmountField, Facts, Failure } from '../plan/parts';
import { useSubmit } from '../plan/useSubmit';
import { ConflictDialog } from '../transactions/form/ConflictDialog';
import { fixedMonthly, type Budget, type Category, type Rule } from './model';
import { useHistory } from './useHistory';

export type Method = 'copy' | 'last' | 'usual' | 'own';
type Step = 1 | 2 | 3;

interface Props {
  /** 打開時固定的月份與目前的預算。 */
  yearMonth: string;
  today: string;
  budgets: readonly Budget[];
  categories: readonly Category[];
  rules: readonly Rule[];
  /** 直接用這個方式開始，跳過第一步。 */
  start?: Method;
  open: boolean;
  onClose: () => void;
}

const numberOf = (text: string) => { const result = evaluateAmount(text, 0); return result.status === 'ok' ? Number(result.text) : 0; };

/** 設定整個月的預算：選方式 → 調整 → 確認後存。 */
export function SetupSheet({ yearMonth, today, budgets, categories, rules, start, open, onClose }: Props) {
  const { t } = useT();
  const say = useSay();
  const show = useToast();
  const { busy, failure, run, clear } = useSubmit();
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const [seen] = useState(() => new Map(budgets.map((budget) => [budget.categoryId ?? '', Number(budget.amount)])));
  const history = useHistory(yearMonth, today.slice(0, 7), open);
  const before = shiftMonth(yearMonth, -1);
  const previous = useHomeData<Budget[]>(open ? `/api/budgets?yearMonth=${before}` : null);

  const [step, setStep] = useState<Step>(1);
  const [method, setMethod] = useState<Method | null>(start ?? null);
  const [scope, setScope] = useState<'all' | 'total'>('all');
  const [amounts, setAmounts] = useState<Map<string, string> | null>(null);
  const [added, setAdded] = useState<string[]>([]);
  const [invalid, setInvalid] = useState(false);
  const [conflict, setConflict] = useState<BudgetConflict | null>(null);
  /** 別的地方剛改過、選了用現在內容的分類。只設總預算時也不能把它們移除。 */
  const [kept, setKept] = useState<ReadonlyMap<string, number>>(new Map());

  const month = Number(yearMonth.slice(5, 7)), beforeMonth = Number(before.slice(5, 7)), lastMonth = Number(history.lastMonth.slice(5, 7));
  const fixed = useMemo(() => fixedMonthly(rules, categories), [rules, categories]);
  const parents = useMemo(() => categories.filter((category) => !category.parentId), [categories]);
  const hasPast = (history.past?.length ?? 0) > 0, canCopy = (previous.data?.length ?? 0) > 0;
  const hasLast = history.past?.some((past) => past.yearMonth === history.lastMonth) ?? false;
  const loading = !history.past || !previous.data, failed = history.error ?? (previous.data ? null : previous.error);
  const choice: Method = method ?? (canCopy && !budgets.length ? 'copy' : hasPast ? 'usual' : 'own');

  /** 依選的方式填好金額。已經設過的分類一律列出來，留空才看得出會被移除。 */
  const fill = (by: Method) => {
    const current = new Map(budgets.map((budget) => [budget.categoryId ?? '', Number(budget.amount)]));
    const copied = new Map((previous.data ?? []).map((budget) => [budget.categoryId ?? '', Number(budget.amount)]));
    const value = (id: string) => {
      if (by === 'copy' || by === 'own') return (by === 'copy' ? copied : current).get(id) ?? 0;
      // 新加的固定支出還沒出現在之前的花費裡，建議不能比它少。
      const least = fixed.get(id) ?? 0, spent = by === 'last' ? history.latest(id) : history.usual(id);
      return least > spent ? Math.max(spent, roundSuggestion(least)) : spent;
    };
    const ids = ['', ...parents.map((parent) => parent.id), ...categories.filter((category) => category.parentId && (current.has(category.id) || (by === 'copy' && copied.has(category.id)))).map((category) => category.id)];
    const filled = new Map(ids.map((id): [string, string] => {
      const category = categories.find((item) => item.id === id);
      // 照花費填時，子分類已經算在父分類裡，沿用原本設的。
      const amount = category?.parentId && by !== 'copy' ? current.get(id) ?? 0 : value(id);
      return [id, amount ? String(Math.round(amount)) : ''];
    }));
    if (by === 'last' || by === 'usual') {
      const all = parents.reduce((total, parent) => total + Number(filled.get(parent.id) || 0), 0);
      if (all > Number(filled.get('') || 0)) filled.set('', String(all));
    }
    setAmounts(filled);
    setKept(new Map());
    setAdded([]);
    setInvalid(false);
    clear();
    setStep(2);
  };
  // 從「沿用上個月」進來時，資料到了就直接到第二步。
  const [skipped, setSkipped] = useState(!start);
  if (!skipped && !loading) { setSkipped(true); fill(start!); }

  const set = (id: string, value: string) => { setInvalid(false); setKept((now) => new Map([...now].filter(([other]) => other !== id))); setAmounts((now) => new Map(now).set(id, value)); };
  const total = numberOf(amounts?.get('') ?? '');
  const child = (id: string) => categories.find((category) => category.id === id && category.parentId);
  const active = [...(amounts ?? [])].filter(([id]) => id && scope === 'all');
  // 父分類已經包含子分類，只有父分類沒設時才加子分類。
  const sum = active.reduce((all, [id, text]) => { const parent = child(id)?.parentId; return all + (parent && numberOf(amounts?.get(parent) ?? '') ? 0 : numberOf(text)); }, 0);
  const wanted = new Map([...(amounts ?? [])].map(([id, text]) => [id, kept.get(id) ?? (id && scope === 'total' ? 0 : numberOf(text))]));
  const changes = budgetChanges(budgets, wanted);
  const removed = changes.filter((change) => change.kind === 'remove');
  const income = history.past?.length ? Math.round(history.past.reduce((all, past) => all + past.income, 0) / history.past.length) : 0;
  const planned = total || sum;
  const nameOf = (id: string | null) => (id ? categories.find((category) => category.id === id)?.name ?? t('ui.budget.goneCategory') : t('ui.budget.totalName'));

  async function save() {
    if (!changes.length) { onClose(); return; }
    const done = await run(async () => {
      try {
        await saveBudgets(api, yearMonth, wanted, seen);
      } catch (error) {
        notifyDataChanged('budgets'); // 可能已經存了幾個
        if (!(error instanceof BudgetConflict)) throw error;
        setConflict(error);
        throw new Refused(t('ui.add.conflictTitle'));
      }
    });
    if (!done) return;
    show(t('ui.budget.setup.done', { month, amount: say(planned) }), 'success');
    onClose();
    notifyDataChanged('budgets');
  }

  const accept = () => { acceptBudgets(seen, conflict!); setConflict(null); };
  const takeLatest = () => {
    const rows = conflict!.rows;
    accept();
    setAmounts((now) => new Map([...(now ?? []), ...rows.map(({ categoryId, amount }) => [categoryId, amount ? String(Math.round(amount)) : ''] as const)]));
    setKept((now) => new Map([...now, ...rows.map(({ categoryId, amount }) => [categoryId, amount] as const)]));
    clear();
  };
  const budgetText = (amount: number) => (amount ? say(amount) : t('ui.budget.notSet'));

  const next = () => {
    if (step === 1) fill(choice);
    else if (step === 2 && !planned && !removed.length) setInvalid(true);
    else if (step === 2) setStep(3);
    else void save();
  };
  const methods: { value: Method; title: string; hint: string; disabled?: boolean }[] = [
    ...(canCopy ? [{ value: 'copy' as const, title: t('ui.budget.setup.copy', { month: beforeMonth }), hint: t('ui.budget.setup.copyHint') }] : []),
    { value: 'last', title: t('ui.budget.setup.last'), hint: hasLast ? t('ui.budget.setup.lastHint', { month: lastMonth, amount: say(history.latest('')) }) : t('ui.budget.setup.lastNone', { month: lastMonth }), disabled: !hasLast },
    { value: 'usual', title: t('ui.budget.setup.usual'), hint: hasPast ? t(history.past!.length > 1 ? 'ui.budget.setup.usualHint' : 'ui.budget.setup.usualOne', { count: history.past!.length, amount: say(history.usual('')) }) : t('ui.budget.setup.usualNone'), disabled: !hasPast },
    { value: 'own', title: t('ui.budget.setup.own'), hint: t(budgets.length ? 'ui.budget.setup.ownNow' : 'ui.budget.setup.ownHint') },
  ];
  const rows = [...parents.map((parent) => parent.id), ...[...(amounts?.keys() ?? [])].filter((id) => child(id)), ...added.filter((id) => !amounts?.has(id))];
  const ordered = parents.flatMap((parent) => [parent.id, ...rows.filter((id) => child(id)?.parentId === parent.id)]);
  // 有金額或以前花過的先列，其他收起來。
  const used = (id: string) => Boolean(amounts?.get(id)) || seen.has(id) || added.includes(id) || history.spends(id).some((value) => value > 0) || fixed.has(id) || rows.some((other) => child(other)?.parentId === id && amounts?.has(other));
  const listed = ordered.filter(used), rest = [...parents.filter((parent) => !used(parent.id)), ...categories.filter((category) => category.parentId && !ordered.includes(category.id))];

  const sumText = scope === 'total' ? t('ui.budget.setup.onlyTotal') : !total ? t('ui.budget.setup.sum', { sum: say(sum) })
    : sum > total ? <span className="font-medium text-warn">{t('ui.budget.setup.sumOver', { sum: say(sum), over: say(sum - total) })}</span>
      : sum === total ? t('ui.budget.setup.sumExact', { sum: say(sum) }) : t('ui.budget.setup.sumLeft', { sum: say(sum), left: say(total - sum) });
  const hintOf = (id: string) => {
    const spends = history.spends(id), least = Math.round(fixed.get(id) ?? 0);
    return [
      spends.some((value) => value > 0) ? t('ui.budget.history', { count: spends.length, amounts: spends.map((value) => say(value)).join('／') }) : '',
      least > 0 && id ? t('ui.budget.setup.fixed', { amount: say(least) }) : '',
    ].filter(Boolean).join('。') || undefined;
  };
  return (
    <>
      <Sheet
        open={open}
        onOpenChange={(value) => { if (!value && !busy) onClose(); }}
        title={t('ui.budget.setup.title', { month })}
        description={t('ui.budget.setup.step', { step, name: t(`ui.budget.setup.step${step}`) })}
        footer={!(loading && failed) && (
          <>
            {step === 2 && <div className="budget-sum basis-full" data-at="foot"><p role="status" className="type-sub text-text2">{sumText}</p></div>}
            {step > 1 && <Button type="button" variant="outline" disabled={busy} onClick={() => { clear(); setStep((step - 1) as Step); }}>{t('ui.budget.setup.back')}</Button>}
            <Button type="submit" form="budget-setup" loading={busy} disabled={loading}>{t(step < 3 ? 'ui.budget.setup.next' : failure ? 'ui.core.tryAgain' : changes.length ? 'ui.plan.save' : 'ui.budget.setup.same')}</Button>
          </>
        )}
      >
        <form id="budget-setup" onSubmit={(event) => { event.preventDefault(); if (!busy && !loading) next(); }}>
          {loading ? failed ? <ErrorState error={failed} onRetry={() => { history.reload(); previous.reload(); }} className="px-0" />
            : <Loading className="space-y-3">{[0, 1, 2].map((i) => <Skeleton key={i} className="h-16 w-full" />)}</Loading>
            : step === 1 ? (
              <div className="space-y-6">
                <fieldset className="grid gap-2">
                  <legend className="mb-2 text-sm leading-5 font-semibold">{t('ui.budget.setup.how')}</legend>
                  {methods.map((item) => (
                    <label key={item.value} className="budget-choice">
                      <input type="radio" name="budget-method" data-ui="" value={item.value} checked={choice === item.value} disabled={item.disabled} onChange={() => setMethod(item.value)} />
                      <span className="min-w-0"><span className="type-row block">{item.title}</span><span className="type-sub block text-text2">{item.hint}</span></span>
                    </label>
                  ))}
                </fieldset>
                <div>
                  <p className="mb-2 text-sm leading-5 font-semibold">{t('ui.budget.setup.scope')}</p>
                  <Segmented label={t('ui.budget.setup.scope')} value={scope} onChange={setScope} options={[{ value: 'all', label: t('ui.budget.setup.scopeAll') }, { value: 'total', label: t('ui.budget.setup.scopeTotal') }]} />
                </div>
              </div>
            ) : step === 2 ? (
              <div className="space-y-5">
                <AmountField
                  label={t('ui.budget.totalAmount')} optional={scope === 'all'} value={amounts?.get('') ?? ''} onChange={(value) => set('', value)} error={invalid ? t('ui.budget.setup.needOne') : undefined}
                  hint={hintOf('') ?? t('ui.budget.setup.totalHint')}
                />
                <div className="budget-sum -mt-5" data-at="body"><p className="type-sub text-text2">{sumText}</p></div>
                {scope === 'all' && (
                  <section aria-labelledby="budget-setup-categories" className="space-y-4">
                    <h3 id="budget-setup-categories" className="type-section">{t('ui.budget.setup.categories')}</h3>
                    {listed.map((id) => {
                      const category = categories.find((item) => item.id === id)!;
                      return (
                        <AmountField
                          key={id} className={category.parentId ? 'ms-5' : undefined} label={category.name} value={amounts?.get(id) ?? ''} onChange={(value) => set(id, value)}
                          hint={hintOf(id)}
                        />
                      );
                    })}
                    {rest.length > 0 && (
                      <SelectField label={t('ui.budget.setup.more')} value="" onChange={(event) => { const id = event.target.value; if (id) { setAdded((now) => [...now, id]); set(id, amounts?.get(id) ?? ''); } }}>
                        <option value="">{t('ui.budget.pickCategory')}</option>
                        {rest.map((category) => <option key={category.id} value={category.id}>{category.parentId ? `${categories.find((item) => item.id === category.parentId)?.name ?? ''}／${category.name}` : category.name}</option>)}
                      </SelectField>
                    )}
                  </section>
                )}
              </div>
            ) : (
              <div className="space-y-5">
                <div>
                  <p className="type-sub text-text2">{t(total ? 'ui.budget.totalName' : 'ui.budget.sumName')}</p>
                  <p className="type-amount-large"><Money fit symbol value={planned} /></p>
                  {income > 0 && <p className="type-body mt-1 text-text2">{t(planned > income ? 'ui.budget.setup.incomeOver' : 'ui.budget.setup.incomeLeft', { income: say(income), diff: say(Math.abs(income - planned)) })}</p>}
                </div>
                {scope === 'all' && sum > 0 && total > 0 && sum !== total && <Facts items={[{ label: t('ui.budget.sumName'), value: <Money value={sum} /> }, { label: t(sum > total ? 'ui.budget.setup.overTotal' : 'ui.budget.setup.unassigned'), value: <Money value={Math.abs(total - sum)} /> }]} />}
                {changes.length ? (
                  <section aria-labelledby="budget-changes">
                    <h3 id="budget-changes" className="type-section">{t('ui.budget.setup.changes')}</h3>
                    <ul>
                      {changes.map((change) => (
                        <li key={change.categoryId ?? ''} className="flex flex-wrap items-baseline justify-end gap-x-3 border-b border-line py-2.5 last:border-b-0">
                          <span className="type-row min-w-0 grow [overflow-wrap:anywhere]">{nameOf(change.categoryId)}</span>
                          <span className="type-sub text-text2">{change.kind === 'create' ? t('ui.budget.setup.created') : <>{t('ui.budget.setup.was')} <Money value={change.before} /></>}</span>
                          {change.kind === 'remove' ? <span className="type-row font-semibold text-danger">{t('ui.budget.setup.removed')}</span> : <Money value={change.amount} className="type-amount-row" />}
                        </li>
                      ))}
                    </ul>
                  </section>
                ) : <p className="type-body text-text2">{t('ui.budget.setup.noChange')}</p>}
                <p className="type-sub text-text2">{t('ui.budget.onlyMonth', { month })}</p>
                <Failure text={failure} />
              </div>
            )}
        </form>
      </Sheet>
      <Presence>{conflict && (
        <ConflictDialog
          rows={conflict.rows.map(({ categoryId, amount }) => [nameOf(categoryId), budgetText(amount), budgetText(wanted.get(categoryId) ?? 0), true] as const)}
          onLatest={takeLatest} onMine={() => { accept(); void save(); }} onClose={() => setConflict(null)}
        />
      )}</Presence>
    </>
  );
}
