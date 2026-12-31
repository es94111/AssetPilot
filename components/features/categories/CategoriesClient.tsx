'use client';

import { ArrowDownUp, Plus } from 'lucide-react';
import { useMemo, useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { SearchField } from '@/components/ui/Field';
import { Presence } from '@/components/ui/Presence';
import { Segmented } from '@/components/ui/Segmented';
import { SkeletonRows } from '@/components/ui/Skeleton';
import { useToast } from '@/components/ui/Toast';
import { getActiveLedgerId } from '@/lib/clientApi';
import { ledgerApi } from '@/lib/saveOnce';
import { Stale } from '../home/Notices';
import { useHomeData } from '../home/useHomeData';
import { useToday } from '../plan/dates';
import { Failure } from '../plan/parts';
import '../plan/plan.css';
import { useSubmit } from '../plan/useSubmit';
import { Arrange } from './Arrange';
import './categories.css';
import { CategoryForm } from './CategoryForm';
import { CategoryList } from './CategoryList';
import { DeleteCategory } from './DeleteCategory';
import { CATEGORIES_URL, groupCategories, searchGroups, type Category, type Kind, type UsedCategory } from './model';

/** 分類不多時一眼就看完，不用搜尋。 */
const SEARCH_FROM = 15;

export default function CategoriesClient() {
  const { t } = useT();
  const toast = useToast();
  const { timezone, canWrite } = useActiveLedger();
  const today = useToday(timezone);
  const list = useHomeData<UsedCategory[]>(CATEGORIES_URL);
  const { busy, failure, run } = useSubmit();
  const [kind, setKind] = useState<Kind>('expense');
  const [keyword, setKeyword] = useState('');
  const [form, setForm] = useState<{ key: number; open: boolean; item: Category | null; parentId?: string } | null>(null);
  const [arrange, setArrange] = useState<{ key: number; open: boolean } | null>(null);
  const [deleting, setDeleting] = useState<Category | null>(null);

  const all = useMemo(() => list.data ?? [], [list.data]);
  const groups = useMemo(() => groupCategories(all, kind), [all, kind]);
  const size = groups.reduce((sum, { children }) => sum + 1 + children.length, 0);
  const shown = size >= SEARCH_FROM ? searchGroups(groups, keyword) : groups;

  const openForm = (item: Category | null, parentId?: string) => {
    if (item) list.reload(); // 沒用過的分類才能換種類，筆數要是最新的
    setForm({ key: Date.now(), open: true, item, parentId });
  };
  const closeForm = () => setForm((now) => now && { ...now, open: false });
  const restore = () => run(async () => {
    const { restored } = await ledgerApi(getActiveLedgerId()).send('POST', '/api/categories/restore-defaults');
    toast(restored > 0 ? t('ui.categories.restored', { count: restored }) : t('ui.categories.restoredNone'), restored > 0 ? 'success' : 'info');
  });

  const add = (variant: 'default' | 'outline') => <Button type="button" variant={variant} onClick={() => openForm(null)}><Plus aria-hidden="true" />{t('ui.categories.add')}</Button>;
  const content = () => {
    if (!list.data) return list.error ? <LoadErrorState error={list.error} onRetry={list.reload} /> : <Card padded={false} className="py-3"><SkeletonRows count={8} /></Card>;
    if (!groups.length) {
      return (
        <Card>
          <EmptyState
            character="pilot" title={t(kind === 'income' ? 'ui.categories.emptyIncome' : 'ui.categories.emptyExpense')} hint={canWrite ? t('ui.categories.emptyHint') : undefined}
            action={canWrite ? <>{add('default')}<Button type="button" variant="outline" loading={busy} onClick={restore}>{t('ui.categories.restore')}</Button></> : undefined}
          />
          <Failure text={failure} />
        </Card>
      );
    }
    return (
      <>
        {shown.length > 0
          ? <CategoryList groups={shown} all={all} today={today} canWrite={canWrite} onOpen={openForm} />
          : <Card><EmptyState compact title={t('ui.categories.searchNone', { keyword: keyword.trim() })} action={<Button type="button" variant="outline" onClick={() => setKeyword('')}>{t('ui.categories.searchClear')}</Button>} /></Card>}
        <p className="type-sub px-1 text-text2">{t('ui.categories.countNote')}</p>
      </>
    );
  };

  return (
    <div>
      <PageHeader title={t('ui.shell.nav.settings')} actions={canWrite && groups.length > 0 ? add('outline') : undefined} />
      <div className="plan-stack desktop:pt-2">
        {list.data && Boolean(list.error) && <Stale error={list.error} at={list.at} timezone={timezone} onRetry={list.reload} />}
        <div className="flex flex-wrap items-center gap-x-2 gap-y-3 desktop:gap-x-3">
          <Segmented label={t('ui.categories.kind')} value={kind} onChange={(next) => { setKind(next); setKeyword(''); }} options={[{ value: 'expense', label: t('features.common.expense') }, { value: 'income', label: t('features.common.income') }]} />
          {canWrite && size > 1 && <Button type="button" variant="ghost" className="ms-auto desktop:ms-0" onClick={() => setArrange({ key: Date.now(), open: true })}><ArrowDownUp aria-hidden="true" strokeWidth={1.75} />{t('ui.categories.sort')}</Button>}
          {size >= SEARCH_FROM && <SearchField label={t('ui.categories.search')} value={keyword} onChange={setKeyword} className="basis-full desktop:ms-auto desktop:basis-80" />}
        </div>
        {content()}
      </div>
      {form && (
        <CategoryForm
          key={form.key} open={form.open} item={form.item} kind={kind} parentId={form.parentId} categories={all} onClose={closeForm}
          onDelete={(category) => { closeForm(); setDeleting(category); }} onAddChild={(parent) => openForm(null, parent.id)}
        />
      )}
      {arrange && canWrite && <Arrange key={arrange.key} open={arrange.open} kind={kind} groups={groups} onClose={() => setArrange((now) => now && { ...now, open: false })} />}
      <Presence>{deleting && canWrite && <DeleteCategory key={deleting.id} category={deleting} categories={all} today={today} onClose={() => setDeleting(null)} />}</Presence>
    </div>
  );
}
