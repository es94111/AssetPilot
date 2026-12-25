import { Banknote, ChartLine, CircleEllipsis, CreditCard, Landmark, Smartphone } from 'lucide-react';
import type { CSSProperties } from 'react';
import { categoryColor } from '@/lib/categoryStyle';
import type { AccountKindIcon } from '@/lib/generated/accountKinds';
import { kindOf, type Account } from './model';

const ICONS: Record<AccountKindIcon, typeof Landmark> = {
  'landmark': Landmark, 'banknote': Banknote, 'smartphone': Smartphone, 'credit-card': CreditCard, 'chart-line': ChartLine, 'circle-ellipsis': CircleEllipsis,
};

/** 帳戶類型的圖示方塊，和分類的圖示同樣大小。旁邊一定要有文字，圖示本身不會被報讀。 */
export function AccountIcon({ category }: Pick<Account, 'category'>) {
  const { icon, tone } = kindOf(category), Icon = ICONS[icon];
  return (
    <span aria-hidden="true" style={{ '--tone': categoryColor(tone) } as CSSProperties} className="grid size-10 shrink-0 place-items-center rounded-control bg-[color-mix(in_srgb,var(--tone)_14%,var(--surface))] text-[var(--tone)]">
      <Icon strokeWidth={1.75} className="size-[1.375rem]" />
    </span>
  );
}
