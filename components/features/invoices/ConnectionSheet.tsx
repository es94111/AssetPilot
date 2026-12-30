'use client';

import { useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Field, SelectField } from '@/components/ui/Field';
import { Presence } from '@/components/ui/Presence';
import { Sheet } from '@/components/ui/Sheet';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useToast } from '@/components/ui/Toast';
import type { InvoiceAllocationMethod } from '@/types/api';
import { isUncertain, write } from '../accounts/save';
import { Note } from '../data-transfer/Note';
import { isRefused, useWords } from './useWords';

export type ConnectionSettings = { configured: boolean; connected: boolean; allocationMethod: InvoiceAllocationMethod };
const isSettings = (reply: any) => typeof reply?.connected === 'boolean';

/** 發票存摺的連線，和新發票預設怎麼分攤。平常用不到，所以收在標題旁的按鈕裡。 */
export function ConnectionSheet({ settings, error: loadError, onSaved, onClose }: { settings: ConnectionSettings | null; error?: unknown; onSaved: () => void; onClose: () => void }) {
  const { t, reason } = useWords();
  const show = useToast();
  const { activeId } = useActiveLedger();
  const [method, setMethod] = useState<InvoiceAllocationMethod>(settings?.allocationMethod ?? 'proportional');
  const [token, setToken] = useState('');
  const [busy, setBusy] = useState<'save' | 'disconnect' | ''>('');
  const [error, setError] = useState('');
  const [asking, setAsking] = useState(false);

  async function send(kind: 'save' | 'disconnect') {
    if (busy) return;
    setBusy(kind);
    setError('');
    try {
      if (kind === 'save') await write('PUT', '/api/invoices/settings', { allocationMethod: method, ...(token.trim() && { token: token.trim() }) }, activeId, isSettings);
      else await write('DELETE', '/api/invoices/settings', undefined, activeId, isSettings);
      show(t(kind === 'save' ? 'ui.invoices.settings.saved' : 'ui.invoices.settings.disconnected'), 'success');
      onSaved();
      onClose();
    } catch (failure) {
      setError(isUncertain(failure) && !isRefused(failure) ? t('ui.invoices.settings.unsure') : reason(failure));
      onSaved();
    }
    setBusy('');
    setAsking(false);
  }

  return (
    <Sheet
      open onOpenChange={(open) => { if (!open && !busy) onClose(); }} title={t('ui.invoices.settings.title')} className="tx-sheet"
      footer={settings ? (
        <>
          <Button type="button" variant="outline" disabled={!!busy} onClick={onClose}>{t('common.cancel')}</Button>
          <Button type="submit" form="invoice-settings" loading={busy === 'save'}>{t('ui.invoices.settings.save')}</Button>
        </>
      ) : undefined}
    >
      {!settings && (loadError ? <ErrorState error={loadError} onRetry={onSaved} /> : <Loading className="space-y-4"><Skeleton className="h-12 w-full" /><Skeleton className="h-12 w-full" /></Loading>)}
      {settings && (
        <form id="invoice-settings" onSubmit={(event) => { event.preventDefault(); void send('save'); }}>
          <fieldset disabled={!!busy} className="grid min-w-0 grid-cols-1 gap-5">
            {!settings.configured && <Note title={t('ui.invoices.settings.serverTitle')}>{t('ui.invoices.settings.serverHint')}</Note>}
            <Field
              label={t('ui.invoices.settings.token')} type="password" autoComplete="off" spellCheck={false} value={token} disabled={!settings.configured} optional={settings.connected}
              placeholder={t(settings.connected ? 'ui.invoices.settings.tokenSaved' : 'ui.invoices.settings.tokenPlaceholder')} hint={t(settings.connected ? 'ui.invoices.settings.tokenKeep' : 'ui.invoices.settings.tokenHint')}
              onChange={(event) => setToken(event.target.value)}
            />
            <SelectField
              label={t('ui.invoices.settings.method')} value={method} hint={t(`ui.invoices.settings.${method}Hint`)} onChange={(event) => setMethod(event.target.value as InvoiceAllocationMethod)}
              options={[{ value: 'proportional', label: t('ui.invoices.pay.proportional') }, { value: 'manual', label: t('ui.invoices.pay.manual') }]}
            />
            {error && <Note tone="bad" role="alert">{error}</Note>}
            {settings.connected && <div className="border-t border-line pt-3"><Button type="button" variant="ghost" className="-ms-4" onClick={() => setAsking(true)}>{t('ui.invoices.settings.disconnect')}</Button></div>}
          </fieldset>
        </form>
      )}
      <Presence>{asking && (
        <Dialog open onOpenChange={(open) => { if (!open && !busy) setAsking(false); }}>
          <DialogContent className="tx-dialog">
            <DialogHeader>
              <DialogTitle>{t('ui.invoices.settings.disconnectAsk')}</DialogTitle>
              <DialogDescription>{t('ui.invoices.settings.disconnectHint')}</DialogDescription>
            </DialogHeader>
            <DialogFooter>
              <Button type="button" variant="outline" disabled={!!busy} onClick={() => setAsking(false)}>{t('common.cancel')}</Button>
              <Button type="button" variant="danger" loading={busy === 'disconnect'} onClick={() => void send('disconnect')}>{t('ui.invoices.settings.disconnect')}</Button>
            </DialogFooter>
          </DialogContent>
        </Dialog>
      )}</Presence>
    </Sheet>
  );
}
