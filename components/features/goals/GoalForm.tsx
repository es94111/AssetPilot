'use client';

import { useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field, SelectField } from '@/components/ui/Field';
import { Presence } from '@/components/ui/Presence';
import { Sheet } from '@/components/ui/Sheet';
import { useToast } from '@/components/ui/Toast';
import { evaluateAmount } from '@/lib/amountExpression';
import { getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { monthlyNeed } from '@/lib/goalPlan';
import { createOnce, ledgerApi } from '@/lib/saveOnce';
import { addMonthsClamped, isValidGoalDate, MAX_TARGET_AMOUNT } from '@/lib/savingsGoal';
import { useSay } from '../home/format';
import { AmountField, Failure, Notice } from '../plan/parts';
import { useEdit } from '../plan/useEdit';
import { useSubmit } from '../plan/useSubmit';
import { ConflictDialog } from '../transactions/form/ConflictDialog';
import { goalContents, type Goal, type Option } from './model';

interface Body { name: string; targetAmount: number; targetDate: string; accountId: string | null; categoryId: string | null }
type Errors = Partial<Record<'name' | 'amount' | 'date' | 'link', string>>;

interface Props { open: boolean; goal: Goal | null; today: string; /** null 是還沒讀到。 */ accounts: readonly Option[] | null; categories: readonly Option[] | null; listFailed: boolean; onRetry: () => void; onClose: () => void; onDelete: (goal: Goal) => void }

/** 新增或修改目標。每次打開都用新的 key，內容才不會留著上一次的。 */
export function GoalForm({ open, goal, today, accounts, categories, listFailed, onRetry, onClose, onDelete }: Props) {
  const { t } = useT();
  const say = useSay();
  const show = useToast();
  const { canWrite } = useActiveLedger();
  const { busy, failure, run, clear } = useSubmit();
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const [create] = useState(() => createOnce<Goal, Body>({
    api, url: '/api/goals',
    matches: (row, body) => row.name === body.name && Number(row.targetAmount) === body.targetAmount && row.targetDate === body.targetDate && (row.accountId ?? null) === body.accountId && (row.categoryId ?? null) === body.categoryId,
  }));
  const edit = useEdit<Goal>({ api, url: '/api/goals', opened: goal, scope: 'goals' });
  const [name, setName] = useState(goal?.name ?? '');
  const [amount, setAmount] = useState(goal ? String(goal.targetAmount) : '');
  const [date, setDate] = useState(goal?.targetDate ?? addMonthsClamped(today, 12));
  const [kind, setKind] = useState(goal?.accountId ? 'account' : goal?.categoryId ? 'category' : '');
  const [link, setLink] = useState(goal?.accountId ?? goal?.categoryId ?? '');
  const [errors, setErrors] = useState<Errors>({});

  const entered = evaluateAmount(amount, 0), target = entered.status === 'ok' ? Number(entered.text) : 0;
  const same = goal && link === (goal.accountId ?? goal.categoryId ?? '');
  const need = target > 0 && isValidGoalDate(date)
    ? monthlyNeed({ targetAmount: target, targetDate: date, startDate: today, contributedAmount: 0, remainingAmount: Math.max(0, target - (same ? goal.contributedAmount : 0)), achieved: false, shortfallAmount: 0 }, today) : null;
  const options = kind === 'account' ? accounts : categories;
  // 還沒讀到時不能說「已刪除」，原本連結的照樣留著，存的時候原樣送回。
  const missing = link && !options?.some((option) => option.id === link);

  async function save(against?: Goal) {
    const found: Errors = {};
    if (!name.trim()) found.name = t('ui.goals.form.needName');
    if (!(target >= 1)) found.amount = t('ui.goals.form.needAmount');
    else if (target > MAX_TARGET_AMOUNT) found.amount = t('ui.goals.form.maxAmount');
    if (!isValidGoalDate(date)) found.date = t('ui.goals.form.needDate');
    if (kind && !link) found.link = t(kind === 'account' ? 'ui.goals.form.needAccount' : 'ui.goals.form.needCategory');
    setErrors(found);
    if (Object.keys(found).length) return;
    const body: Body = { name: name.trim(), targetAmount: target, targetDate: date, accountId: kind === 'account' ? link : null, categoryId: kind === 'category' ? link : null };
    if (!await run(() => (goal ? edit.save(body, goalContents(body), goalContents, against) : create(body)))) return;
    show(t(goal ? 'ui.goals.form.updated' : 'ui.goals.form.created', { name: body.name }), 'success');
    onClose();
    notifyDataChanged('goals');
  }

  const latest = edit.conflict;
  const linkName = (accountId: string | null, categoryId: string | null) => {
    const id = accountId || categoryId;
    if (!id) return t('ui.goals.form.none');
    const list = accountId ? accounts : categories;
    return list?.find((option) => option.id === id)?.name ?? t(!list ? 'ui.goals.form.linkKept' : accountId ? 'ui.goals.goneAccount' : 'ui.budget.goneCategory');
  };
  const takeLatest = () => {
    const now = edit.accept();
    setName(now.name);
    setAmount(String(now.targetAmount));
    setDate(now.targetDate);
    setKind(now.accountId ? 'account' : now.categoryId ? 'category' : '');
    setLink(now.accountId || now.categoryId || '');
    setErrors({});
    clear();
  };

  return (
    <>
      <Sheet
        open={open && canWrite} onOpenChange={(next) => { if (!next && !busy) onClose(); }} title={t(goal ? 'ui.goals.form.edit' : 'ui.goals.add')}
        footer={(
          <>
            {goal && <Button type="button" variant="ghost" className="text-danger hover:bg-danger-soft hover:text-danger tablet:me-auto" disabled={busy} onClick={() => onDelete(goal)}>{t('ui.plan.delete')}</Button>}
            <Button type="submit" form="goal-form" loading={busy}>{t(failure ? 'ui.core.tryAgain' : goal ? 'ui.plan.saveChanges' : 'ui.plan.save')}</Button>
          </>
        )}
      >
        <form id="goal-form" noValidate onSubmit={(event) => { event.preventDefault(); void save(); }}>
          <fieldset disabled={busy} className="space-y-5">
            <Field label={t('ui.goals.form.name')} value={name} maxLength={60} autoComplete="off" onChange={(event) => setName(event.target.value)} error={errors.name} hint={t('ui.goals.form.nameHint')} />
            <AmountField label={t('ui.goals.form.amount')} value={amount} onChange={setAmount} error={errors.amount} />
            <Field type="date" label={t('ui.goals.form.date')} value={date} onChange={(event) => setDate(event.target.value)} error={errors.date} hint={need !== null ? t('ui.goals.form.need', { amount: say(need) }) : undefined} />
            <SelectField
              label={t('ui.goals.form.link')} value={kind} onChange={(event) => { setKind(event.target.value); setLink(''); setErrors((now) => ({ ...now, link: undefined })); }}
              hint={t(kind === 'account' ? 'ui.goals.form.accountHint' : kind === 'category' ? 'ui.goals.form.categoryHint' : 'ui.goals.form.noneHint')}
            >
              <option value="">{t('ui.goals.form.none')}</option>
              <option value="account">{t('ui.goals.form.byAccount')}</option>
              <option value="category">{t('ui.goals.form.byCategory')}</option>
            </SelectField>
            {kind && (
              <SelectField label={t(kind === 'account' ? 'ui.goals.form.account' : 'ui.goals.form.category')} value={link} onChange={(event) => setLink(event.target.value)} error={errors.link}>
                <option value="">{t(kind === 'account' ? 'ui.goals.form.pickAccount' : 'ui.budget.pickCategory')}</option>
                {missing && <option value={link}>{options ? t(kind === 'account' ? 'ui.goals.goneAccount' : 'ui.budget.goneCategory') : t('ui.goals.form.linkKept')}</option>}
                {options?.map((option) => <option key={option.id} value={option.id}>{option.parentId ? `　${option.name}` : option.name}</option>)}
              </SelectField>
            )}
            {kind && !options && listFailed && <Notice role="alert" action={<Button type="button" variant="outline" size="sm" onClick={onRetry}>{t('ui.core.tryAgain')}</Button>}>{t(kind === 'account' ? 'ui.goals.form.accountsFailed' : 'ui.goals.form.categoriesFailed')}</Notice>}
          </fieldset>
          <Failure text={failure} className="mt-5" />
        </form>
      </Sheet>
      <Presence>{latest && (
        <ConflictDialog
          rows={[
            [t('ui.goals.form.name'), latest.name, name.trim(), true],
            [t('ui.goals.form.amount'), say(latest.targetAmount), say(target)],
            [t('ui.goals.form.date'), latest.targetDate, date],
            [t('ui.goals.form.link'), linkName(latest.accountId, latest.categoryId), linkName(kind === 'account' ? link : null, kind === 'category' ? link : null)],
          ]}
          onLatest={takeLatest} onMine={() => void save(edit.accept())} onClose={edit.dismiss}
        />
      )}</Presence>
    </>
  );
}
