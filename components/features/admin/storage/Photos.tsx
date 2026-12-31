'use client';

import { useState, type FormEvent } from 'react';
import { useHomeData } from '@/components/features/home/useHomeData';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field, SelectField } from '@/components/ui/Field';
import { Presence } from '@/components/ui/Presence';
import type { SectionProps } from '../AdminClient';
import { send } from '../api';
import { API, type PhotoStorage } from '../data';
import { useJobs } from '../jobs';
import { ConfirmDialog, Failure, HowTo, Loaded, Note, Panel, SaveBar, Values } from '../parts';
import { useSettings } from '../useSettings';

const MIB = 1024 * 1024;
const size = (bytes: number) => `${Number((bytes / MIB).toFixed(1))} MiB`;

/** 交易照片放在哪裡、多大、有沒有加密，以及整理既有的照片。 */
export function PhotosSection({ canWrite }: SectionProps) {
  const { t } = useT();
  const storage = useHomeData<PhotoStorage>(API.photos);
  const { saved, draft, dirty, busy, failure, set, reset, save } = useSettings<{ place: string; max: string }>((now, before) => ({
    // 空字串與 0 代表用預設。讀出來是 null，要當成一樣，才不會多送沒有改的欄位。
    transactionPhotoStorage: now.place === undefined ? before.transactionPhotoStorage : now.place || (before.transactionPhotoStorage ? '' : null),
    transactionPhotoMaxBytes: now.max === undefined ? before.transactionPhotoMaxBytes : now.max.trim() === '' ? (before.transactionPhotoMaxBytes ? 0 : null) : Math.round(Number(now.max) * MIB),
  }));
  const [checked, setChecked] = useState(false);
  const wrong = !!draft.max?.trim() && !(Number(draft.max) > 0 && Number.isFinite(Number(draft.max)));
  const submit = (event: FormEvent) => { event.preventDefault(); setChecked(true); if (!wrong && !busy) void save().then((ok) => { if (ok) storage.reload(); }); };
  const cloud = storage.data?.s3.configured;
  const place = (value: string | null) => t(value === 's3' ? 'ui.admin.photos.cloud' : value === 'local' ? 'ui.admin.photos.here' : 'ui.admin.photos.default');
  return (
    <>
      <Panel title={t('ui.admin.photos.title')} hint={t('ui.admin.photos.hint')}>
        <Loaded from={saved}>
          {(settings) => {
            const max = settings.transactionPhotoMaxBytes ? size(settings.transactionPhotoMaxBytes) : t('ui.admin.photos.defaultMax');
            if (!canWrite) return <Values items={[{ label: t('ui.admin.photos.place'), value: place(settings.transactionPhotoStorage) }, { label: t('ui.admin.photos.max'), value: max }]} />;
            const chosen = draft.place ?? settings.transactionPhotoStorage ?? '';
            return (
              <form onSubmit={submit} noValidate aria-busy={busy} className="grid gap-4">
                <div className="ad-fields">
                  <SelectField label={t('ui.admin.photos.place')} hint={t('ui.admin.photos.placeHint')} value={chosen} disabled={busy} options={['', 'local', 's3'].map((value) => ({ value, label: place(value) }))} onChange={(event) => set({ place: event.target.value })} />
                  <Field
                    label={t('ui.admin.photos.max')} hint={t('ui.admin.photos.maxHint')} inputMode="decimal" autoComplete="off" suffix="MiB" disabled={busy} placeholder="10" error={checked && wrong ? t('ui.admin.photos.wrongMax') : undefined}
                    value={draft.max ?? (settings.transactionPhotoMaxBytes ? String(settings.transactionPhotoMaxBytes / MIB) : '')} onChange={(event) => set({ max: event.target.value })}
                  />
                </div>
                {chosen === 's3' && cloud === false && <Note tone="warn">{t('ui.admin.photos.noCloud')}</Note>}
                <Failure failure={failure} />
                <SaveBar dirty={dirty} busy={busy} onReset={reset} />
              </form>
            );
          }}
        </Loaded>
      </Panel>
      <Encryption storage={storage} canWrite={canWrite} />
      {canWrite && cloud && <Compression />}
    </>
  );
}

