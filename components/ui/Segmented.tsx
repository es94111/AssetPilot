'use client';

import { useId, type ReactNode } from 'react';
import { cn } from '@/lib/utils';

export interface SegmentedProps<T extends string> {
  /** 這組選項在選什麼。畫面上看不到，會被報讀。 */
  label: string;
  value: T;
  onChange: (value: T) => void;
  options: readonly { value: T; label: ReactNode; disabled?: boolean }[];
  className?: string;
}

/** 二到四個互斥的選項，按了馬上生效，例如支出／收入／轉帳。換頁用 <Tabs>。 */
export function Segmented<T extends string>({ label, value, onChange, options, className }: SegmentedProps<T>) {
  const name = useId();
  return (
    <div role="radiogroup" aria-label={label} className={cn('inline-flex max-w-full flex-wrap rounded-control bg-surface2 p-[3px]', className)}>
      {options.map((option) => (
        <label
          key={option.value}
          className="type-body relative flex min-h-10 grow cursor-pointer items-center justify-center rounded-[0.5625rem] px-4 py-1 text-center font-medium whitespace-nowrap text-text2 transition-colors duration-[var(--m-toggle)] after:absolute after:-inset-1 hover:text-text has-checked:bg-raised has-checked:font-bold has-checked:text-text has-checked:shadow-card has-disabled:cursor-not-allowed has-disabled:opacity-50 has-focus-visible:outline-2 has-focus-visible:outline-focus dark:has-checked:bg-line forced-colors:border-2 forced-colors:border-[Canvas] forced-colors:has-checked:border-[Highlight]"
        >
          <input
            type="radio"
            data-ui=""
            className="sr-only"
            name={name}
            value={option.value}
            checked={option.value === value}
            disabled={option.disabled}
            onChange={() => onChange(option.value)}
          />
          {option.label}
        </label>
      ))}
    </div>
  );
}
