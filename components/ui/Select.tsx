'use client';

import { forwardRef, SelectHTMLAttributes, useId } from 'react';
import { controlClass } from '@/components/ui/Field';
import { cn } from '@/lib/utils';

type Option = { label: string; value: string | number } | string;

type SelectProps = SelectHTMLAttributes<HTMLSelectElement> & {
  label?: string;
  error?: string;
  options: Option[];
};

/** 舊寫法，下方固定留白，給還沒改版的頁面。新的程式用 Field.tsx 的 <SelectField>。 */
const Select = forwardRef<HTMLSelectElement, SelectProps>(function Select({
  label,
  error,
  options = [],
  className = '',
  id: providedId,
  'aria-describedby': describedBy,
  'aria-invalid': ariaInvalid,
  ...rest
}, ref) {
  const generatedId = useId();
  const id = providedId || generatedId;
  const errorId = `${id}-error`;
  const describedByValue = [describedBy, error ? errorId : ''].filter(Boolean).join(' ') || undefined;

  return (
    <div className="mb-4">
      {label && <label htmlFor={id} className="mb-1.5 block text-sm font-semibold text-text">{label}</label>}
      <select
        ref={ref}
        id={id}
        data-ui=""
        aria-describedby={describedByValue}
        aria-invalid={error ? true : ariaInvalid}
        className={cn(controlClass, className)}
        {...rest}
      >
        {options.map(opt =>
          typeof opt === 'string'
            ? <option key={opt} value={opt}>{opt}</option>
            : <option key={opt.value} value={opt.value}>{opt.label}</option>
        )}
      </select>
      {error && <span id={errorId} role="alert" className="mt-1.5 block text-xs font-medium text-danger">{error}</span>}
    </div>
  );
});

export { Select };
export default Select;
