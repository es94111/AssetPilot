'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { SelectField } from '@/components/ui/Field';
import { useHideAmounts } from '@/lib/displayPreferences';
import { FIXED, type Mapping, type Row } from './mapping';
import { isMoney, type ModuleRule } from './modules';

/** 我們的每一欄，用檔案的哪一欄。欄名一樣的已經選好。 */
export function MappingFields({ module, headers, sample, mapping, locked, onChange }: {
  module: ModuleRule; headers: readonly string[]; sample: readonly Row[]; mapping: Mapping; locked: boolean; onChange: (next: Mapping) => void;
}) {
  const { t } = useT();
  const [hidden] = useHideAmounts();
  const example = (header: string) => sample.slice(0, 20).map((row) => row[header]?.trim()).find(Boolean);
  return (
    <fieldset disabled={locked} className="min-w-0 py-1">
      <p className="type-body pb-4 text-text2">{t('ui.transfer.map.hint')}</p>
      <div className="tr-fields">
        {module.fields.map((field) => {
          const value = mapping[field.key] ?? '';
          const shown = value && !value.startsWith(FIXED) ? example(value) : undefined;
          return (
            <SelectField key={field.key} label={field.names[0]} optional={!field.required} value={value} hint={shown ? t('ui.transfer.map.example', { text: hidden && isMoney(field.key) ? '•••••' : shown.slice(0, 40) }) : undefined} onChange={(event) => onChange({ ...mapping, [field.key]: event.target.value })}>
              <option value="">{t(field.required ? 'ui.transfer.map.pick' : 'ui.transfer.map.none')}</option>
              {headers.map((header) => <option key={header} value={header}>{/^#\d+$/.test(header) ? t('ui.reconcile.format.nth', { number: header.slice(1) }) : header}</option>)}
              {module.key === 'transactions' && field.key === 'type' && <>
                <option value={`${FIXED}支出`}>{t('ui.transfer.map.allExpense')}</option>
                <option value={`${FIXED}收入`}>{t('ui.transfer.map.allIncome')}</option>
              </>}
            </SelectField>
          );
        })}
      </div>
    </fieldset>
  );
}
