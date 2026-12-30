'use client';

import { useId, useLayoutEffect, useRef, type ReactNode } from 'react';
import { slideFrom } from '@/lib/motion';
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
  const group = useRef<HTMLDivElement>(null), last = useRef(value);
  // 選取的底畫在每一格自己的 ::before 上，平常不用量位置；換選項時才從上一格滑過來，和 App 相同。
  useLayoutEffect(() => {
    const cell = (wanted: T) => group.current?.children[options.findIndex((option) => option.value === wanted)];
    const before = cell(last.current), now = cell(value);
    last.current = value;
    if (before && now && before !== now) slideFrom(now, before.getBoundingClientRect(), '::before');
  // eslint-disable-next-line react-hooks/exhaustive-deps -- 只有換選項才滑，選項的文字改變時不用
  }, [value]);
  return (
    <div ref={group} role="radiogroup" aria-label={label} className={cn('isolate inline-flex max-w-full flex-wrap rounded-control bg-surface2 p-[3px]', className)}>
      {options.map((option) => (
        <label
          key={option.value}
          className="type-body relative flex min-h-10 grow cursor-pointer items-center justify-center rounded-[0.5625rem] px-4 py-1 text-center font-medium whitespace-nowrap text-text2 transition-colors duration-[var(--m-toggle)] after:absolute after:-inset-1 before:absolute before:inset-0 before:-z-10 before:rounded-[inherit] hover:text-text has-checked:font-bold has-checked:text-text has-checked:before:bg-raised has-checked:before:shadow-card has-disabled:cursor-not-allowed has-disabled:opacity-50 has-focus-visible:outline-2 has-focus-visible:outline-focus dark:has-checked:before:bg-line forced-colors:border-2 forced-colors:border-[Canvas] forced-colors:has-checked:border-[Highlight]"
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
