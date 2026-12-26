'use client';

import { useRef, useState, type FocusEvent, type FormEvent } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { StepUpError } from '@/components/features/settings/Reauth';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Field } from '@/components/ui/Field';
import { isValidBackupPassphrase } from '@/lib/backupPassphrase';
import { confirmIdentity, ReauthNeeded } from '@/lib/reauthClient';
import { isUnsure, readReply } from '../reply';
import { sendFile, UploadCut } from '../upload';
import { useLeaveWarning } from '../useLeaveWarning';
import { RETURN_TO } from './DatabasePanel';
import { backupError, type BackupReply } from './request';

export interface RestoreOutcome { tone: 'good' | 'bad' | 'warn'; title?: string; text: string; login?: boolean }

/**
 * 還原整站：先說會蓋掉什麼、伺服器會先留一份副本，輸入密語和「還原」兩個字，確認身分以後才上傳。
 * 沒有通過確認時檔案不會上傳，填好的密語留著。
 */
export function RestoreDialog({ file, encrypted, onClose, onBackupFirst, onDone }: { file: File; encrypted: boolean; onClose: () => void; onBackupFirst: () => void; onDone: (outcome: RestoreOutcome) => void }) {
  const { t } = useT();
  const [passphrase, setPassphrase] = useState('');
  const [again, setAgain] = useState('');
  const [typed, setTyped] = useState('');
  const [error, setError] = useState<string | ReauthNeeded>('');
  const [step, setStep] = useState<'' | 'identity' | 'restoring'>('');
  const word = t('ui.transfer.restore.word');
  useLeaveWarning(step === 'restoring');

  // 游標先停在「取消」，但小螢幕要從頭看起，不能一打開就捲過「會蓋掉什麼」。
  const opened = useRef(false);
  function stayAtTop(event: FocusEvent<HTMLElement>) {
    if (opened.current) return;
    opened.current = true;
    const box = event.currentTarget.closest('[data-slot="dialog-content"]');
    requestAnimationFrame(() => { if (box) box.scrollTop = 0; });
  }

  async function submit(event: FormEvent) {
    event.preventDefault();
    if (step || typed.trim() !== word) return;
    if (!isValidBackupPassphrase(passphrase)) { setError(t('features.dataTransfer.database.passphraseHelp')); return; }
    if (!encrypted && passphrase !== again) { setError(t('features.dataTransfer.database.passphraseMismatch')); return; }
    setError('');
    setStep('identity');
    try {
      await confirmIdentity();
    } catch (failure) {
      setError(failure instanceof ReauthNeeded ? failure : (failure as Error).message);
      setStep('');
      return;
    }
    setStep('restoring');
    const form = new FormData();
    form.append('file', file);
    form.append('passphrase', passphrase);
    const where = (data: BackupReply) => (data.beforeRestorePath ? ` ${t('features.dataTransfer.database.snapshotLocation', { path: data.beforeRestorePath })}` : '');
    let failed: BackupReply = {};
    try {
      const res = await sendFile('/api/database/import', form);
      const data = await readReply<BackupReply>(res, (status, reply) => {
        failed = reply;
        return backupError(status, reply, t('features.dataTransfer.database.uploadTooLarge'), t('features.dataTransfer.messages.dbRestoreFailed')) + where(reply);
      });
      onDone({ tone: 'good', title: t('ui.transfer.restore.done'), text: t('ui.transfer.restore.doneHint') + where(data), login: true });
    } catch (error) {
      if (error instanceof UploadCut) { setError(t('ui.transfer.restore.incomplete')); setStep(''); }
      else if (isUnsure(error) || !(error instanceof Error)) onDone({ tone: 'warn', title: t('ui.transfer.restore.unsureTitle'), text: t('ui.transfer.restore.unsure') + where(failed) });
      // 已經開始還原才失敗的，副本在哪裡很重要，關掉視窗後也要看得到。
      else if (failed.beforeRestorePath) onDone({ tone: 'bad', title: t('ui.transfer.restore.failed'), text: error.message });
      else { setError(error.message); setStep(''); }
    }
  }

  const locked = !!step;
  return (
    <Dialog open onOpenChange={(open) => { if (!open && !locked) onClose(); }}>
      <DialogContent initialFocus={() => document.getElementById('restore-cancel')} showCloseButton={!locked} className="sm:max-w-md">
        <form onSubmit={submit} noValidate aria-busy={locked} className="grid grid-cols-1 gap-4">
          <DialogHeader>
            <DialogTitle>{t('ui.transfer.restore.title')}</DialogTitle>
            <DialogDescription>{t('ui.transfer.restore.impact')}</DialogDescription>
          </DialogHeader>
          <p className="type-body [overflow-wrap:anywhere]"><span className="text-text2">{t('ui.transfer.restore.file')}</span> <b>{file.name}</b></p>
          <ul className="tr-points">
            <li>{t('ui.transfer.restore.copy')}</li>
            <li>{t('ui.transfer.restore.others')}</li>
            <li>{t('ui.transfer.restore.after')}</li>
          </ul>
          <div><Button type="button" variant="outline" disabled={locked} onClick={onBackupFirst}>{t('ui.transfer.restore.backupFirst')}</Button></div>
          <Field label={t('features.dataTransfer.database.passphraseLabel')} hint={t(encrypted ? 'ui.transfer.restore.oldPassphrase' : 'features.dataTransfer.database.legacyPassphraseHelp')} type="password" autoComplete={encrypted ? 'off' : 'new-password'} spellCheck={false} value={passphrase} disabled={locked} onChange={(event) => setPassphrase(event.target.value)} />
          {!encrypted && <Field label={t('features.dataTransfer.database.passphraseConfirmation')} type="password" autoComplete="new-password" spellCheck={false} value={again} disabled={locked} onChange={(event) => setAgain(event.target.value)} />}
          <Field label={t('ui.transfer.restore.type', { word })} autoComplete="off" spellCheck={false} value={typed} disabled={locked} onChange={(event) => setTyped(event.target.value)} />
          <StepUpError error={error} returnTo={RETURN_TO} />
          {step && <p role="status" className="type-body text-text2">{t(step === 'identity' ? 'ui.transfer.restore.identity' : 'ui.transfer.restore.working')}</p>}
          <DialogFooter>
            <Button id="restore-cancel" onFocus={stayAtTop} type="button" variant="outline" disabled={locked} onClick={onClose}>{t('common.cancel')}</Button>
            <Button type="submit" variant="danger" loading={locked} disabled={typed.trim() !== word}>{t('ui.transfer.restore.go')}</Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
}