function Encryption({ storage, canWrite }: { storage: ReturnType<typeof useHomeData<PhotoStorage>>; canWrite: boolean }) {
  const { t } = useT();
  const jobs = useJobs(), job = jobs.of('encrypt');
  const [asking, setAsking] = useState(false);
  const start = () => {
    setAsking(false);
    jobs.start('encrypt', async () => {
      const result = await send('POST', '/api/admin/transaction-photos/encrypt', {}, 0);
      return { tone: result.failed ? 'warn' : 'good', text: t(result.failed ? 'ui.admin.photos.encryptPartly' : 'ui.admin.photos.encryptDone', { scanned: result.scanned, encrypted: result.encrypted, already: result.alreadyEncrypted, failed: result.failed }) };
    });
  };
  return (
    <Panel title={t('ui.admin.photos.lock')} hint={t('ui.admin.photos.lockHint')}>
      <Loaded from={storage} lines={1}>
        {({ encryptionEnabled }) => (
          <>
            <Values items={[{ label: t('ui.admin.photos.lockKey'), value: t(encryptionEnabled ? 'ui.admin.value.set' : 'ui.admin.value.unset'), note: encryptionEnabled ? t('ui.admin.photos.lockNew') : t('ui.admin.photos.lockNone') }]} />
            {encryptionEnabled && canWrite && (
              <div className="flex flex-wrap items-center gap-3">
                <Button type="button" variant="outline" loading={job.running} onClick={() => setAsking(true)}>{t('ui.admin.photos.encrypt')}</Button>
                <span className="type-sub min-w-0 flex-1 basis-48 text-text2" role={job.running ? 'status' : undefined}>{t(job.running ? 'ui.admin.photos.working' : 'ui.admin.photos.encryptHint')}</span>
              </div>
            )}
            {job.text && <Note tone={job.tone} role={job.tone === 'bad' ? 'alert' : 'status'}>{job.text}</Note>}
            {!encryptionEnabled && canWrite && <HowTo names={['PHOTO_MASTER_KEY', 'openssl rand -base64 32']}>{t('ui.admin.photos.howTo')}</HowTo>}
          </>
        )}
      </Loaded>
      <Presence>{asking && (
        <ConfirmDialog
          title={t('ui.admin.photos.encryptAsk')} description={t('ui.admin.photos.encryptWhat')} effects={[t('ui.admin.photos.overwrite'), t('ui.admin.photos.keepKey'), t('ui.admin.photos.leave')]}
          action={t('ui.admin.photos.encrypt')} busy={false} onClose={() => setAsking(false)} onConfirm={start}
        />
      )}</Presence>
    </Panel>
  );
}

function Compression() {
  const { t } = useT();
  const jobs = useJobs(), job = jobs.of('compress');
  const [asking, setAsking] = useState(false);
  const start = () => {
    setAsking(false);
    jobs.start('compress', async () => {
      const result = await send('POST', '/api/admin/transaction-photos/compress', {}, 0);
      const saved = size(Math.max(0, (Number(result.bytesBefore) || 0) - (Number(result.bytesAfter) || 0)));
      return { tone: result.failed ? 'warn' : 'good', text: t(result.failed ? 'ui.admin.photos.compressPartly' : 'ui.admin.photos.compressDone', { scanned: result.scanned, done: result.recompressed, skipped: result.skipped, failed: result.failed, size: saved }) };
    });
  };
  return (
    <Panel title={t('ui.admin.photos.compressTitle')} hint={t('ui.admin.photos.compressHint')}>
      <div className="flex flex-wrap items-center gap-3">
        <Button type="button" variant="destructive" loading={job.running} onClick={() => setAsking(true)}>{t('ui.admin.photos.compress')}</Button>
        {job.running && <span role="status" className="type-sub min-w-0 flex-1 basis-48 text-text2">{t('ui.admin.photos.working')}</span>}
      </div>
      {job.text && <Note tone={job.tone} role={job.tone === 'bad' ? 'alert' : 'status'}>{job.text}</Note>}
      <Presence>{asking && (
        <ConfirmDialog
          title={t('ui.admin.photos.compressAsk')} description={t('ui.admin.photos.compressWhat')} effects={[t('ui.admin.photos.compressLoss'), t('ui.admin.photos.compressAll'), t('ui.admin.photos.leave')]}
          action={t('ui.admin.photos.compress')} busy={false} onClose={() => setAsking(false)} onConfirm={start}
        />
      )}</Presence>
    </Panel>
  );
}
