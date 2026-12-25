'use client';

import { useId } from 'react';
import { CircleAlert } from 'lucide-react';

/** 一組勾選框，按「存好」才生效。 */
export function Checks<T extends string>({ label, options, selected, onToggle, error }: { label: string; options: readonly { value: T; label: string }[]; selected: readonly T[]; onToggle: (value: T) => void; error?: string }) {
  const id = useId();
  return (
    <fieldset className="min-w-0" aria-describedby={error ? id : undefined}>
      <legend className="text-sm leading-5 font-semibold">{label}</legend>
      {options.map((option) => (
        <label key={option.value} className="type-body flex min-h-12 cursor-pointer items-center gap-2.5 tablet:min-h-11">
          <input type="checkbox" checked={selected.includes(option.value)} onChange={() => onToggle(option.value)} className="size-5 shrink-0 accent-accent" />{option.label}
        </label>
      ))}
      {error && <p id={id} role="alert" className="type-sub mt-1 flex gap-1.5 font-medium text-danger"><CircleAlert aria-hidden="true" className="mt-px size-4 shrink-0" />{error}</p>}
    </fieldset>
  );
}
