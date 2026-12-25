'use client';

import type { CSSProperties } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Card } from '@/components/ui/Card';
import { CategoryIcon } from '@/components/ui/CategoryIcon';
import { Row } from '@/components/ui/Row';
import { categoryHref, columnsFor, usedBy, type Category, type Group, type UsedCategory } from './model';

/** 各種寬度最多排幾欄，由 categories.css 依寬度挑一個。 */
const MOST = [2, 3, 4, 5, 6];

/** 每個父分類一張卡，子分類縮在底下，和 App 相同。能修改的人點了打開表單，只能看的人點了去看交易。 */
export function CategoryList({ groups, all, today, canWrite, onOpen }: {
  groups: readonly Group[]; all: readonly UsedCategory[]; today: string; canWrite: boolean; onOpen: (category: Category) => void;
}) {
  const { t } = useT();
  const row = (category: Category, parent?: Category) => (
    <Row
      icon={<CategoryIcon name={category.name} parent={parent?.name} color={category.color} kind={category.type} size={parent ? 'sm' : 'md'} />}
      title={category.name}
      amount={<span className="type-body text-text2 tabular-nums">{t('ui.categories.count', { count: usedBy(all, category.id).year.toLocaleString() })}</span>}
      {...(canWrite ? { onClick: () => onOpen(category) } : { href: categoryHref(category.id, today) })}
    />
  );
  return (
    <section aria-labelledby="categories-head" className="cat-section">
      <div className="flex flex-wrap items-baseline justify-between gap-x-3 px-1 pb-2">
        <h2 id="categories-head" className="type-section">{t(groups[0]?.parent.type === 'income' ? 'ui.categories.headIncome' : 'ui.categories.headExpense')}</h2>
        <span className="type-sub text-text2">{t('ui.categories.countHead')}</span>
      </div>
      <ul className="cat-list" data-categories="" style={Object.fromEntries(MOST.map((most) => [`--cols-${most}`, columnsFor(groups, most)])) as CSSProperties}>
        {groups.map(({ parent, children }) => (
          <li key={parent.id}>
            <Card padded={false}>
              {row(parent)}
              {children.length > 0 && <ul className="cat-children">{children.map((child) => <li key={child.id}>{row(child, parent)}</li>)}</ul>}
            </Card>
          </li>
        ))}
      </ul>
    </section>
  );
}
