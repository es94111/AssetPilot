import { ChevronDown } from 'lucide-react';
import type { ComponentPropsWithoutRef, ReactNode } from 'react';

/** 展開才看得到的次要內容，例如進階設定。 */
export default function Disclosure({ title, hint, children, className = '', ...props }:
  Omit<ComponentPropsWithoutRef<'details'>, 'title'> & { title: ReactNode; hint?: ReactNode }) {
  return (
    <details {...props} className={`group/disclosure rounded-control border border-line bg-surface text-text ${className}`}>
      <summary className="flex min-h-11 cursor-pointer list-none items-center gap-3 rounded-control px-4 py-2.5 text-sm font-semibold transition-colors duration-[var(--m-toggle)] hover:bg-surface2 marker:content-none focus-visible:outline-2 focus-visible:outline-focus [&::-webkit-details-marker]:hidden">
        <span className="min-w-0 flex-1">{title}</span>
        {hint && <span className="text-end text-xs font-normal text-text2">{hint}</span>}
        <ChevronDown className="size-4 shrink-0 text-text2 transition-transform duration-[var(--m-expand)] group-open/disclosure:rotate-180" aria-hidden="true" />
      </summary>
      <div className="ui-disclosure-body border-t border-line px-4 py-3">{children}</div>
    </details>
  );
}
