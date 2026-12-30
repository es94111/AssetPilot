'use client';

import { CircleAlert, ChevronDown, Search, X } from 'lucide-react';
import {
  useId, useRef, type ComponentPropsWithoutRef, type ReactNode, type Ref, type TextareaHTMLAttributes,
} from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { cn } from '@/lib/utils';

/** 輸入框的外觀。自己做的控制項也套這個，邊線與高度才會一致。 */
export const controlClass =
  'min-h-12 w-full min-w-0 rounded-control border border-line-strong bg-surface px-3.5 py-2.5 text-base leading-6 text-text transition-colors duration-[var(--m-toggle)] placeholder:text-text3 hover:border-text2 focus:border-accent-text focus:outline-2 focus:-outline-offset-1 focus:outline-focus disabled:cursor-not-allowed disabled:bg-surface2 disabled:text-text3 aria-invalid:border-danger tablet:min-h-11 tablet:py-2 dark:[color-scheme:dark]';

export interface FieldFrameProps {
  /** 一直看得到，不要用 placeholder 代替。 */
  label: ReactNode;
  /** 輸入前就需要知道的說明。 */
  hint?: ReactNode;
  /** 哪裡不對、怎麼改。出現時會報讀。 */
  error?: ReactNode;
  /** 大部分欄位都必填時，只在選填的標「選填」。 */
  optional?: boolean;
  className?: string;
}

interface ControlProps {
  id: string;
  'aria-describedby': string | undefined;
  'aria-invalid': true | undefined;
}

/** 標籤、說明、錯誤的排法。<Field> 和 <SelectField> 不夠用時，才直接包自己的控制項。 */
export function FieldFrame({
  id: givenId, label, hint, error, optional, className, describedBy, children,
}: FieldFrameProps & { id?: string; describedBy?: string; children: (control: ControlProps) => ReactNode }) {
  const { t } = useT();
  const generated = useId();
  const id = givenId ?? generated;
  const hintId = `${id}-hint`;
  const errorId = `${id}-error`;
  return (
    <div className={cn('min-w-0', className)}>
      <label htmlFor={id} className="mb-1.5 flex items-baseline justify-between gap-2 text-sm leading-5 font-semibold text-text">
        <span>{label}</span>
        {optional && <span className="type-sub shrink-0 text-text2">{t('ui.core.optional')}</span>}
      </label>
      {children({
        id,
        'aria-describedby': [describedBy, hint && hintId, error && errorId].filter(Boolean).join(' ') || undefined,
        'aria-invalid': error ? true : undefined,
      })}
      {hint && <p id={hintId} className="type-sub mt-1.5 text-text2">{hint}</p>}
      {error && (
        <p id={errorId} role="alert" className="ui-field-error type-sub mt-1.5 flex gap-1.5 font-medium text-danger">
          <CircleAlert aria-hidden="true" className="size-4 mt-px shrink-0" />
          <span>{error}</span>
        </p>
      )}
    </div>
  );
}

type InputAttributes = Omit<ComponentPropsWithoutRef<'input'>, 'className' | 'prefix'>;

export interface FieldProps extends InputAttributes, FieldFrameProps {
  ref?: Ref<HTMLInputElement>;
  /** 輸入框裡右側的單位，例如「%」「股」。 */
  suffix?: string;
  inputClassName?: string;
}

/** 單行輸入。金額請加 inputMode="decimal"。 */
export function Field({
  label, hint, error, optional, className, id, suffix, inputClassName, ref, 'aria-describedby': describedBy, ...input
}: FieldProps) {
  return (
    <FieldFrame {...{ label, hint, error, optional, className, id, describedBy }}>
      {(control) => (
        <span className="relative block">
          <input
            ref={ref}
            data-ui=""
            {...input}
            {...control}
            className={cn(controlClass, input.inputMode === 'decimal' && 'tabular-nums', suffix && 'pe-12', inputClassName)}
          />
          {suffix && (
            <span aria-hidden="true" className="pointer-events-none absolute inset-y-0 end-3.5 flex items-center text-sm text-text2">{suffix}</span>
          )}
        </span>
      )}
    </FieldFrame>
  );
}

