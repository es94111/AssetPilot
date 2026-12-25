'use client';

import Link from 'next/link';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants } from '@/components/ui/button';
import { Money } from '@/components/ui/Money';
import { Sheet } from '@/components/ui/Sheet';
import { comingDates } from '@/lib/recurringSchedule';
import { weekKey } from '../home/format';
import { useDates } from '../plan/dates';
import { Facts, Failure, useLast } from '../plan/parts';
import { useSubmit } from '../plan/useSubmit';
import type { Item } from './model';
import { Trouble } from './Trouble';

interface Props { item: Item | null; today: string; canWrite: boolean; onClose: () => void; onEdit: (item: Item) => void; onDelete: (item: Item) => void; onToggle: (item: Item) => Promise<unknown>; onCatchUp: () => Promise<unknown> }

/** 一筆固定收支的明細：接下來什麼時候扣、從哪裡扣。修改、暫停、刪除都在這裡。 */
export function RuleSheet(props: Props) {
  const shown = useLast(props.item);
  return shown ? <Panel key={shown.rule.id} {...props} shown={shown} /> : null;
}

function Panel({ item, shown, today, canWrite, onClose, onEdit, onDelete, onToggle, onCatchUp }: Props & { shown: Item }) {
  const { t } = useT();
  const { day, soon, away } = useDates(today);
  const { busy, failure, run } = useSubmit();
  const { rule, group, category, account, amount, original } = shown;
  const fee = rule.type === 'expense' ? Math.max(0, Math.round(Number(rule.fxFee) || 0)) : 0;
  // 暫停的從恢復那天之後算起，現在說不準。
  const dates = group === 'soon' || group === 'later' ? comingDates(shown.next, rule, 3) : [];
  const act = async (work: () => Promise<unknown>) => { if (await run(work)) onClose(); };
  return (
    <Sheet
      open={item !== null} onOpenChange={(open) => { if (!open && !busy) onClose(); }} title={shown.name}
      description={`${t(rule.type === 'income' ? 'features.common.income' : 'features.common.expense')}・${t(`features.recurring.frequencyLabels.${rule.frequency}`)}`}
      footer={canWrite && (
        <>
          <Button type="button" variant="ghost" className="text-danger hover:bg-danger-soft hover:text-danger tablet:me-auto" disabled={busy} onClick={() => onDelete(shown)}>{t('ui.plan.delete')}</Button>
          <Button type="button" variant="outline" loading={busy} onClick={() => act(() => onToggle(shown))}>{t(group === 'paused' ? 'ui.recurring.resume' : 'ui.recurring.pause')}</Button>
          <Button type="button" disabled={busy} onClick={() => onEdit(shown)}>{t('ui.plan.edit')}</Button>
        </>
      )}
    >
      <div className="space-y-6">
        <div>
          <p className="type-amount-large"><Money value={amount} kind={rule.type === 'income' ? 'income' : 'expense'} symbol /></p>
          {original !== null && <p className="type-body text-text2">{t('ui.recurring.from')} <Money value={original} currency={rule.currency} symbol />{fee > 0 && <>・{t('ui.recurring.withFee')} <Money value={fee} /></>}</p>}
        </div>
        <Failure text={failure} />
        {(group === 'stopped' || group === 'missed') && <Trouble item={shown} today={today} canWrite={canWrite} busy={busy} onFix={() => onEdit(shown)} onCatchUp={() => act(onCatchUp)} />}
        {group === 'paused' && <p className="type-body text-text2">{t('ui.recurring.pausedNote')}</p>}
        {dates.length > 0 && (
          <section aria-labelledby="rule-dates">
            <h3 id="rule-dates" className="type-section">{t('ui.recurring.next')}</h3>
            <ol className="mt-1">
              {dates.map((date) => <li key={date} className="type-body flex justify-between gap-3 border-b border-line py-2 last:border-b-0"><span className="text-text">{soon(date)}（{t(weekKey(date))}）</span><span className="text-text2">{away(date)}</span></li>)}
            </ol>
          </section>
        )}
        <Facts
          items={[
            { label: t('ui.recurring.category'), value: category?.name ?? t(rule.categoryId ? 'ui.budget.goneCategory' : 'ui.home.uncategorized') },
            { label: t('ui.recurring.account'), value: account?.name ?? t(rule.accountId ? 'ui.goals.goneAccount' : 'ui.recurring.noAccount') },
            { label: t('ui.recurring.start'), value: day(rule.startDate) },
            { label: t('ui.recurring.last'), value: rule.lastGenerated ? day(rule.lastGenerated) : t('ui.recurring.never') },
            { label: t('ui.recurring.stats'), value: t(rule.excludeFromStats ? 'ui.recurring.statsOut' : 'ui.recurring.statsIn') },
          ]}
        />
        {rule.type === 'expense' && category && !rule.excludeFromStats && <p><Link href="/finance/budget" className={buttonVariants({ variant: 'outline' })}>{t('ui.recurring.seeBudget')}</Link></p>}
      </div>
    </Sheet>
  );
}
