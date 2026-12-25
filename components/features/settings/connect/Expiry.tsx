'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { Field, SelectField } from '@/components/ui/Field';

export interface Term { choice: string; date: string }

/** 選可以用多久。常用的直接選，需要特定日期時才填。 */
export function Expiry({ term, onChange, none, error, min, keep }: { term: Term; onChange: (term: Term) => void; none?: boolean; error?: string; min: string; keep?: string }) {
  const { t } = useT();
  return (
    <>
      <SelectField
        label={t('ui.api.period')} value={term.choice} onChange={(event) => onChange({ ...term, choice: event.target.value })}
        options={[...(keep ? [{ value: 'keep', label: keep }] : []), ...(none && keep !== t('ui.api.noExpiry') ? [{ value: 'none', label: t('ui.api.noExpiry') }] : []), { value: '30', label: t('ui.api.days30') }, { value: '90', label: t('ui.api.days90') }, { value: '365', label: t('ui.api.days365') }, { value: 'custom', label: t('ui.api.custom') }]}
      />
      {term.choice === 'custom' && <Field type="date" label={t('ui.api.until')} min={min} value={term.date} error={error} onChange={(event) => onChange({ ...term, date: event.target.value })} />}
    </>
  );
}
