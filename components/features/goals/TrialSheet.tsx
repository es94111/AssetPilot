'use client';

import { Minus, Plus } from 'lucide-react';
import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, IconButton } from '@/components/ui/button';
import { SelectField } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { Segmented } from '@/components/ui/Segmented';
import { Sheet } from '@/components/ui/Sheet';
import { evaluateAmount } from '@/lib/amountExpression';
import { goalTrial, monthGap, monthlyPace } from '@/lib/goalPlan';
import { useSay } from '../home/format';
import { useDates } from '../plan/dates';
import { AmountField } from '../plan/parts';
import { isLinked, type Goal } from './model';

const STEP = 500, LIMIT = 1_000_000;
const PRESETS = [1_000, 3_000, 5_000];
const HORIZONS = ['6', '12', '24'] as const;

/** 儲蓄試算：每月多存（或少存）一點，目標會提早多久，一段時間後差多少。只算給人看，不會存。 */
export function TrialSheet({ open, goals, start, today, onClose }: { open: boolean; goals: readonly Goal[]; start: string; today: string; onClose: () => void }) {
  const { t } = useT();
  const say = useSay();
  const { month, span } = useDates(today);
  const [picked, setPicked] = useState(start);
  const [way, setWay] = useState<'more' | 'less'>('more');
  const [text, setText] = useState('3000');
  const [horizon, setHorizon] = useState<(typeof HORIZONS)[number]>('12');

  const entered = evaluateAmount(text, 0), size = Math.min(LIMIT, entered.status === 'ok' ? Number(entered.text) : 0);
  const adjust = way === 'more' ? size : -size;
  const change = (value: number) => {
    const next = Math.max(-LIMIT, Math.min(LIMIT, value));
    if (next !== 0) setWay(next > 0 ? 'more' : 'less');
    setText(String(Math.abs(next)));
  };
  const goal = goals.find((item) => item.id === picked) ?? null;
  const pace = goal && isLinked(goal) ? Math.max(0, monthlyPace(goal, today) ?? 0) : 0;
  const trial = goal ? goalTrial(goal.remainingAmount, pace, adjust, today) : null;
  const late = goal && trial?.date ? monthGap(goal.targetDate, trial.date) : 0;
  const total = adjust * Number(horizon), words = t(way === 'more' ? 'ui.goals.trial.more' : 'ui.goals.trial.less', { amount: say(size) });

  let title = '', line = '';
  if (trial) {
    if (trial.months === null) { title = t('ui.goals.trial.never'); line = t(pace + adjust > 0 ? 'ui.goals.trial.tooLong' : 'ui.goals.trial.nothing'); }
    else if (trial.earlier === null) { title = t('ui.goals.finish', { month: month(trial.date!) }); line = t('ui.goals.trial.fromZero', { amount: say(pace + adjust), count: trial.months }); }
    else {
      title = trial.earlier > 0 ? t('ui.goals.trial.earlier', { span: span(trial.earlier) }) : trial.earlier < 0 ? t('ui.goals.trial.later', { span: span(-trial.earlier) }) : t('ui.goals.trial.same');
      line = t('ui.goals.trial.compare', { words, month: month(trial.date!), base: month(goalTrial(goal!.remainingAmount, pace, 0, today).date!) });
    }
  }
  return (
    <Sheet open={open} onOpenChange={(next) => { if (!next) onClose(); }} title={t('ui.goals.trial.title')} description={t('ui.goals.trial.hint')}>
      <div className="space-y-6">
        {goals.length > 0 && (
          <SelectField label={t('ui.goals.trial.goal')} value={goal ? picked : ''} onChange={(event) => setPicked(event.target.value)}>
            {goals.map((item) => <option key={item.id} value={item.id}>{item.name}</option>)}
            <option value="">{t('ui.goals.trial.noGoal')}</option>
          </SelectField>
        )}
        <div>
          <Segmented label={t('ui.goals.trial.way')} value={way} onChange={setWay} options={[{ value: 'more', label: t('ui.goals.trial.wayMore') }, { value: 'less', label: t('ui.goals.trial.wayLess') }]} />
          <div className="mt-3 flex items-end gap-2">
            <IconButton label={t('ui.goals.trial.minus')} icon={<Minus aria-hidden="true" />} variant="outline" className="max-tablet:size-12" onClick={() => change(adjust - STEP)} />
            <AmountField className="flex-1" label={t('ui.goals.trial.amount')} value={text} onChange={setText} />
            <IconButton label={t('ui.goals.trial.plus')} icon={<Plus aria-hidden="true" />} variant="outline" className="max-tablet:size-12" onClick={() => change(adjust + STEP)} />
          </div>
          <div className="mt-3 flex flex-wrap gap-2">
            {PRESETS.map((value) => <Button key={value} type="button" size="sm" variant={adjust === value ? 'secondary' : 'outline'} aria-pressed={adjust === value} onClick={() => change(value)}>{value.toLocaleString('en-US')}</Button>)}
          </div>
        </div>
        {trial && (
          <div role="status" className="rounded-control bg-accent-soft px-4 py-4 forced-colors:border" data-trial="">
            <p className="type-title">{title}</p>
            <p className="type-body mt-1 text-text2">{line}</p>
            {trial.date && <p className={`type-body mt-1 ${late > 0 ? 'font-medium text-warn' : 'text-text2'}`}>{late > 0 ? t('ui.goals.later', { span: span(late) }) : late < 0 ? t('ui.goals.sooner', { span: span(-late) }) : t('ui.goals.onTime')}</p>}
          </div>
        )}
        <section aria-labelledby="trial-total">
          <h3 id="trial-total" className="type-section">{t('ui.goals.trial.total')}</h3>
          <Segmented className="mt-3" label={t('ui.goals.trial.horizon')} value={horizon} onChange={setHorizon} options={HORIZONS.map((value) => ({ value, label: t('ui.goals.trial.months', { count: value }) }))} />
          <p role="status" className="mt-3"><span className="type-body me-2">{t(total < 0 ? 'ui.goals.trial.totalLess' : 'ui.goals.trial.totalMore')}</span><Money value={Math.abs(total)} className="type-amount-large" /></p>
        </section>
        <p className="type-sub text-text2">{t('ui.goals.trial.note')}</p>
      </div>
    </Sheet>
  );
}
