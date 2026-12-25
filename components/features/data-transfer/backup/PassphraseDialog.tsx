'use client';

import { useState, type FormEvent } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { StepUpError } from '@/components/features/settings/Reauth';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Field } from '@/components/ui/Field';
import { isValidBackupPassphrase } from '@/lib/backupPassphrase';
import { confirmIdentity, ReauthNeeded } from '@/lib/reauthClient';
import { downloadFrom } from '../download';
import { isUnsure, readReply } from '../reply';
import { useLeaveWarning } from '../useLeaveWarning';
import { RETURN_TO } from './DatabasePanel';
import { backupError, withPassphrase, type BackupReply } from './request';

/** 下載整站備份，或上傳到 MEGA S4：先設一組密語。 */
export function PassphraseDialog({ kind, onClose, onDone }: { kind: 'download' | 'cloud'; onClose: () => void; onDone: (text: string) => void }) {
  const { t } = useT();
  const [passphrase, setPassphrase] = useState('');
  const [again, setAgain] = useState('');
  const [error, setError] = useState<string | ReauthNeeded>('');
  const [saving, setSaving] = useState(false);
  useLeaveWarning(saving);

  async function submit(event: FormEvent) {
    event.preventDefault();
    if (saving) return;
    if (!isValidBackupPassphrase(passphrase)) { setError(t('features.dataTransfer.database.passphraseHelp')); return; }
    if (passphrase !== again) { setError(t('features.dataTransfer.database.passphraseMismatch')); return; }
    setError('');
    setSaving(true);
    const fallback = t(kind === 'cloud' ? 'features.dataTransfer.messages.megaBackupFailed' : 'features.dataTransfer.messages.dbExportFailed');
    const explain = (status: number, data: BackupReply) => backupError(status, data, t('features.dataTransfer.database.uploadTooLarge'), fallback);
    try {
      if (kind === 'download') {
        await confirmIdentity();
        await downloadFrom('/api/database/export', { request: withPassphrase(passphrase), message: explain });
        onDone(t('ui.transfer.database.downloaded'));
      } else {
        const data = await readReply<BackupReply>(await fetch('/api/database/mega-s4', withPassphrase(passphrase)), explain);
        onDone(t('features.dataTransfer.messages.uploadedTo', { bucket: data.bucket || '', key: data.key || '' }));
      }
    } catch (failure) {
      setError(failure instanceof ReauthNeeded ? failure : isUnsure(failure) ? t(kind === 'cloud' ? 'ui.transfer.mega.unsure' : 'ui.transfer.database.downloadOffline') : failure instanceof Error ? failure.message : fallback);
      setSaving(false);
    }
  }

  return (
    <Dialog open onOpenChange={(open) => { if (!open && !saving) onClose(); }}>
      <DialogContent>
        <form onSubmit={submit} noValidate aria-busy={saving} className="grid grid-cols-1 gap-4">
          <DialogHeader>
            <DialogTitle>{t(`ui.transfer.passphrase.${kind}`)}</DialogTitle>
            <DialogDescription>{t('ui.transfer.passphrase.hint')}</DialogDescription>
          </DialogHeader>
          <Field label={t('features.dataTransfer.database.passphraseLabel')} hint={t('ui.transfer.passphrase.rule')} type="password" autoComplete="new-password" spellCheck={false} value={passphrase} disabled={saving} onChange={(event) => setPassphrase(event.target.value)} />
          <Field label={t('features.dataTransfer.database.passphraseConfirmation')} type="password" autoComplete="new-password" spellCheck={false} value={again} disabled={saving} onChange={(event) => setAgain(event.target.value)} />
          <StepUpError error={error} returnTo={RETURN_TO} />
          {saving && <p role="status" className="type-body text-text2">{t(`ui.transfer.passphrase.${kind}Working`)}</p>}
          <DialogFooter>
            <Button type="button" variant="outline" disabled={saving} onClick={onClose}>{t('common.cancel')}</Button>
            <Button type="submit" loading={saving}>{t(`ui.transfer.passphrase.${kind}Go`)}</Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}
