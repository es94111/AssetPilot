'use client';

import { Plus } from 'lucide-react';
import { useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card, CardHeader } from '@/components/ui/Card';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { EmptyState } from '@/components/ui/EmptyState';
import { SearchField } from '@/components/ui/Field';
import { Row } from '@/components/ui/Row';
import { SkeletonRows } from '@/components/ui/Skeleton';
import { ApiResponseError, getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { ledgerApi } from '@/lib/saveOnce';
import type { Category } from '../categories/model';
import { Stale } from '../home/Notices';
import { useHomeData } from '../home/useHomeData';
import { useToday } from '../plan/dates';
import { DeleteDialog, type Deletion } from '../plan/parts';
import '../plan/plan.css';
import { nameKey, tagColor, tagHref, type Tag } from './model';
import { Columns } from '../settings/shared/list';
import { Stats } from './Stats';
import { TagForm } from './TagForm';
import './tags.css';

const SEARCH_FROM = 15;
const HEAD = 'px-4 pt-4 pb-1 tablet:px-5 tablet:pt-5 desktop:px-6';

export default function TagsClient() {
  const { t } = useT();
  const { timezone, canWrite } = useActiveLedger();
  const today = useToday(timezone);
  const list = useHomeData<Tag[]>('/api/tags'), categories = useHomeData<Category[]>('/api/categories');
  const [keyword, setKeyword] = useState('');
  const [form, setForm] = useState<{ key: number; open: boolean; item: Tag | null } | null>(null);
  const [deletion, setDeletion] = useState<Deletion | null>(null);

  const all = list.data ?? [], searchable = all.length >= SEARCH_FROM;
  const shown = searchable && keyword.trim() ? all.filter(({ name }) => nameKey(name).includes(nameKey(keyword))) : all;
  const active = shown.filter(({ isActive }) => isActive), off = shown.filter(({ isActive }) => !isActive);

  const openForm = (item: Tag | null) => setForm({ key: Date.now(), open: true, item });
  const closeForm = () => setForm((now) => now && { ...now, open: false });
  const askDelete = (tag: Tag) => {
    const api = ledgerApi(getActiveLedgerId());
    closeForm();
    setDeletion({
      title: t('ui.tags.del.title'), name: tag.name,
      effects: tag.usageCount ? [t('ui.tags.del.used', { count: tag.usageCount.toLocaleString() }), ...(tag.isActive ? [t('ui.tags.del.off')] : [])] : [t('ui.tags.del.unused')],
      remove: () => api.send('DELETE', `/api/tags/${encodeURIComponent(tag.id)}`).catch((reason: unknown) => { if (!(reason instanceof ApiResponseError && reason.status === 404)) throw reason; }),
      done: t('ui.categories.del.done', { name: tag.name }), onDeleted: () => notifyDataChanged('transactions'), focusAfter: 'tags-head',
    });
  };

  const row = (tag: Tag) => (
    <li key={tag.id}>
      <Row
        icon={<CategoryIcon name="" color={tagColor(tag.color)} />} title={tag.name}
        amount={<span className="type-body text-text2">{tag.usageCount ? t('ui.tags.count', { count: tag.usageCount.toLocaleString() }) : t('ui.tags.unused')}</span>}
        {...(canWrite ? { onClick: () => openForm(tag) } : { href: tagHref(tag.id) })}
      />
    </li>
  );
  const add = (variant: 'default' | 'outline') => <Button type="button" variant={variant} onClick={() => openForm(null)}><Plus aria-hidden="true" />{t('ui.tags.add')}</Button>;
  const content = () => {
    if (!list.data) return list.error ? <LoadErrorState error={list.error} onRetry={list.reload} /> : <Card padded={false} className="py-3"><SkeletonRows count={5} /></Card>;
    if (!all.length) return <Card><EmptyState character="pilot" title={t('ui.tags.empty')} hint={t(canWrite ? 'ui.tags.intro' : 'ui.tags.emptyViewer')} action={canWrite ? add('default') : undefined} /></Card>;
    // 有統計時標籤在左、統計在右；都還沒用過就只有清單，用整個寬度。
    const beside = today !== '' && all.some(({ usageCount }) => usageCount > 0), rows = beside ? 'plan-rows' : 'plan-rows ui-pairs';
    const cards = (
      <>
        {!shown.length && <Card><EmptyState compact title={t('ui.tags.searchNone', { keyword: keyword.trim() })} action={<Button type="button" variant="outline" onClick={() => setKeyword('')}>{t('ui.categories.searchClear')}</Button>} /></Card>}
        {active.length > 0 && <Card padded={false} aria-labelledby="tags-head" data-tags=""><CardHeader id="tags-head" title={t('ui.tags.head')} className={HEAD} /><ul className={rows}>{active.map(row)}</ul></Card>}
        {off.length > 0 && (
          <Card padded={false} aria-labelledby="tags-off" data-tags="">
            <CardHeader id="tags-off" title={t('ui.tags.off')} className={HEAD} />
            <p className="type-body px-4 pb-2 text-text2 tablet:px-5 desktop:px-6">{t('ui.tags.offHint')}</p>
            <ul className={rows}>{off.map(row)}</ul>
          </Card>
        )}
      </>
    );
    return (
      <>
        <p className="type-body px-1 text-pretty text-text2">{t('ui.tags.intro')}</p>
        {searchable && <SearchField label={t('ui.tags.search')} value={keyword} onChange={setKeyword} />}
        {beside ? (
          <Columns wide="both" className="[&>div]:items-start [&>div]:desktop:pt-0">
            <div className="plan-stack">{cards}</div>
            <Stats tags={all} categories={categories.data ?? []} today={today} />
          </Columns>
        ) : <div className="plan-stack">{cards}</div>}
      </>
    );
  };

  return (
    <div>
      <PageHeader title={t('ui.shell.nav.settings')} actions={canWrite && all.length > 0 ? add('outline') : undefined} />
      <div className="plan-stack desktop:pt-2">
        {list.data && Boolean(list.error) && <Stale error={list.error} at={list.at} timezone={timezone} onRetry={list.reload} />}
        {content()}
      </div>
      {form && <TagForm key={form.key} open={form.open} item={form.item} tags={all} onClose={closeForm} onDelete={askDelete} />}
      <DeleteDialog item={deletion} onClose={() => setDeletion(null)} />
    </div>
  );
}
