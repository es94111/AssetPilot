import { X } from 'lucide-react';
import type { ReactNode } from 'react';
import { cn } from '@/lib/utils';

export interface ChipProps {
  children: ReactNode;
  selected?: boolean;
  /** 按一下選取，再按一下取消。 */
  onClick: () => void;
  icon?: ReactNode;
  disabled?: boolean;
  className?: string;
}

/** 可以多選的篩選條件，選取後出現 ✕。只能選一個時用 <Segmented>。 */
export function Chip({ children, selected = false, onClick, icon, disabled, className }: ChipProps) {
  return (
    <button
      type="button"
      aria-pressed={selected}
      disabled={disabled}
      onClick={onClick}
      className={cn(
        'relative inline-flex min-h-10 max-w-full items-center gap-1.5 rounded-control border px-3 py-1.5 text-sm leading-5 font-medium transition-colors duration-[var(--m-toggle)] after:absolute after:-inset-1 disabled:opacity-50',
        selected
          ? 'border-transparent forced-colors:border-2 forced-colors:border-[Highlight] bg-accent-soft text-accent-text hover:bg-[color-mix(in_srgb,var(--accent)_16%,var(--accent-soft))]'
          : 'border-line-strong bg-surface text-text2 hover:bg-surface2 hover:text-text',
        className,
      )}
    >
      {icon}
      <span className="min-w-0 [overflow-wrap:anywhere]">{children}</span>
      {selected && <X strokeWidth={2} aria-hidden="true" className="size-4 -me-1 shrink-0" />}
    </button>
  );
}
