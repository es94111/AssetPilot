import type { ReactNode } from 'react';
import { KawaiiEmptyState } from '@/components/icons/KawaiiIcons';
import { cn } from '@/lib/utils';

export interface EmptyStateProps {
  /** 說明現在沒有什麼，例如「這個月還沒有交易」。 */
  title: ReactNode;
  /** 有了之後會看到什麼，或怎麼開始。 */
  hint?: ReactNode;
  /** 一顆按鈕，直接做下一步。 */
  action?: ReactNode;
  character?: 'cat' | 'bento' | 'pilot';
  /** 卡片裡的一小塊沒資料時，不放角色。 */
  compact?: boolean;
  className?: string;
}

/** 還沒有資料的畫面。載入失敗用 <ErrorState>；篩選後沒有結果時，action 放「清除篩選」。 */
export function EmptyState({ title, hint, action, character = 'cat', compact = false, className }: EmptyStateProps) {
  return (
    <div className={cn('flex flex-col items-center px-6 text-center', compact ? 'py-6' : 'py-8', className)}>
      {!compact && <KawaiiEmptyState variant={character} size={120} aria-hidden="true" className="mb-4" />}
      <p className={cn('text-balance', compact ? 'type-row' : 'type-section')}>{title}</p>
      {hint && <p className="type-body mt-1 max-w-[26rem] text-pretty text-text2">{hint}</p>}
      {action && <div className="mt-4 flex flex-wrap justify-center gap-2">{action}</div>}
    </div>
  );
}
