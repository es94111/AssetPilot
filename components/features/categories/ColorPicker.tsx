'use client';

import { Check } from 'lucide-react';
import { useId, type CSSProperties } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import rules from '@/shared/design/categories.json';
import { AUTO, GREY, swatchOf, SWATCHES } from './model';
import './categories.css';

const OLD = new Set(rules.oldDefaults);
export const pickedSwatch = (color: string | null | undefined) => swatchOf(color, (hex) => OLD.has(hex));

/** 固定的幾種顏色，深色和淺色主題都看得清楚。自己調過的舊顏色會留著，直到選了別的。 */
export function ColorPicker({ value, onChange, auto = true, hint }: { value: string; onChange: (color: string) => void; auto?: boolean; hint?: string }) {
  const { t } = useT();
  const name = useId();
  const picked = pickedSwatch(value);
  const custom = picked === 'custom' || (picked === 'auto' && !auto);
  const options: { id: string; label: string; color: string; paint: string }[] = [
    ...(custom ? [{ id: 'custom', label: t('ui.categories.form.custom'), color: value, paint: value }] : []),
    ...SWATCHES.map((color, index) => ({ id: String(index), label: t(`ui.categories.form.color${index + 1}`), color, paint: `var(--cat${index + 1})` })),
    { id: 'grey', label: t('ui.categories.form.other'), color: GREY, paint: 'var(--cat-other)' },
  ];
  return (
    <fieldset className="min-w-0">
      <legend className="mb-1.5 text-sm leading-5 font-semibold text-text">{t('ui.categories.form.color')}</legend>
      {auto && (
        <label className="type-row flex min-h-12 cursor-pointer items-center gap-2.5">
          <input type="radio" name={name} checked={picked === 'auto'} onChange={() => onChange(AUTO)} className="size-5 shrink-0 accent-accent" />
          {t('ui.categories.form.auto')}
        </label>
      )}
      <div className="cat-swatches">
        {options.map((option) => (
          <label key={option.id} title={option.label} style={{ '--tone': option.paint } as CSSProperties}>
            <input type="radio" name={name} aria-label={option.label} checked={custom ? option.id === 'custom' : String(picked) === option.id} onChange={() => onChange(option.color)} />
            <span aria-hidden="true"><Check strokeWidth={2.5} /></span>
          </label>
        ))}
      </div>
      {hint && <p className="type-sub mt-1.5 text-text2">{hint}</p>}
    </fieldset>
  );
}
