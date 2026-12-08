'use client';

import { forwardRef, InputHTMLAttributes, useId } from 'react';

type InputProps = InputHTMLAttributes<HTMLInputElement> & {
  label?: string;
  error?: string;
};

const Input = forwardRef<HTMLInputElement, InputProps>(function Input({
  label,
  error,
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
      <input
        ref={ref}
        id={id}
        aria-describedby={describedByValue}
        aria-invalid={error ? true : ariaInvalid}
        className={`min-h-11 w-full px-3.5 py-2 border-[1.5px] rounded-[var(--radius-sm)] bg-[var(--surface)] text-[var(--text)] shadow-xs transition-colors duration-150 placeholder:text-[var(--text-muted)] focus:outline-none focus:ring-3 ${
          error
            ? 'border-[var(--danger)] focus:border-[var(--danger)] focus:ring-[color-mix(in_srgb,var(--danger)_18%,transparent)]'
            : 'border-[var(--border-strong)] focus:border-[var(--primary)] focus:ring-[var(--primary-soft)]'
        } ${className}`}
        {...rest}
      />
      {error && <span id={errorId} role="alert" className="block text-[var(--danger)] text-xs font-medium mt-1.5">{error}</span>}
    </div>
  );
});

export { Input };
export default Input;
