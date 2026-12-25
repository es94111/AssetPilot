'use client';

import type { ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { cn } from '@/lib/utils';

/** 一塊灰底，大小用 className 給，和真正的內容一樣大。300 毫秒後才出現。 */
export function Skeleton({ className }: { className?: string }) {
  return <div aria-hidden="true" className={cn('ui-skeleton', className)} />;
}

/** 包住一組 <Skeleton>，讓報讀軟體知道正在載入。 */
export function Loading({ children, className }: { children: ReactNode; className?: string }) {
  const { t } = useT();
  return (
    <div aria-busy="true" className={className}>
      <span className="sr-only" role="status">{t('common.loading')}</span>
      {children}
    </div>
  );
}

/** <Row> 清單的載入畫面，高度和真的清單相同，載完不會跳動。 */
export function SkeletonRows({ count = 5 }: { count?: number }) {
  return (
    <Loading>
      {Array.from({ length: count }, (_, index) => (
        <div key={index} className="flex min-h-row-phone items-center gap-3 px-4 desktop:min-h-row-desktop">
          <Skeleton className="size-10 shrink-0 rounded-control" />
          <Skeleton className={index % 2 ? 'w-24' : 'w-32'} />
          <Skeleton className="ms-auto w-16" />
        </div>
      ))}
    </Loading>
  );
}
