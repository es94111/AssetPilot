import { CircleAlert, CircleCheck, Info, TriangleAlert } from 'lucide-react';
import type { ReactNode } from 'react';
import { cn } from '@/lib/utils';

const TONES = {
  info: ['bg-surface2 text-text', Info, 'text-text2'],
  good: ['bg-surface2 text-text', CircleCheck, 'text-income'],
  warn: ['bg-warn-soft text-text', TriangleAlert, 'text-warn'],
  bad: ['bg-danger-soft text-text', CircleAlert, 'text-danger'],
} as const;

/** 畫面裡的一段說明或結果。warn 是要先知道的事，bad 是沒有成功。出現時要馬上報讀的由呼叫端給 role。 */
export function Note({ tone = 'info', title, children, action, role, className }: {
  tone?: keyof typeof TONES; title?: ReactNode; children?: ReactNode; action?: ReactNode; role?: 'status' | 'alert'; className?: string;
}) {
  const [box, Icon, color] = TONES[tone];
  return (
    <div role={role} className={cn('type-body flex gap-3 rounded-control px-3.5 py-3 forced-colors:border', box, className)}>
      <Icon aria-hidden="true" strokeWidth={1.75} className={cn('mt-px size-5 shrink-0', color)} />
      <div className="min-w-0 flex-1 [overflow-wrap:anywhere]">
        {title && <p className="font-semibold">{title}</p>}
        {children && <div className={title ? 'mt-0.5 text-text2' : undefined}>{children}</div>}
        {action && <div className="mt-2 flex flex-wrap gap-2">{action}</div>}
      </div>
    </div>
  );
}
