'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Field, SelectField, TextareaField } from '@/components/ui/Field';
import { useToast } from '@/components/ui/Toast';
import { getActiveLedgerId } from '@/lib/clientApi';
import { isValidStockSymbol, normalizeStockSymbol } from '@/lib/stockMarket';
import { FormSheet } from './FormSheet';
import { ledgerApi } from './ledgerApi';
import type { Holding, StockType } from './model';
import { EMPTY_STOCK, ensureStock, StockFields, useStockTypes } from './StockFields';
import { useRecordSave } from './useRecordSave';

/** 只加入一檔股票，還沒有買賣紀錄。同一檔不會重複加入。 */
export function AddStockForm({ onClose, onSaved }: { onClose: () => void; onSaved: (id: string) => void }) {
  const { t } = useT();
  const show = useToast();
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const [stock, setStock] = useState(EMPTY_STOCK);
  const [note, setNote] = useState('');
  const [tried, setTried] = useState(false);
  const { save, change } = useRecordSave();
  const bad = !isValidStockSymbol(normalizeStockSymbol(stock.symbol, stock.market), stock.market);

  function submit() {
    setTried(true);
    if (bad) return;
    let result = { id: '', existed: false };
    void change(async () => { result = await ensureStock(api, stock, note.trim()); return result; }, () => {
      const name = stock.name.trim() || stock.symbol;
      show(t(result.existed ? 'ui.invest.form.alreadyAdded' : 'ui.invest.form.added', { name }), result.existed ? 'info' : 'success');
      onClose();
      onSaved(result.id);
    }, () => result.id !== '');
  }

  return (
    <FormSheet title={t('ui.invest.addStock')} description={t('ui.invest.addStockHint')} save={save} dirty={stock !== EMPTY_STOCK || note !== ''} onSubmit={submit} onClose={onClose}>
      <StockFields value={stock} error={tried && bad ? t('ui.invest.form.error.symbol') : undefined} onChange={(patch) => setStock((old) => ({ ...old, ...patch }))} />
      <TextareaField label={t('ui.invest.form.note')} optional rows={2} value={note} onChange={(event) => setNote(event.target.value)} />
    </FormSheet>
  );
}

/** 改名稱與類型。代號與市場不能改，要改就刪掉重加。 */
export function EditStockForm({ stock, onClose }: { stock: Holding; onClose: () => void }) {
  const { t } = useT();
  const show = useToast();
  const types = useStockTypes();
  const [api] = useState(() => ledgerApi(getActiveLedgerId()));
  const [name, setName] = useState(stock.name);
  const [type, setType] = useState<StockType>(stock.stockType);
  const [tried, setTried] = useState(false);
  const { save, change } = useRecordSave();

  function submit() {
    setTried(true);
    if (!name.trim()) return;
    void change(() => api.put(`/api/stocks/${stock.id}`, { name: name.trim(), stockType: type }), () => {
      show(t('ui.invest.form.edited', { name: name.trim() }), 'success');
      onClose();
    });
  }

  return (
    <FormSheet title={t('ui.invest.rename')} description={stock.symbol} save={save} saveLabel={t('ui.add.saveEdit')} dirty={name !== stock.name || type !== stock.stockType} onSubmit={submit} onClose={onClose}>
      <Field label={t('ui.invest.form.name')} value={name} error={tried && !name.trim() ? t('ui.invest.form.error.name') : undefined} onChange={(event) => setName(event.target.value)} />
      <SelectField label={t('ui.invest.form.type')} value={type} options={types} hint={type !== stock.stockType ? t('ui.invest.form.typeHint') : undefined} onChange={(event) => setType(event.target.value as StockType)} />
    </FormSheet>
  );
}