export interface TextareaFieldProps extends Omit<TextareaHTMLAttributes<HTMLTextAreaElement>, 'className'>, FieldFrameProps {
  ref?: Ref<HTMLTextAreaElement>;
}

/** 多行文字，例如備註。 */
export function TextareaField({
  label, hint, error, optional, className, id, ref, rows = 3, 'aria-describedby': describedBy, ...textarea
}: TextareaFieldProps) {
  return (
    <FieldFrame {...{ label, hint, error, optional, className, id, describedBy }}>
      {(control) => <textarea ref={ref} data-ui="" rows={rows} {...textarea} {...control} className={cn(controlClass, 'block resize-y')} />}
    </FieldFrame>
  );
}

export type SelectOption = { label: string; value: string | number; disabled?: boolean } | string;

export interface SelectFieldProps extends Omit<ComponentPropsWithoutRef<'select'>, 'className'>, FieldFrameProps {
  ref?: Ref<HTMLSelectElement>;
  options?: readonly SelectOption[];
}

/** 下拉選單，用系統原生的選單。選項要分組時，children 直接放 <optgroup>。 */
export function SelectField({
  label, hint, error, optional, className, id, ref, options, children, 'aria-describedby': describedBy, ...select
}: SelectFieldProps) {
  return (
    <FieldFrame {...{ label, hint, error, optional, className, id, describedBy }}>
      {(control) => (
        <span className="relative block">
          <select ref={ref} data-ui="" {...select} {...control} className={cn(controlClass, 'cursor-pointer appearance-none pe-10')}>
            {options?.map((option) => {
              const { value, label: text, disabled } = typeof option === 'string'
                ? { value: option, label: option, disabled: undefined }
                : { disabled: undefined, ...option };
              return <option key={value} value={value} disabled={disabled}>{text}</option>;
            })}
            {children}
          </select>
          <ChevronDown aria-hidden="true" className="size-[1.125rem] pointer-events-none absolute inset-y-0 end-3 my-auto text-text2" />
        </span>
      )}
    </FieldFrame>
  );
}

export interface SearchFieldProps extends Omit<InputAttributes, 'type' | 'value' | 'onChange' | 'size'> {
  /** 搜尋什麼，例如「搜尋交易」。同時是報讀名稱與提示字。 */
  label: string;
  value: string;
  onChange: (value: string) => void;
  className?: string;
}

/** 搜尋框。放大鏡代替標籤，有字時出現清除按鈕，Esc 也會清除。 */
export function SearchField({ label, value, onChange, className, onKeyDown, ...input }: SearchFieldProps) {
  const { t } = useT();
  const box = useRef<HTMLInputElement>(null);
  return (
    <span className={cn('relative block min-w-0', className)}>
      <Search aria-hidden="true" className="size-[1.125rem] pointer-events-none absolute inset-y-0 start-3.5 my-auto text-text2" />
      <input
        placeholder={label}
        {...input}
        ref={box}
        data-ui=""
        type="search"
        enterKeyHint="search"
        aria-label={label}
        value={value}
        onChange={(event) => onChange(event.target.value)}
        onKeyDown={(event) => {
          if (event.key === 'Escape' && value) {
            event.preventDefault();
            event.stopPropagation();
            onChange('');
          }
          onKeyDown?.(event);
        }}
        className={cn(controlClass, 'ps-10 [&::-webkit-search-cancel-button]:hidden', value && 'pe-12')}
      />
      {value && (
        <button
          type="button"
          aria-label={t('ui.core.clearSearch')}
          onClick={() => {
            onChange('');
            box.current?.focus();
          }}
          className="absolute inset-y-0 end-0 grid w-12 place-items-center rounded-control text-text2 hover:text-text focus-visible:-outline-offset-2"
        >
          <X aria-hidden="true" className="size-[1.125rem]" />
        </button>
      )}
    </span>
  );
}
