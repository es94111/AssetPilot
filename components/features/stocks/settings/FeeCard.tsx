'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card, CardHeader } from '@/components/ui/Card';
import { Field } from '@/components/ui/Field';
import { Money } from '@/components/ui/Money';
import { Presence } from '@/components/ui/Presence';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError, getActiveLedgerId, notifyDataChanged } from '@/lib/clientApi';
import { PreviewLine } from '../shared/FormParts';
import { FormSheet } from '../shared/FormSheet';
import { ledgerApi } from '../shared/ledgerApi';
import type { FeeSettings } from '../shared/tradeMath';
import { useRecordSave } from '../shared/useRecordSave';
import { ALL_KEYS, asFees, EXAMPLE, FEE_KEYS, feeDraft, feeError, feeExample, FIELDS, readFees, shown, TAX_KEYS } from './fees';

const URL = '/api/stock-settings';

/** 例如成交 100,000 元：手續費 85，賣出再加交易稅 300。 */
function Example({ settings }: { settings: FeeSettings }) {
  const { t } = useT();
  const { fee, tax } = feeExample(settings);
  return (
    <p className="type-body rounded-control bg-surface2 px-4 py-3 text-text2 forced-colors:border" data-testid="fee-example">
      {t('ui.invest.set.example')} <Money value={EXAMPLE} /> {t('ui.invest.set.exampleFee')} <Money value={fee} className="font-semibold text-text" /> {t('ui.invest.set.exampleTax')} <Money value={tax} className="font-semibold text-text" /> {t('ui.invest.set.exampleEnd')}
    </p>
  );
}

/** 目前的手續費與稅率，按「修改」才打開表單。 */
export function FeeCard({ settings, canWrite }: { settings: FeeSettings; canWrite: boolean }) {
  const { t } = useT();
  const [editing, setEditing] = useState(false);
  const unit = useUnit();
  const line = (key: (typeof ALL_KEYS)[number]) => <PreviewLine key={key} label={t(`ui.invest.set.${key}`)}><span className="text-text">{key === 'feeDiscount' && settings[key] === 1 ? t('ui.invest.set.noDiscount') : `${shown(key, settings[key])} ${unit(key)}`}</span></PreviewLine>;
  return (
    <Card aria-labelledby="fees-title">
      <CardHeader id="fees-title" title={t('ui.invest.set.fees')} level={3} action={canWrite && <Button type="button" variant="ghost" className="-my-2 -me-2 px-3 text-accent-text hover:text-accent-text" onClick={() => setEditing(true)}>{t('ui.invest.set.change')}</Button>} />
      <dl className="grid gap-1.5">{FEE_KEYS.map(line)}</dl>
      <h4 className="type-row mt-4 mb-1.5 font-semibold">{t('ui.invest.set.taxes')}</h4>
      <dl className="mb-4 grid gap-1.5">{TAX_KEYS.map(line)}</dl>
      <Example settings={settings} />
      <Presence>{editing && canWrite && <FeeForm original={settings} onClose={() => setEditing(false)} />}</Presence>
    </Card>
  );
}

function useUnit() {
  const { t } = useT();
  return (key: keyof FeeSettings) => (FIELDS[key].unit === 'percent' ? '%' : t(FIELDS[key].unit === 'zhe' ? 'ui.invest.set.zhe' : 'ui.invest.set.yuan'));
}

function FeeForm({ original: latest, onClose }: { original: FeeSettings; onClose: () => void }) {
  const { t } = useT();
  const show = useToast();
  const unit = useUnit();
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const [original] = useState(latest); // 打開之後清單重讀，不能蓋掉正在改的內容
  const [draft, setDraft] = useState(() => feeDraft(original));
  const [tried, setTried] = useState(false);
  const { save, change } = useRecordSave();
  const settings = readFees(draft), first = feeDraft(original);

  function submit() {
    setTried(true);
    if (!settings) return;
    void change(async () => {
      const now = asFees(await api.get(URL));
      if (!now) throw new Error('unexpected response');
      if (ALL_KEYS.some((key) => now[key] !== original[key] && now[key] !== settings[key])) {
        notifyDataChanged('stocks');
        throw new ApiResponseError(409, t('ui.invest.set.changed'));
      }
      return api.put(URL, settings);
    }, () => { show(t('ui.invest.set.saved'), 'success'); onClose(); }, (reply) => {
      // 這支 API 回傳存好的設定，和送出的相同才算存好。
      const kept = asFees(reply);
      return kept !== null && ALL_KEYS.every((key) => kept[key] === settings[key]);
    });
  }
  const field = (key: (typeof ALL_KEYS)[number]) => {
    const error = feeError(key, draft[key]);
    return (
      <Field
        key={key} label={t(`ui.invest.set.${key}`)} inputMode="decimal" autoComplete="off" suffix={unit(key)} value={draft[key]}
        error={error && (tried || error !== 'number') ? t(`ui.invest.set.error.${error}`, { most: FIELDS[key].most.toLocaleString('zh-TW') }) : undefined}
        onChange={(event) => setDraft((old) => ({ ...old, [key]: event.target.value }))}
      />
    );
  };
  const grid = 'grid items-start gap-4 grid-cols-[repeat(auto-fit,minmax(min(9rem,100%),1fr))]';
  return (
    <FormSheet title={t('ui.invest.set.editFees')} description={t('ui.invest.set.editFeesHint')} save={save} dirty={ALL_KEYS.some((key) => draft[key] !== first[key])} saveLabel={t('ui.add.saveEdit')} onSubmit={submit} onClose={onClose}>
      <h3 className="type-section">{t('ui.invest.set.fees')}</h3>
      <div className={grid}>{FEE_KEYS.map(field)}</div>
      <h3 className="type-section mt-2">{t('ui.invest.set.taxes')}</h3>
      <div className={grid}>{TAX_KEYS.map(field)}</div>
      {settings && <Example settings={settings} />}
    </FormSheet>
  );
}
