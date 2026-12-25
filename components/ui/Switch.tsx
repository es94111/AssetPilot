'use client';

import { useId, type ReactNode } from 'react';
import { cn } from '@/lib/utils';

export interface SwitchProps {
  label: ReactNode;
  hint?: ReactNode;
  checked: boolean;
  onChange: (checked: boolean) => void;
  disabled?: boolean;
  className?: string;
}

/** 開關，按了馬上生效，整列都能按。要按「儲存」才生效的用勾選框。 */
export function Switch({ label, hint, checked, onChange, disabled, className }: SwitchProps) {
  const id = useId();
  return (
    <label
      className={cn(
        'flex min-h-12 cursor-pointer items-center justify-between gap-4 py-2 text-text has-disabled:cursor-not-allowed has-disabled:opacity-50',
        className,
      )}
    >
      <span className="min-w-0">
        <span id={id} className="type-row block">{label}</span>
        {hint && <span id={`${id}-hint`} className="type-sub block text-text2">{hint}</span>}
      </span>
      <input
        type="checkbox"
        role="switch"
        data-ui=""
        aria-labelledby={id}
        aria-describedby={hint ? `${id}-hint` : undefined}
        checked={checked}
        disabled={disabled}
        onChange={(event) => onChange(event.target.checked)}
        className="relative h-7 w-12 shrink-0 cursor-[inherit] appearance-none rounded-pill border-2 border-line-strong bg-surface transition-colors duration-[var(--m-toggle)] before:absolute before:inset-y-0 before:start-[3px] before:my-auto before:size-[1.125rem] before:rounded-pill before:bg-line-strong before:transition-[translate,background-color] before:duration-[var(--m-toggle)] checked:border-accent checked:bg-accent checked:before:translate-x-5 checked:before:bg-on-accent forced-colors:before:bg-[ButtonText] forced-colors:checked:border-[Highlight] forced-colors:checked:bg-[Highlight] forced-colors:checked:before:bg-[HighlightText]"
      />
    </label>
  );
}
