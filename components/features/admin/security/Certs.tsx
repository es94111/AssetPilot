'use client';

import { ChevronDown } from 'lucide-react';
import { useState, type FormEvent } from 'react';
import { useHomeData } from '@/components/features/home/useHomeData';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { TextareaField } from '@/components/ui/Field';
import { Presence } from '@/components/ui/Presence';
import type { SectionProps } from '../AdminClient';
import { send, useAction } from '../api';
import { API, type Cert, type Certs } from '../data';
import { CERT_DAYS } from '../overview/attention';
import { ConfirmDialog, Failure, Loaded, Note, Panel, Values } from '../parts';
import { toMs } from '../clock';
import { useAdminTime } from '../time';

type Target = 'ca' | 'cert' | 'key';
const PATHS: Record<Target, string> = { ca: `${API.certs}/origin/ca`, cert: `${API.certs}/origin?target=cert`, key: `${API.certs}/origin?target=key&confirm=DELETE_ORIGIN_KEY` };

/** 網站和 Cloudflare 之間用的憑證。貼上新的、刪除舊的，都要重新啟動伺服器才會生效。 */
export function CertsSection({ canWrite }: SectionProps) {
  const { t } = useT();
  const certs = useHomeData<Certs>(API.certs);
  const [asking, setAsking] = useState<Target | null>(null);
  const [done, setDone] = useState('');
  const { busy, failure, run, clear } = useAction(certs.reload);
  const remove = () => run('delete', async () => {
    if (!asking) return;
    await send('DELETE', PATHS[asking]);
    setDone(t(`ui.admin.certs.gone.${asking}`));
    setAsking(null);
  });
  const ask = (target: Target) => { clear(); setDone(''); setAsking(target); };
  const deployed = (text: string) => { setDone(text); certs.reload(); };
  return (
    <>
      {done && <Note tone="good" role="status">{done} {t('ui.admin.certs.restart')}</Note>}
      <Panel title={t('ui.admin.certs.site')} hint={t('ui.admin.certs.siteHint')}>
        <Loaded from={certs} lines={2}>
          {({ originCert, originKeyExists }) => (
            <>
              <CertState cert={originCert} />
              <Values items={[
                { label: t('ui.admin.certs.cert'), value: <Until cert={originCert} /> }, { label: t('ui.admin.certs.key'), value: t(originKeyExists ? 'ui.admin.value.set' : 'ui.admin.value.certsNone') },
              ]} />
              {canWrite && <Deploy pair onDone={() => deployed(t('ui.admin.certs.deployed'))} onUnsure={certs.reload} />}
              {canWrite && (originCert || originKeyExists) && (
                <ul className="ad-danger border-t border-line">
                  {originCert && <li><div><p className="type-row">{t('ui.admin.certs.removeCert')}</p><p className="type-sub text-text2">{t('ui.admin.certs.removeCertHint')}</p></div><Button type="button" variant="destructive" onClick={() => ask('cert')}>{t('ui.admin.certs.removeCert')}</Button></li>}
                  {originKeyExists && <li><div><p className="type-row">{t('ui.admin.certs.removeKey')}</p><p className="type-sub text-text2">{t('ui.admin.certs.removeKeyHint')}</p></div><Button type="button" variant="destructive" onClick={() => ask('key')}>{t('ui.admin.certs.removeKey')}</Button></li>}
                </ul>
              )}
            </>
          )}
        </Loaded>
      </Panel>
      <Panel title={t('ui.admin.certs.ca')} hint={t('ui.admin.certs.caHint')}>
        <Loaded from={certs} lines={1}>
          {({ originCa }) => (
            <>
              <CertState cert={originCa} />
              <Values items={[{ label: t('ui.admin.certs.ca'), value: <Until cert={originCa} /> }]} />
              {canWrite && <Deploy onDone={() => deployed(t('ui.admin.certs.caDeployed'))} onUnsure={certs.reload} />}
              {canWrite && originCa && (
                <ul className="ad-danger border-t border-line">
                  <li><div><p className="type-row">{t('ui.admin.certs.removeCa')}</p><p className="type-sub text-text2">{t('ui.admin.certs.removeCaHint')}</p></div><Button type="button" variant="destructive" onClick={() => ask('ca')}>{t('ui.admin.certs.removeCa')}</Button></li>
                </ul>
              )}
            </>
          )}
        </Loaded>
      </Panel>
      <Presence>{asking && (
        <ConfirmDialog
          title={t(`ui.admin.certs.ask.${asking}`)} description={t(asking === 'key' ? 'ui.admin.certs.noKeyBack' : 'ui.admin.certs.canPaste')} effects={[t(`ui.admin.certs.effect.${asking}`), t('ui.admin.certs.others'), t('ui.admin.certs.restart')]}
          word={asking === 'key' ? t('ui.admin.certs.word') : undefined} action={t(`ui.admin.certs.${asking === 'ca' ? 'removeCa' : asking === 'key' ? 'removeKey' : 'removeCert'}`)}
          busy={!!busy} failure={failure?.text} onClose={() => setAsking(null)} onConfirm={remove}
        />
      )}</Presence>
    </>
  );
}

