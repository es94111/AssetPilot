'use client';

import { CircleAlert } from 'lucide-react';
import type { ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import type { LoginProblem } from '@/lib/loginProblem';
import { cn } from '@/lib/utils';

/** 沒有成功：先說原因，再說下一步。底色不透明，放在天空上也讀得清楚。 */
export function ProblemNote({ title, hint, children, className }: { title: ReactNode; hint: ReactNode; children?: ReactNode; className?: string }) {
  return (
    <div className={cn('entry-paper flex gap-2.5 rounded-control border border-danger bg-danger-soft px-3.5 py-3 text-start text-text', className)}>
      <CircleAlert aria-hidden="true" className="mt-0.5 size-5 shrink-0 text-danger" />
      <div className="min-w-0 flex-1">
        <div role="alert">
          <p className="type-row font-semibold">{title}</p>
          <p className="type-body mt-0.5 text-pretty text-text2">{hint}</p>
        </div>
        {children && <div className="mt-2.5 flex flex-wrap gap-2">{children}</div>}
      </div>
    </div>
  );
}

export function LoginProblemNote({ problem, hint, className }: { problem: LoginProblem; /** 取代預設的下一步。 */ hint?: ReactNode; className?: string }) {
  const { t } = useT();
  return <ProblemNote className={className} title={problem.title ?? t(`ui.entry.problem.${problem.name}.title`)} hint={hint ?? t(`ui.entry.problem.${problem.name}.hint`)} />;
}
