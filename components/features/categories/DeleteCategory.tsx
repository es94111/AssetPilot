'use client';

import Link from 'next/link';
import { useEffect, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button, buttonVariants } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { SelectField } from '@/components/ui/Field';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError, getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { isUnsure, ledgerApi, Refused } from '@/lib/saveOnce';
import { Failure, focusIfLost, Notice } from '../plan/parts';
import { useSubmit } from '../plan/useSubmit';
import { categoryHref, moveTargets, type Category } from './model';
import { findUses, LeftOver, moveAndDelete, type Used } from './remove';

/** 刪除分類。有交易時先改到別的分類，伺服器不接受直接刪。每次打開都用新的 key。 */
export function DeleteCategory({ category, categories, today, onClose }: { category: Category; categories: readonly Category[]; today: string; onClose: () => void }) {
  const { t } = useT();
  const show = useToast();
  const { busy, failure, run } = useSubmit();
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  // 刪除後清單會重讀，視窗裡的內容不能跟著變。
  const [{ children, targets }] = useState(() => ({ children: categories.filter((child) => child.parentId === category.id), targets: moveTargets(categories, category) }));
  const [used, setUsed] = useState<Used | null>(null);
  const [problem, setProblem] = useState<unknown>(null);
  const [target, setTarget] = useState('');
  const [needTarget, setNeedTarget] = useState(false);
  const [progress, setProgress] = useState('');
  const [asked, setAsked] = useState(0);
  const started = useRef(false);

  useEffect(() => {
    let active = true;
    setProblem(null);
    findUses(api, [category.id, ...children.map(({ id }) => id)], today.slice(0, 7), { unnamed: category.name, budget: t('ui.categories.del.budget') })
      .then((found) => { if (active) setUsed(found); }, (error) => { if (active) setProblem(error); });
    return () => { active = false; };
  }, [api, category, children, today, t, asked]);

  const name = category.name, inUse = Boolean(used?.total) || started.current;
  const remove = async () => {
    if (inUse && !target) return setNeedTarget(true);
    if (inUse) started.current = true;
    const done = await run(async () => {
      try {
        await moveAndDelete(api, category.id, inUse ? target : null, (moved, left) => setProgress(t('ui.categories.del.moving', { done: moved.toLocaleString(), left: left.toLocaleString() })));
      } catch (error) {
        if (error instanceof LeftOver) throw new Refused(t('ui.categories.del.partly', { count: error.count }));
        if (error instanceof ApiResponseError && error.status === 409) throw new Refused(t('ui.categories.del.conflict'));
        if (isUnsure(error)) throw new Refused(t('ui.categories.del.unsure'));
        // 剛才又有人用這個分類記了一筆：重新數，改成先搬走。
        if (error instanceof ApiResponseError && error.status === 400) setAsked((count) => count + 1);
        throw error;
      } finally {
        setProgress('');
        if (inUse) notifyDataChanged('transactions');
      }
    });
    if (!done) return;
    show(t('ui.categories.del.done', { name }), 'success');
    onClose();
    focusIfLost('categories-head');
  };

  const effects = !used ? [] : [
    ...(children.length ? [t('ui.categories.del.children', { count: children.length, names: children.map((child) => child.name).join('、') })] : []),
    ...(inUse ? [] : [t('ui.categories.del.noTransactions')]),
    ...(used.plans.length ? [t('ui.categories.del.plans', { names: used.plans.join('、') })] : []),
    ...(category.type === 'expense' ? [t('ui.categories.del.invoice')] : []),
  ];
  const stuck = inUse && !targets.length;
  return (
    <Dialog open onOpenChange={(open) => { if (!open && !busy) onClose(); }}>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle className="[overflow-wrap:anywhere]">{t('ui.categories.del.title', { name })}</DialogTitle>
          <DialogDescription>
            {!used ? t(problem ? 'ui.categories.del.failed' : 'ui.categories.del.checking') : inUse ? t(children.length ? 'ui.categories.del.usedChildren' : 'ui.categories.del.used', { name, count: used.total.toLocaleString() }) : t('ui.plan.noUndo')}
          </DialogDescription>
        </DialogHeader>
        {!used && (problem ? <ErrorState error={problem} onRetry={() => setAsked((count) => count + 1)} className="px-0 py-2" /> : <Loading><Skeleton className="h-16 w-full rounded-control" /></Loading>)}
        {used && (
          <>
            {inUse && !busy && <Link href={categoryHref(category.id)} className={buttonVariants({ variant: 'link', className: '-my-3 min-h-12 justify-self-start px-0' })}>{t('ui.categories.form.see')}</Link>}
            {inUse && (stuck ? <Notice>{t('ui.categories.del.noTarget')}</Notice> : (
              <SelectField label={t('ui.categories.del.target')} value={target} disabled={busy} error={needTarget && !target ? t('ui.categories.del.needTarget') : undefined} onChange={(event) => setTarget(event.target.value)}>
                <option value="">{t('ui.categories.del.choose')}</option>
                {targets.map((option) => <option key={option.id} value={option.id}>{option.parentId ? `　${option.name}` : option.name}</option>)}
              </SelectField>
            ))}
            {used.rules.length > 0 && <Notice action={<Link href="/finance/recurring" className={buttonVariants({ variant: 'outline', size: 'sm' })}>{t('ui.categories.del.rulesLink')}</Link>}>{t('ui.categories.del.rules', { names: used.rules.join('、') })}</Notice>}
            {effects.length > 0 && <ul className="type-body grid list-disc gap-1 ps-[1.125rem] text-text2 [overflow-wrap:anywhere]">{effects.map((effect) => <li key={effect}>{effect}</li>)}</ul>}
          </>
        )}
        <p role="status" className="type-sub text-text2 empty:hidden">{progress}</p>
        <Failure text={failure} />
        <DialogFooter>
          <Button type="button" variant="outline" disabled={busy} onClick={onClose}>{t('common.cancel')}</Button>
          {!stuck && <Button type="button" variant="danger" loading={busy} disabled={!used} onClick={remove}>{t(failure ? 'ui.core.tryAgain' : inUse ? 'ui.categories.del.moveAndDelete' : 'ui.plan.delete')}</Button>}
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
