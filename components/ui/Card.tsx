import { ChevronRight } from 'lucide-react';
import Link from 'next/link';
import type { ComponentPropsWithoutRef, ReactNode } from 'react';
import { cn } from '@/lib/utils';

export interface CardProps extends ComponentPropsWithoutRef<'section'> {
  /** 內容是一般文字或圖表時留內距；放 <Row> 清單時設 false，讓整列都能按。 */
  padded?: boolean;
}

/** 一組相關內容的底。卡片裡不要再放卡片，要分段用標題或 <Row> 的分隔線。 */
export function Card({ padded = true, className, ...props }: CardProps) {
  return (
    <section
      className={cn(
        'min-w-0 rounded-card bg-surface text-text shadow-card dark:border dark:border-line forced-colors:border',
        padded ? 'p-4 tablet:p-5' : 'overflow-clip',
        className,
      )}
      {...props}
    />
  );
}

export interface CardHeaderProps {
  title: ReactNode;
  /** 右邊的連結，文字寫目的頁的名稱，例如「交易」，不要寫「查看全部」。 */
  link?: { href: string; label: string };
  /** 右邊不是連結時用，例如一顆小按鈕。和 link 擇一。 */
  action?: ReactNode;
  /** 標題層級，預設 h2。 */
  level?: 2 | 3;
  id?: string;
  className?: string;
}

/** 卡片的標題列。右邊最多一個連結或一個動作。放在 padded={false} 的卡片裡時加 className="px-4 pt-4"。 */
export function CardHeader({ title, link, action, level = 2, id, className }: CardHeaderProps) {
  const Heading = level === 2 ? 'h2' : 'h3';
  return (
    <div className={cn('flex min-h-6 flex-wrap items-center justify-between gap-x-3 pb-3', className)}>
      <Heading id={id} className="type-section min-w-0 flex-1 basis-[5.5em]">{title}</Heading>
      {link ? (
        // 上下多出來的內距讓手指好按，負的外距讓標題列維持原本的高度。
        <Link
          href={link.href}
          className="type-body -my-3 -me-1 ms-auto inline-flex min-h-12 shrink-0 items-center gap-0.5 rounded-tag px-1 font-medium text-accent-text hover:underline hover:underline-offset-4"
        >
          {link.label}
          <ChevronRight aria-hidden="true" className="size-4" />
        </Link>
      ) : action}
    </div>
  );
}
