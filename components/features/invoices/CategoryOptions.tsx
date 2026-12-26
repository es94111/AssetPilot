import { groupCategories, type Category } from '../transactions/list/model';

/** 分類的選項，依父分類分組。交易只能記在子分類；發票的品項可以放在父分類（parents），沒有子分類的父分類自己一個選項。 */
export function CategoryOptions({ categories, empty, value, type = 'expense', parents }: { categories: Category[]; empty: string; value: string; type?: 'expense' | 'income'; parents?: boolean }) {
  const known = categories.some((category) => category.id === value);
  return (
    <>
      <option value="">{empty}</option>
      {groupCategories(categories, type).map(({ parent, children }) => (children.length ? (
        <optgroup key={parent.id} label={parent.name}>
          {value === parent.id && <option value={parent.id}>{parent.name}</option>}
          {children.map((child) => <option key={child.id} value={child.id}>{child.name}</option>)}
        </optgroup>
      ) : (parents || value === parent.id) && <option key={parent.id} value={parent.id}>{parent.name}</option>))}
      {value && !known && categories.length > 0 && <option value={value}>{value}</option>}
    </>
  );
}
