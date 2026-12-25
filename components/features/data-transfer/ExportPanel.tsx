'use client';

import { Download } from 'lucide-react';
import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Field, SelectField } from '@/components/ui/Field';
import { ApiResponseError } from '@/lib/clientApi';
import { useHideAmounts } from '@/lib/displayPreferences';
import { todayInUserTz } from '@/lib/userTime';
import { downloadFrom } from './download';
import { MODULES, type ModuleRule } from './importing/modules';
import { Note } from './Note';

/** 匯出成試算表：五種資料，可以選期間和格式。換帳本時選好的留著，只有上一本的結果不再顯示。 */
export function ExportPanel({ ledgerId }: { ledgerId: string }) {
  const { t } = useT();
  const { timezone } = useActiveLedger();
  const [hidden] = useHideAmounts();
  const [from, setFrom] = useState('');
  const [to, setTo] = useState('');
  const [format, setFormat] = useState<'csv' | 'xlsx'>('csv');
  const [busy, setBusy] = useState('');
  const [outcome, setOutcome] = useState<{ ledgerId: string; good: boolean; text: string } | null>(null);
  const backwards = !!from && !!to && from > to;

  async function save(module: ModuleRule) {
    if (busy || backwards) return;
    const params = new URLSearchParams();
    if (module.dated && from) params.set('dateFrom', from);
    if (module.dated && to) params.set('dateTo', to);
    if (format === 'xlsx') params.set('format', 'xlsx');
    const query = params.toString();
    const name = t(`features.dataTransfer.modules.${module.key}`);
    setBusy(module.key);
    setOutcome(null);
    try {
      const saved = await downloadFrom(module.exportUrl + (query ? `?${query}` : ''), { ledgerId, toFile: format === 'xlsx', name: `${module.key}-${todayInUserTz(timezone).replaceAll('-', '')}.${format}` });
      if (saved) setOutcome({ ledgerId, good: true, text: t('ui.transfer.export.done', { name }) });
    } catch (error) {
      setOutcome({ ledgerId, good: false, text: error instanceof ApiResponseError && error.status < 500 ? error.message : t('ui.transfer.export.failed', { name }) });
    } finally {
      setBusy('');
    }
  }

  const action = t(format === 'xlsx' ? 'features.dataTransfer.exportXlsx' : 'features.dataTransfer.exportCsv');
  return (
    <Card aria-labelledby="transfer-export" className="grid grid-cols-1 gap-5">
      <div>
        <h2 id="transfer-export" className="type-section">{t('ui.transfer.export.title')}</h2>
        <p className="type-body mt-1 text-text2">{t('ui.transfer.export.hint')}</p>
      </div>
      <Note tone={hidden ? 'warn' : 'info'}>{t(hidden ? 'ui.transfer.export.hiddenNow' : 'ui.transfer.export.real')}</Note>
      <div className="tr-fields">
        <Field label={t('features.dataTransfer.exportStartDate')} optional type="date" value={from} onChange={(event) => setFrom(event.target.value)} />
        <Field label={t('features.dataTransfer.exportEndDate')} optional type="date" value={to} error={backwards ? t('ui.transfer.export.backwards') : undefined} onChange={(event) => setTo(event.target.value)} />
        <SelectField label={t('features.dataTransfer.exportFormat')} value={format} onChange={(event) => setFormat(event.target.value === 'xlsx' ? 'xlsx' : 'csv')} options={[{ value: 'csv', label: t('features.dataTransfer.exportFormatCsv') }, { value: 'xlsx', label: t('features.dataTransfer.exportFormatXlsx') }]} />
      </div>
      <ul className="tr-list">
        {MODULES.map((module) => (
          <li key={module.key}>
            <div className="min-w-0 flex-1 basis-40">
              <p className="type-row">{t(`features.dataTransfer.modules.${module.key}`)}</p>
              <p className="type-sub text-text2">{module.dated ? (from || to ? t('ui.transfer.export.inRange') : t('ui.transfer.export.everything')) : t('ui.transfer.export.noRange')}</p>
            </div>
            <Button type="button" variant="outline" loading={busy === module.key} disabled={backwards || (!!busy && busy !== module.key)} aria-label={t('ui.transfer.export.actionOf', { action, name: t(`features.dataTransfer.modules.${module.key}`) })} onClick={() => void save(module)}><Download aria-hidden="true" strokeWidth={1.75} />{action}</Button>
          </li>
        ))}
      </ul>
      {outcome?.ledgerId === ledgerId && <Note tone={outcome.good ? 'good' : 'bad'} role={outcome.good ? 'status' : 'alert'}>{outcome.text}</Note>}
    </Card>
  );
}
