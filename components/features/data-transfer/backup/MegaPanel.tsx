'use client';

import { CloudUpload } from 'lucide-react';
import { useCallback, useState, type FormEvent } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { StepUpError } from '@/components/features/settings/Reauth';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Field, SelectField } from '@/components/ui/Field';
import { Presence } from '@/components/ui/Presence';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useApiData } from '@/hooks/useApiData';
import { apiGet, errorText } from '@/lib/clientApi';
import { confirmIdentity, ReauthNeeded } from '@/lib/reauthClient';
import { Note } from '../Note';
import { isUnsure, readReply } from '../reply';
import { needsLogin, RETURN_TO } from './DatabasePanel';
import { PassphraseDialog } from './PassphraseDialog';

interface MegaStatus { configured: boolean; missing: string[]; region: string; endpoint: string; bucket: string; prefix: string }
const REGIONS = ['eu-central-1', 'eu-central-2', 'ca-central-1', 'ca-west-1'];
const EMPTY = { bucket: '', region: REGIONS[0], endpoint: '', prefix: 'assetpilot', accessKeyId: '', secretAccessKey: '' };
const load = (): Promise<MegaStatus> => apiGet('/api/database/mega-s4');

/** 雲端備份 MEGA S4。管理員看得到狀態，上傳和改設定只有超級管理員可以。 */
export function MegaPanel({ canChange }: { canChange: boolean }) {
  const { t } = useT();
  const { data: loaded, error: failed, reload } = useApiData(load);
  const [saved, setSaved] = useState<MegaStatus | null>(null);
  const status = saved ?? loaded;
  const [form, setForm] = useState<typeof EMPTY | null>(null);
  const [saving, setSaving] = useState(false);
  const [uploading, setUploading] = useState(false);
  const [stepUp, setStepUp] = useState<ReauthNeeded | null>(null);
  const [outcome, setOutcome] = useState<{ good: boolean; text: string } | null>(null);
  const set = useCallback((patch: Partial<typeof EMPTY>) => setForm((before) => before && { ...before, ...patch }), []);

  function toggle() {
    setOutcome(null);
    setStepUp(null);
    if (form) { setForm(null); return; }
    // 只改前綴不用確認身分，所以說明之後仍然打開表單。
    void needsLogin().then((needed) => { if (needed) setStepUp(new ReauthNeeded('login')); });
    setForm({
      ...EMPTY, bucket: status?.bucket ?? '', region: status?.region || EMPTY.region, prefix: status?.prefix || EMPTY.prefix,
      endpoint: status?.endpoint?.match(/^https:\/\/s3\.\w[\w-]*\.s4\.mega\.io$/) ? '' : status?.endpoint ?? '',
    });
  }

  async function save(event: FormEvent) {
    event.preventDefault();
    if (!form || saving) return;
    const payload = Object.fromEntries(Object.entries(form).filter(([, value]) => value)) as Partial<typeof EMPTY>;
    setOutcome(null);
    setStepUp(null);
    if (!Object.keys(payload).length) { setOutcome({ good: false, text: t('features.dataTransfer.messages.requireOneField') }); return; }
    setSaving(true);
    try {
      // 備份會送到別的地方時要先確認身分，只改前綴不用。伺服器用相同的規則檢查。
      const moved = (['bucket', 'region', 'endpoint'] as const).some((field) => payload[field] && payload[field]!.trim() !== status?.[field]);
      if (moved || payload.accessKeyId || payload.secretAccessKey) await confirmIdentity();
      const res = await fetch('/api/database/mega-s4', { method: 'PUT', credentials: 'include', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(payload) });
      setSaved(await readReply<MegaStatus>(res, (code, data) => errorText(data, code, t('features.dataTransfer.messages.saveFailed'))));
      setForm(null);
      setOutcome({ good: true, text: t('ui.transfer.mega.saved') });
    } catch (error) {
      if (error instanceof ReauthNeeded) setStepUp(error);
      else if (isUnsure(error)) {
        // 可能已經存好了：讀一次現在的設定，上面顯示的才是真的。表單的內容留著，再存一次也不會有問題。
        const now = await load().catch(() => null);
        if (now) setSaved(now);
        setOutcome({ good: false, text: t(now ? 'ui.transfer.mega.saveUnsure' : 'ui.transfer.mega.saveUnknown') });
      } else setOutcome({ good: false, text: error instanceof Error ? error.message : t('features.dataTransfer.messages.saveFailed') });
    } finally {
      setSaving(false);
    }
  }

  const facts: [string, string][] = status ? [
    [t('features.dataTransfer.mega.state'), t(status.configured ? 'features.dataTransfer.mega.configured' : 'features.dataTransfer.mega.notConfigured')],
    [t('features.dataTransfer.mega.bucket'), status.bucket || t('ui.transfer.mega.unset')],
    ['Region：', status.region || EMPTY.region], ['Prefix：', status.prefix || EMPTY.prefix], ['Endpoint：', status.endpoint || `https://s3.${status.region || EMPTY.region}.s4.mega.io`],
  ] : [];
  return (
    <Card aria-labelledby="transfer-mega" className="grid grid-cols-1 gap-4">
      <div>
        <h2 id="transfer-mega" className="type-section">{t('features.dataTransfer.mega.title')}</h2>
        <p className="type-body mt-1 text-text2">{t('ui.transfer.mega.hint')}</p>
      </div>
      {!status && !failed && <Loading className="grid grid-cols-1 gap-2"><Skeleton className="h-5 w-48" /><Skeleton className="h-5 w-64" /></Loading>}
      {!status && failed ? <ErrorState className="px-0" error={failed} onRetry={reload} /> : null}
      {status && (
        <>
          <dl className="tr-facts">{facts.map(([name, value]) => <div key={name}><dt>{name}</dt><dd>{value}</dd></div>)}</dl>
          {!!status.missing?.length && <Note tone="warn">{t('ui.transfer.mega.missing', { count: status.missing.length })}</Note>}
          <div className="flex flex-wrap gap-2 max-tablet:*:w-full">
            <Button type="button" variant="outline" disabled={!canChange || !status.configured} onClick={() => { setOutcome(null); setUploading(true); }}><CloudUpload aria-hidden="true" strokeWidth={1.75} />{t('ui.transfer.mega.upload')}</Button>
            <Button type="button" variant="ghost" disabled={!canChange || saving} aria-expanded={!!form} onClick={toggle}>{t(form ? 'features.dataTransfer.mega.cancelConfigure' : 'features.dataTransfer.mega.configure')}</Button>
          </div>
          {!canChange && <p className="type-sub text-text2">{t('ui.transfer.mega.readOnly')}</p>}
        </>
      )}
      {stepUp && <StepUpError error={stepUp} returnTo={RETURN_TO} />}
      {form && (
        <form onSubmit={save} noValidate className="border-t border-line pt-4" aria-busy={saving}>
          <fieldset disabled={saving} className="grid min-w-0 grid-cols-1 gap-4">
            <p className="type-body text-text2">{t('features.dataTransfer.mega.formHelp')}</p>
            <div className="tr-fields">
              <Field label={t('features.dataTransfer.mega.bucketName')} value={form.bucket} autoComplete="off" spellCheck={false} onChange={(event) => set({ bucket: event.target.value })} />
              <SelectField label="Region" value={form.region} options={REGIONS} onChange={(event) => set({ region: event.target.value })} />
              <Field label="Access Key ID" value={form.accessKeyId} hint={t('ui.transfer.mega.keepKey')} autoComplete="off" spellCheck={false} onChange={(event) => set({ accessKeyId: event.target.value })} />
              <Field label="Secret Access Key" type="password" value={form.secretAccessKey} hint={t('ui.transfer.mega.keepKey')} autoComplete="new-password" onChange={(event) => set({ secretAccessKey: event.target.value })} />
              <Field label={t('features.dataTransfer.mega.prefix')} value={form.prefix} autoComplete="off" spellCheck={false} onChange={(event) => set({ prefix: event.target.value })} />
              <Field label={t('features.dataTransfer.mega.endpoint')} value={form.endpoint} autoComplete="off" spellCheck={false} placeholder={`https://s3.${form.region}.s4.mega.io`} onChange={(event) => set({ endpoint: event.target.value })} />
            </div>
            <div className="flex flex-wrap gap-2">
              <Button type="submit" loading={saving}>{t('features.dataTransfer.mega.saveSettings')}</Button>
              <Button type="button" variant="outline" onClick={toggle}>{t('common.cancel')}</Button>
            </div>
          </fieldset>
        </form>
      )}
      {outcome && <Note tone={outcome.good ? 'good' : 'bad'} role={outcome.good ? 'status' : 'alert'}>{outcome.text}</Note>}
      <Presence>{uploading && <PassphraseDialog kind="cloud" onClose={() => setUploading(false)} onDone={(text) => { setUploading(false); setOutcome({ good: true, text }); }} />}</Presence>
    </Card>
  );
}
