'use client';

import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { cn } from '@/lib/utils';
import type { FormCategory } from './types';

/** 分類的圖示方格。一排五個，字放大時自動變成四個、三個。 */
export function CategoryTiles({ ids, categories, selected, onPick, label, scroll }: {
  ids: string[];
  categories: FormCategory[];
  selected: string;
  onPick: (id: string) => void;
  label: string;
  /** 矮螢幕：排成一列，左右滑。 */
  scroll?: boolean;
}) {
  const known = new Map(categories.map((category) => [category.id, category]));
  return (
    <div role="group" aria-label={label} className={cn('txf-tiles', scroll && 'txf-tiles-scroll')}>
      {ids.map((id) => {
        const category = known.get(id);
        if (!category) return null;
        const parent = category.parentId ? known.get(category.parentId)?.name : undefined;
        return (
          <button key={id} type="button" data-value={id} className="txf-tile" aria-pressed={id === selected} onClick={() => onPick(id)}>
            <CategoryIcon
              name={category.name} parent={parent} color={category.color} kind={category.type as 'expense' | 'income'}
              className="size-6 bg-transparent text-current [&>svg]:size-6"
            />
            <span>{category.name}</span>
          </button>
        );
      })}
    </div>
  );
}
