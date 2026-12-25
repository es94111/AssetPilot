import Link from 'next/link';
import type { ReactNode } from 'react';
import { cn } from '@/lib/utils';

export interface RowProps {
  /** 左邊的圖示，通常是 <CategoryIcon>。 */
  icon?: ReactNode;
  /** 主行。太長會換行，不會被切掉。 */
  title: ReactNode;
  /** 第二行：帳戶、備註、日期。 */
  detail?: ReactNode;
  /** 右邊的金額，放 <Money>。 */
  amount?: ReactNode;
  /** 金額下面的小字，例如原幣金額。 */
  amountDetail?: ReactNode;
  /** 金額右邊的控制項，例如 <Switch> 或 <IconButton>。整列可按時，不要放會按的東西。 */
  trailing?: ReactNode;
  /** 給 href 或 onClick，整列就能按。 */
  href?: string;
  onClick?: () => void;
  /** 目前選取的那一列。 */
  selected?: boolean;
  className?: string;
}

/**
 * 清單的一列：交易、帳戶、固定收支、設定都用它。手機至少 64、電腦至少 52 高。
 * 列與列之間會自動出現內縮的細線。放在 <Card padded={false}> 裡，或 <ul><li> 裡。
 */
export function Row({
  icon, title, detail, amount, amountDetail, trailing, href, onClick, selected, className,
}: RowProps) {
  const content = (
    <>
      {icon}
      {/* 名稱和金額放不下同一行時（例如字級放大），金額換到下一行靠右。 */}
      <span className="flex min-w-0 flex-1 flex-wrap items-center justify-end gap-x-3">
        <span className="min-w-0 grow basis-[6.5rem] text-start [overflow-wrap:anywhere]">
          <span className="type-row block">{title}</span>
          {detail && <span className="type-sub block text-text2">{detail}</span>}
        </span>
        {amount !== undefined && (
          <span className="max-w-full shrink-0 text-end">
            <span className="type-amount-row block">{amount}</span>
            {amountDetail && <span className="type-sub block text-text2">{amountDetail}</span>}
          </span>
        )}
      </span>
      {trailing}
    </>
  );
  const interactive = Boolean(href || onClick);
  const shared = {
    'data-icon': icon ? '' : undefined,
    className: cn(
      'ui-row flex min-h-row-phone w-full items-center gap-3 px-4 py-2 text-start text-text desktop:min-h-row-desktop',
      interactive && 'transition-colors duration-[var(--m-press)] hover:bg-surface2/60 focus-visible:-outline-offset-2 active:bg-surface2',
      selected && 'bg-accent-soft hover:bg-accent-soft',
      className,
    ),
  };
  if (href) return <Link href={href} aria-current={selected || undefined} {...shared}>{content}</Link>;
  if (onClick) return <button type="button" aria-pressed={selected} onClick={onClick} {...shared}>{content}</button>;
  return <div {...shared}>{content}</div>;
}
