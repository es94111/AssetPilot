'use client';

import { Download, Upload } from 'lucide-react';
import { useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { announceTransactionsChanged } from '@/hooks/useTransactionsChanged';
import { ApiResponseError, errorText, notifyDataChanged, REFERENCE_SCOPE } from '@/lib/clientApi';
import { downloadFrom } from './download';
import { Note } from './Note';
import { isUnsure, readReply } from './reply';
import { useLeaveWarning } from './useLeaveWarning';

/** 個人資料包：把自己的資料和照片裝成一個檔案，可以搬到另一台伺服器。還原只補回缺少的。 */
export function BundlePanel() {
  const { t } = useT();
  const [busy, setBusy] = useState<'' | 'download' | 'restore'>('');
  const [file, setFile] = useState<File | null>(null);
  const [outcome, setOutcome] = useState<{ good: boolean; text: string } | null>(null);
  const input = useRef<HTMLInputElement>(null);
  useLeaveWarning(busy === 'restore');

  async function download() {
    setBusy('download');
    setOutcome(null);
    try {
      await downloadFrom('/api/account/data-bundle');
      setOutcome({ good: true, text: t('ui.transfer.bundle.downloaded') });
    } catch (error) {
      setOutcome({ good: false, text: error instanceof ApiResponseError && error.status < 500 ? error.message : t('ui.transfer.bundle.downloadFailed') });
    } finally { setBusy(''); }
  }

  async function restore(chosen: File) {
    setFile(null);
    setBusy('restore');
    setOutcome(null);
    try {
      const res = await fetch('/api/account/data-bundle', { method: 'POST', credentials: 'include', headers: { 'Content-Type': 'application/octet-stream' }, body: await chosen.arrayBuffer() });
      const { message } = await readReply<{ message?: string }>(res, (status, data) => errorText(data, status, t('features.dataTransfer.messages.bundleRestoreFailed')));
      setOutcome({ good: true, text: message || t('features.dataTransfer.messages.restoreDone') });
    } catch (error) {
      setOutcome({ good: false, text: error instanceof ApiResponseError && !isUnsure(error) ? error.message : t('ui.transfer.bundle.unsure') });
    } finally {
      setBusy('');
      notifyDataChanged(REFERENCE_SCOPE);
      announceTransactionsChanged();
    }
  }

  return (
    <Card aria-labelledby="transfer-bundle" className="grid grid-cols-1 gap-4">
      <div>
        <h2 id="transfer-bundle" className="type-section">{t('ui.transfer.bundle.title')}</h2>
        <p className="type-body mt-1 text-text2">{t('ui.transfer.bundle.hint')}</p>
      </div>
      <ul className="tr-points">
        <li>{t('ui.transfer.bundle.inside')}</li>
        <li>{t('ui.transfer.bundle.outside')}</li>
        <li><b>{t('ui.transfer.bundle.merge')}</b></li>
      </ul>
      <div className="flex flex-wrap gap-2 max-tablet:*:w-full">
        <Button type="button" variant="outline" loading={busy === 'download'} disabled={!!busy && busy !== 'download'} onClick={() => void download()}><Download aria-hidden="true" strokeWidth={1.75} />{t('ui.transfer.bundle.download')}</Button>
        <Button type="button" variant="outline" loading={busy === 'restore'} disabled={!!busy && busy !== 'restore'} onClick={() => input.current?.click()}><Upload aria-hidden="true" strokeWidth={1.75} />{t('ui.transfer.bundle.restore')}</Button>
        <input ref={input} type="file" accept=".zip,application/zip,application/octet-stream" hidden aria-label={t('ui.transfer.bundle.restore')} onChange={(event) => { const chosen = event.target.files?.[0]; event.target.value = ''; if (chosen) { setOutcome(null); setFile(chosen); } }} />
      </div>
      {busy && <Note role="status">{t(busy === 'restore' ? 'ui.transfer.bundle.restoring' : 'ui.transfer.bundle.packing')}</Note>}
      {outcome && <Note tone={outcome.good ? 'good' : 'bad'} role={outcome.good ? 'status' : 'alert'}>{outcome.text}</Note>}
      {file && (
        <Dialog open onOpenChange={(open) => { if (!open) setFile(null); }}>
          <DialogContent initialFocus={() => document.getElementById('bundle-cancel')}>
            <DialogHeader>
              <DialogTitle>{t('ui.transfer.bundle.ask')}</DialogTitle>
              <DialogDescription className="[overflow-wrap:anywhere]">{t('ui.transfer.bundle.askHint', { name: file.name })}</DialogDescription>
            </DialogHeader>
            <DialogFooter>
              <Button id="bundle-cancel" type="button" variant="outline" onClick={() => setFile(null)}>{t('common.cancel')}</Button>
              <Button type="button" onClick={() => void restore(file)}>{t('ui.transfer.bundle.askYes')}</Button>
            </DialogFooter>
          </DialogContent>
        </Dialog>
      )}
    </Card>
  );
}
