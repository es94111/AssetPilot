'use client';

import { useMemo, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { SearchField } from '@/components/ui/Field';
import { cn } from '@/lib/utils';
import type { FormCategory } from './types';

/** 全部分類：左邊父分類，右邊子分類。上面可以搜尋分類，或打以前記過的店名。 */
export function CategoryPicker({ type, categories, shops, selected, onPick, autoFocus }: {
  type: string;
  categories: FormCategory[];
  shops: Map<string, string>;
  selected: string;
  /** 空字串是「先不分類」。 */
  onPick: (id: string) => void;
  autoFocus?: boolean;
}) {
  const { t } = useT();
  const all = useMemo(() => categories.filter((category) => category.type === type), [categories, type]);
  const children = useMemo(() => all.filter((category) => category.parentId), [all]);
  const parents = useMemo(() => all.filter((category) => !category.parentId), [all]);
  const nameOf = (id?: string | null) => all.find((category) => category.id === id)?.name ?? '';
  const [parentId, setParentId] = useState(() => all.find((category) => category.id === selected)?.parentId ?? parents.find((parent) => children.some((child) => child.parentId === parent.id))?.id ?? '');
  const [query, setQuery] = useState('');
  const list = useRef<HTMLDivElement>(null);
  const text = query.trim().toLowerCase();

  const found = useMemo(() => {
    if (!text) return [];
    const rows = children
      .filter((child) => child.name.toLowerCase().includes(text) || nameOf(child.parentId).toLowerCase().includes(text))
      .sort((a, b) => Number(b.name.toLowerCase().includes(text)) - Number(a.name.toLowerCase().includes(text)))
      .map((category) => ({ category, shop: '' }));
    for (const [shop, id] of shops) {
      if (rows.length >= 30) break;
      const category = children.find((child) => child.id === id);
      if (category && shop.toLowerCase().includes(text) && !rows.some((row) => row.category.id === id)) rows.push({ category, shop });
    }
    return rows;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [text, children, shops]);

  const option = (category: FormCategory, detail = '') => (
    <button key={category.id} type="button" data-value={category.id} aria-pressed={category.id === selected} className="txf-option" onClick={() => onPick(category.id)}>
      <CategoryIcon size="sm" name={category.name} parent={nameOf(category.parentId)} color={category.color} kind={category.type as 'expense' | 'income'} />
      <span className="min-w-0 flex-1">
        <span className="type-body block font-medium">{category.name}</span>
        {detail && <span className="type-sub block text-text2">{detail}</span>}
      </span>
    </button>
  );

  /** 上下鍵在清單裡移動，搜尋框按 Enter 選第一個。 */
  const move = (event: React.KeyboardEvent) => {
    if (event.nativeEvent.isComposing || event.keyCode === 229) return;
    const options = [...(list.current?.querySelectorAll<HTMLButtonElement>('.txf-option') ?? [])];
    const at = options.indexOf(document.activeElement as HTMLButtonElement);
    if (event.key === 'ArrowDown' || (event.key === 'ArrowUp' && at >= 0)) {
      event.preventDefault();
      options[Math.max(0, Math.min(options.length - 1, at + (event.key === 'ArrowDown' ? 1 : -1)))]?.focus();
    } else if (event.key === 'Enter' && event.target instanceof HTMLInputElement) {
      event.preventDefault();
      if (text && found[0]) onPick(found[0].category.id);
    }
  };

  return (
    <div className="flex min-h-0 flex-col gap-3" onKeyDown={move}>
      <SearchField label={t('ui.add.searchCategory')} value={query} onChange={setQuery} autoFocus={autoFocus} />
      {all.length === 0 && <p className="type-body py-4 text-text2">{t('ui.add.noCategories')}</p>}
      <div ref={list}>
        {text ? (
          <div className="grid gap-1">
            {found.map(({ category, shop }) => option(category, [nameOf(category.parentId), shop && t('ui.add.usedAt', { shop })].filter(Boolean).join('・')))}
            {found.length === 0 && <p role="status" className="type-body py-4 text-text2">{t('ui.add.categoryNotFound')}</p>}
          </div>
        ) : (
          <div className="grid grid-cols-[minmax(6rem,2fr)_3fr] gap-3">
            <div className="grid content-start gap-1 border-e border-line pe-2">
              {parents.map((parent) => (
                <button
                  key={parent.id} type="button" aria-pressed={parent.id === parentId} onClick={() => setParentId(parent.id)}
                  className={cn('txf-parent', parent.id === parentId && 'bg-accent-soft font-bold text-accent-text')}
                >
                  {parent.name}
                </button>
              ))}
            </div>
            <div className="grid content-start gap-1">
              {children.filter((child) => child.parentId === parentId).map((child) => option(child))}
              {parentId && !children.some((child) => child.parentId === parentId) && <p className="type-sub py-3 text-text2">{t('ui.add.noChildren')}</p>}
            </div>
          </div>
        )}
      </div>
      <button type="button" className="txf-parent self-start text-text2" onClick={() => onPick('')}>{t('ui.add.noCategory')}</button>
    </div>
  );
}
