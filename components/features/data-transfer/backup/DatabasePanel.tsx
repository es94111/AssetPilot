'use client';

import { Download, Upload } from 'lucide-react';
import { useEffect, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Relogin, StepUpError } from '@/components/features/settings/Reauth';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Presence } from '@/components/ui/Presence';
import { BACKUP_ARCHIVE_PREFIX } from '@/lib/backupPassphrase';
import { mustSignInAgain, ReauthNeeded } from '@/lib/reauthClient';
import { Note } from '../Note';
import { MAX_UPLOAD } from '../upload';
import { PassphraseDialog } from './PassphraseDialog';
import { RestoreDialog, type RestoreOutcome } from './RestoreDialog';

export const RETURN_TO = '/settings/export';

/** 開始填寫或選檔以前先確認不必離開頁面重新登入。讀不到時照常繼續，送出時還會再檢查。 */
export const needsLogin = () => mustSignInAgain().catch(() => false);

/** 整站備份與還原，只有超級管理員看得到。 */
export function DatabasePanel() {
  const { t } = useT();
  const [signInAgain, setSignInAgain] = useState(false);
  const [stepUp, setStepUp] = useState<ReauthNeeded | null>(null);
  const [asking, setAsking] = useState<'download' | { file: File; encrypted: boolean } | null>(null);
  const [outcome, setOutcome] = useState<RestoreOutcome | null>(null);
  const input = useRef<HTMLInputElement>(null);
  useEffect(() => { mustSignInAgain().then(setSignInAgain, () => {}); }, []);

  async function mayStart() {
    setStepUp(null);
    setOutcome(null);
    if (!(await needsLogin())) return true;
    setStepUp(new ReauthNeeded('login'));
    return false;
  }
  async function choose(file: File) {
    if (!(await mayStart())) return;
    // 加密後會比原本的內容多幾個位元組。
    if (file.size > MAX_UPLOAD + 1024) { setOutcome({ tone: 'bad', text: t('features.dataTransfer.database.uploadTooLarge') }); return; }
    try {
      const prefix = await file.slice(0, BACKUP_ARCHIVE_PREFIX.length).text();
      setAsking({ file, encrypted: prefix === BACKUP_ARCHIVE_PREFIX });
    } catch {
      setOutcome({ tone: 'bad', text: t('features.dataTransfer.database.invalidBackup') });
    }
  }

  return (
    <Card aria-labelledby="transfer-database" className="grid grid-cols-1 gap-4">
      <div>
        <h2 id="transfer-database" className="type-section">{t('ui.transfer.database.title')}</h2>
        <p className="type-body mt-1 text-text2">{t('ui.transfer.database.hint')}</p>
      </div>
      {signInAgain && !stepUp && <Note role="status" action={<Relogin variant="outline" returnTo={RETURN_TO} />}>{t('features.dataTransfer.database.signInAgain')}</Note>}
      {stepUp && <StepUpError error={stepUp} returnTo={RETURN_TO} />}
      <ul className="tr-list">
        <li>
          <div className="min-w-0 flex-1 basis-56"><p className="type-row">{t('ui.transfer.database.downloadTitle')}</p><p className="type-sub text-text2">{t('ui.transfer.database.downloadHint')}</p></div>
          <Button type="button" variant="outline" onClick={() => void mayStart().then((ok) => { if (ok) setAsking('download'); })}><Download aria-hidden="true" strokeWidth={1.75} />{t('features.dataTransfer.database.download')}</Button>
        </li>
        <li>
          <div className="min-w-0 flex-1 basis-56"><p className="type-row">{t('ui.transfer.database.restoreTitle')}</p><p className="type-sub text-text2">{t('ui.transfer.database.restoreHint')}</p></div>
          <Button type="button" variant="destructive" onClick={() => input.current?.click()}><Upload aria-hidden="true" strokeWidth={1.75} />{t('ui.transfer.database.choose')}</Button>
          <input ref={input} type="file" accept=".apb,.sql" hidden aria-label={t('ui.transfer.database.choose')} onChange={(event) => { const file = event.currentTarget.files?.[0]; event.currentTarget.value = ''; if (file) void choose(file); }} />
        </li>
      </ul>
      {outcome && <Note tone={outcome.tone} title={outcome.title} role={outcome.tone === 'good' ? 'status' : 'alert'} action={outcome.login && <Relogin variant="outline" returnTo={RETURN_TO} />}>{outcome.text}</Note>}
      <Presence>{asking === 'download' && <PassphraseDialog kind="download" onClose={() => setAsking(null)} onDone={(text) => { setAsking(null); setOutcome({ tone: 'good', text }); }} />}</Presence>
      <Presence>{asking && asking !== 'download' && <RestoreDialog {...asking} onClose={() => setAsking(null)} onBackupFirst={() => setAsking('download')} onDone={(next) => { setAsking(null); setOutcome(next); }} />}</Presence>
    </Card>
  );
}
