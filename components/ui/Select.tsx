'use client';

import { forwardRef, SelectHTMLAttributes, useId } from 'react';

type Option = { label: string; value: string | number } | string;

type SelectProps = SelectHTMLAttributes<HTMLSelectElement> & {
  label?: string;
  error?: string;
  options: Option[];
};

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
      {label && <label htmlFor={id} className="block text-sm font-semibold text-[var(--text)] mb-1.5">{label}</label>}
      <select
        ref={ref}
        id={id}
        aria-describedby={describedByValue}
        aria-invalid={error ? true : ariaInvalid}
        className={`min-h-11 w-full px-3.5 py-2 border-[1.5px] rounded-[var(--radius-sm)] shadow-xs bg-[var(--surface)] text-[var(--text)] dark:[color-scheme:dark] transition-colors duration-150 focus:outline-none focus:ring-3 ${
          error
            ? 'border-[var(--danger)] focus:border-[var(--danger)] focus:ring-[color-mix(in_srgb,var(--danger)_18%,transparent)]'
            : 'border-[var(--border-strong)] focus:border-[var(--primary)] focus:ring-[var(--primary-soft)]'
        } ${className}`}
        {...rest}
      >
        {options.map(opt =>
          typeof opt === 'string'
            ? <option key={opt} value={opt}>{opt}</option>
            : <option key={opt.value} value={opt.value}>{opt.label}</option>
        )}
      </select>
      {error && <span id={errorId} role="alert" className="block text-[var(--danger)] text-xs font-medium mt-1.5">{error}</span>}
    </div>
  );
});

export { Select };
export default Select;
