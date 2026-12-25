import type { ComponentType } from 'react';

/** 清單左邊的圖示方塊，大小和 <CategoryIcon> 相同，用中性色。 */
export function Glyph({ icon: Icon }: { icon: ComponentType<{ strokeWidth?: number; className?: string }> }) {
  return <span aria-hidden="true" className="grid size-10 shrink-0 place-items-center rounded-control bg-surface2 text-text2"><Icon strokeWidth={1.75} className="size-[1.375rem]" /></span>;
}
