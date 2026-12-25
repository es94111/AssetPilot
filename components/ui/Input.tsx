'use client';

import { forwardRef, InputHTMLAttributes, useId } from 'react';
import { controlClass } from '@/components/ui/Field';
import { cn } from '@/lib/utils';

type InputProps = InputHTMLAttributes<HTMLInputElement> & {
  label?: string;
  error?: string;
};

/** 舊寫法，下方固定留白，給還沒改版的頁面。新的程式用 Field.tsx 的 <Field>。 */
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
      {label && <label htmlFor={id} className="mb-1.5 block text-sm font-semibold text-text">{label}</label>}
      <input
        ref={ref}
        id={id}
        data-ui=""
        aria-describedby={describedByValue}
        aria-invalid={error ? true : ariaInvalid}
        className={cn(controlClass, className)}
        {...rest}
      />
      {error && <span id={errorId} role="alert" className="mt-1.5 block text-xs font-medium text-danger">{error}</span>}
    </div>
  );
});

export { Input };
export default Input;