function Until({ cert }: { cert: Cert | null }) {
  const { t } = useT();
  const { date } = useAdminTime();
  if (!cert) return t('ui.admin.value.certsNone');
  return cert.error ? t('ui.admin.value.certsBroken') : t('ui.admin.certs.range', { from: date(cert.validFrom), to: date(cert.validTo) });
}

function CertState({ cert }: { cert: Cert | null }) {
  const { t } = useT();
  const { date } = useAdminTime();
  const until = toMs(cert?.validTo), left = until - Date.now();
  if (cert?.error) return <Note tone="bad">{cert.error}</Note>;
  if (!until || left > CERT_DAYS * 86_400_000) return null;
  return <Note tone={left <= 0 ? 'bad' : 'warn'}>{t(left <= 0 ? 'ui.admin.todo.certExpired.title' : 'ui.admin.todo.certSoon.title', { date: date(until) })}</Note>;
}

/** 貼上憑證。私鑰貼上後只送出一次，不會再顯示。只貼其中一個時，另一個沿用已經部署的。 */
function Deploy({ pair = false, onDone, onUnsure }: { pair?: boolean; onDone: () => void; onUnsure: () => void }) {
  const { t } = useT();
  const [cert, setCert] = useState('');
  const [key, setKey] = useState('');
  const { busy, failure, run, clear } = useAction(onUnsure);
  const empty = !cert.trim() && !key.trim();
  const submit = (event: FormEvent) => {
    event.preventDefault();
    if (empty || busy) return;
    void run('deploy', async () => {
      const text = { ...(cert.trim() ? { cert } : {}), ...(key.trim() ? { key } : {}) };
      await send('POST', pair ? `${API.certs}/origin` : `${API.certs}/origin/ca`, text);
      setCert('');
      setKey('');
      onDone();
    });
  };
  const box = { rows: 5, disabled: !!busy, autoCapitalize: 'none', spellCheck: false, autoComplete: 'off' } as const;
  return (
    <details className="ad-howto">
      <summary>{t(pair ? 'ui.admin.certs.paste' : 'ui.admin.certs.pasteCa')}<ChevronDown aria-hidden="true" /></summary>
      <form onSubmit={submit} noValidate aria-busy={!!busy} className="grid gap-4 pt-2">
        <TextareaField {...box} label={t(pair ? 'ui.admin.certs.cert' : 'ui.admin.certs.ca')} placeholder="-----BEGIN CERTIFICATE-----" value={cert} onChange={(event) => { clear(); setCert(event.target.value); }} />
        {pair && <TextareaField {...box} label={t('ui.admin.certs.key')} hint={t('ui.admin.certs.keyHint')} placeholder="-----BEGIN PRIVATE KEY-----" value={key} onChange={(event) => { clear(); setKey(event.target.value); }} />}
        <Failure failure={failure?.text} />
        <div className="flex flex-wrap items-center gap-3"><Button type="submit" loading={!!busy} disabled={empty}>{t('ui.admin.certs.deploy')}</Button><span className="type-sub text-text2">{t('ui.admin.certs.restart')}</span></div>
      </form>
    </details>
  );
}
