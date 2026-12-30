'use client';

import { useMemo, useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { Presence } from '@/components/ui/Presence';
import { Sheet } from '@/components/ui/Sheet';
import { useToast } from '@/components/ui/Toast';
import { evaluateAmount } from '@/lib/amountExpression';
import { getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { createOnce, ledgerApi } from '@/lib/saveOnce';
import { addMonthsClamped, buildAmortizationSchedule, isValidGoalDate, MAX_REPAYMENT_PERIODS, MAX_TARGET_AMOUNT } from '@/lib/savingsGoal';
import { useDates } from '../plan/dates';
import { AmountField, Facts, Failure } from '../plan/parts';
import { useSay } from '../home/format';
import { useEdit } from '../plan/useEdit';
import { useSubmit } from '../plan/useSubmit';
import { ConflictDialog } from '../transactions/form/ConflictDialog';
import { planContents, type Plan } from './model';

interface Body { name: string; principal: number; annualRatePercent: number; periods: number; startDate: string; accountId: string | null }
type Errors = Partial<Record<'name' | 'principal' | 'rate' | 'periods' | 'date', string>>;

interface Props { open: boolean; plan: Plan | null; today: string; onClose: () => void; onDelete: (plan: Plan) => void }

/** 新增或修改還款計畫。數字填好就看得到每月要繳多少，和伺服器用同一套算法。 */
export function PlanForm({ open, plan, today, onClose, onDelete }: Props) {
  const { t } = useT();
  const show = useToast();
  const { month } = useDates(today);
  const { canWrite } = useActiveLedger();
  const say = useSay();
  const { busy, failure, run, clear } = useSubmit();
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const [create] = useState(() => createOnce<Plan, Body>({
    api, url: '/api/repayment-plans',
    matches: (row, body) => row.name === body.name && Number(row.principal) === body.principal && Number(row.annualRatePercent) === body.annualRatePercent && Number(row.periods) === body.periods && row.startDate === body.startDate,
  }));
  const edit = useEdit<Plan>({ api, url: '/api/repayment-plans', opened: plan, scope: 'repayment-plans' });
  const [name, setName] = useState(plan?.name ?? '');
  const [amount, setAmount] = useState(plan ? String(plan.principal) : '');
  const [rate, setRate] = useState(plan ? String(plan.annualRatePercent) : '');
  const [periods, setPeriods] = useState(plan ? String(plan.periods) : '');
  const [date, setDate] = useState(plan?.startDate ?? today);
  const [errors, setErrors] = useState<Errors>({});

  const entered = evaluateAmount(amount, 0), principal = entered.status === 'ok' ? Number(entered.text) : 0;
  const annual = rate.trim() === '' ? 0 : Number(rate), count = periods.trim() === '' ? 0 : Number(periods);
  const rateOk = Number.isFinite(annual) && annual >= 0 && annual <= 100, countOk = Number.isInteger(count) && count >= 1 && count <= MAX_REPAYMENT_PERIODS;
  const amountOk = principal >= 1 && principal <= MAX_TARGET_AMOUNT, dateOk = isValidGoalDate(date);
  const preview = useMemo(() => {
    if (!amountOk || !rateOk || !countOk) return null;
    try { return buildAmortizationSchedule({ principal, annualRatePercent: annual, periods: count }); } catch { return null; }
  }, [amountOk, rateOk, countOk, principal, annual, count]);

  async function save(against?: Plan) {
    const found: Errors = {};
    if (!name.trim()) found.name = t('ui.goals.plan.needName');
    if (!amountOk) found.principal = t(principal > MAX_TARGET_AMOUNT ? 'ui.goals.form.maxAmount' : 'ui.goals.form.needAmount');
    if (!rateOk) found.rate = t('ui.goals.plan.needRate');
    if (!countOk) found.periods = t('ui.goals.plan.needPeriods');
    if (!dateOk) found.date = t('ui.goals.form.needDate');
    setErrors(found);
    if (Object.keys(found).length) return;
    const body: Body = { name: name.trim(), principal, annualRatePercent: annual, periods: count, startDate: date, accountId: (against ?? edit.base)?.accountId || null }; // 網頁沒有這一欄，App 設的帳戶要留著
    if (!await run(() => (plan ? edit.save(body, planContents(body), planContents, against) : create(body)))) return;
    show(t(plan ? 'ui.goals.form.updated' : 'ui.goals.form.created', { name: body.name }), 'success');
    onClose();
    notifyDataChanged('repayment-plans');
  }

  const latest = edit.conflict;
  const takeLatest = () => {
    const now = edit.accept();
    setName(now.name);
    setAmount(String(now.principal));
    setRate(String(now.annualRatePercent));
    setPeriods(String(now.periods));
    setDate(now.startDate);
    setErrors({});
    clear();
  };

  return (
    <>
      <Sheet
        open={open && canWrite} onOpenChange={(next) => { if (!next && !busy) onClose(); }} title={t(plan ? 'ui.goals.plan.edit' : 'ui.goals.plan.add')}
        footer={(
          <>
            {plan && <Button type="button" variant="ghost" className="text-danger hover:bg-danger-soft hover:text-danger tablet:me-auto" disabled={busy} onClick={() => onDelete(plan)}>{t('ui.plan.delete')}</Button>}
            <Button type="submit" form="plan-form" loading={busy}>{t(failure ? 'ui.core.tryAgain' : plan ? 'ui.plan.saveChanges' : 'ui.plan.save')}</Button>
          </>
        )}
      >
        <form id="plan-form" noValidate onSubmit={(event) => { event.preventDefault(); void save(); }}>
          <fieldset disabled={busy} className="space-y-5">
            <Field label={t('ui.goals.plan.name')} value={name} maxLength={60} autoComplete="off" onChange={(event) => setName(event.target.value)} error={errors.name} />
            <AmountField label={t('ui.goals.plan.principalField')} hint={t('ui.goals.plan.principalHint')} value={amount} onChange={setAmount} error={errors.principal} />
            <div className="grid grid-cols-[repeat(auto-fit,minmax(min(9rem,100%),1fr))] gap-x-3 gap-y-5">
              <Field label={t('ui.goals.plan.rate')} suffix="%" inputMode="decimal" autoComplete="off" value={rate} placeholder="0" onChange={(event) => setRate(event.target.value)} error={errors.rate} />
              <Field label={t('ui.goals.plan.count')} suffix={t('ui.goals.plan.countUnit')} inputMode="numeric" autoComplete="off" value={periods} onChange={(event) => setPeriods(event.target.value)} error={errors.periods} hint={t('ui.goals.plan.countHint')} />
            </div>
            <Field type="date" label={t('ui.goals.plan.start')} value={date} onChange={(event) => setDate(event.target.value)} error={errors.date} hint={t('ui.goals.plan.startHint')} />
          </fieldset>
          {preview && (
            <section aria-labelledby="plan-preview" aria-live="polite" className="mt-5 rounded-control bg-surface2 px-4 py-3.5 forced-colors:border">
              <h3 id="plan-preview" className="type-sub font-semibold text-text2">{t('ui.goals.plan.preview')}</h3>
              <p className="mt-1"><span className="type-body me-2">{t('ui.goals.plan.monthly')}</span><Money value={preview.monthlyPayment} className="type-amount-mid" /></p>
              <Facts
                className="mt-3"
                items={[
                  { label: t('ui.goals.plan.interest'), value: <Money value={preview.totalInterest} /> },
                  { label: t('ui.goals.plan.total'), value: <Money value={preview.totalPayment} /> },
                  ...(dateOk ? [{ label: t('ui.goals.plan.end'), value: month(addMonthsClamped(date, count - 1)) }] : []),
                ]}
              />
            </section>
          )}
          <Failure text={failure} className="mt-5" />
        </form>
      </Sheet>
      <Presence>{latest && (
        <ConflictDialog
          rows={[
            [t('ui.goals.plan.name'), latest.name, name.trim(), true],
            [t('ui.goals.plan.principalField'), say(latest.principal), say(principal)],
            [t('ui.goals.plan.rate'), `${latest.annualRatePercent}%`, `${annual}%`],
            [t('ui.goals.plan.count'), String(latest.periods), String(count)],
            [t('ui.goals.plan.start'), latest.startDate, date],
          ]}
          onLatest={takeLatest} onMine={() => void save(edit.accept())} onClose={edit.dismiss}
        />
      )}</Presence>
    </>
  );
}
