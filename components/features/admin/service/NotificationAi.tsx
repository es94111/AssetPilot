'use client';

import { PlugZap } from 'lucide-react';
import { useState, type FormEvent } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field } from '@/components/ui/Field';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError, apiGet } from '@/lib/clientApi';
import type { SectionProps } from '../AdminClient';
import { send, sendTest, useAction } from '../api';
import { API, type NotificationAi } from '../data';
import { Check, Failure, HowTo, Loaded, Note, Panel, SaveBar, Values } from '../parts';
import { useFresh } from '../useFresh';

interface Draft { endpoint?: string; model?: string; key?: string; removeKey?: boolean; enabled?: boolean }

/** iPhone 消費通知的辨識服務：網址、模型、金鑰與開放與否。金鑰只看得到有沒有設定。 */
export function NotificationAiSection({ canWrite }: SectionProps) {
  const { t } = useT();
  const show = useToast();
  const saved = useFresh<NotificationAi>(API.ai);
  const [draft, setDraft] = useState<Draft>({});
  /** 存的時候別人先改過了：現在的內容，等使用者決定要不要蓋過去。 */
  const [theirs, setTheirs] = useState<NotificationAi | null>(null);
  const [tested, setTested] = useState(false);
  const { busy, failure, run, clear } = useAction(saved.reload);
  const locked = !!busy;
  const set = (patch: Draft) => { clear(); setTested(false); setDraft((before) => ({ ...before, ...patch })); };

  const submit = (event: FormEvent, data: NotificationAi) => {
    event.preventDefault();
    if (locked) return;
    void run('save', async () => {
      try {
        saved.apply(await send('PUT', API.ai, {
          endpoint: draft.endpoint ?? data.endpoint, model: draft.model ?? data.model, enabled: draft.enabled ?? data.enabled, version: data.version,
          apiKey: draft.removeKey ? null : draft.key?.trim() || undefined,
        }));
      } catch (error) {
        if (!(error instanceof ApiResponseError) || error.status !== 409) throw error;
        // 自己沒改的欄位換成對方存的，再存一次才不會把它們蓋回舊的。
        const latest: NotificationAi = await apiGet(API.ai);
        setTheirs(latest);
        saved.apply(latest);
        throw new Error(t('ui.admin.ai.conflict'));
      }
      setTheirs(null);
      setDraft({});
      show(t('ui.admin.act.saved'), 'success');
    });
  };
  const test = () => run('test', async () => { setTested(false); await sendTest(API.ai); setTested(true); });

  const facts = (data: NotificationAi) => [
    { label: t('ui.admin.ai.open'), value: t(data.enabled ? 'ui.admin.value.aiOn' : 'ui.admin.value.aiOff') },
    { label: t('ui.admin.ai.endpoint'), value: data.endpoint || t('ui.admin.value.unset') }, { label: t('ui.admin.ai.model'), value: data.model || t('ui.admin.value.unset') },
    { label: t('ui.admin.ai.key'), value: t(data.hasApiKey ? 'ui.admin.value.set' : 'ui.admin.value.unset') },
  ];
  return (
    <Panel title={t('ui.admin.ai.title')} hint={t('ui.admin.ai.hint')}>
      <Loaded from={saved} lines={4}>
        {(data) => {
          if (!canWrite) return <Values items={facts(data)} />;
          const dirty = Object.values(draft).some((value) => value !== undefined && value !== '' && value !== false) || draft.enabled !== undefined || draft.endpoint !== undefined || draft.model !== undefined;
          return (
            <form onSubmit={(event) => submit(event, data)} aria-busy={locked} className="grid gap-4">
              {!data.canStoreKey && <Note tone="warn">{t('ui.admin.ai.cannotStore')}</Note>}
              <Check label={t('ui.admin.ai.open')} hint={t('ui.admin.ai.openHint')} checked={draft.enabled ?? data.enabled} disabled={locked || !!draft.removeKey} onChange={(enabled) => set({ enabled })} />
              <Field type="url" label={t('ui.admin.ai.endpoint')} hint={t('ui.admin.ai.endpointHint')} value={draft.endpoint ?? data.endpoint} disabled={locked} required autoCapitalize="none" spellCheck={false} onChange={(event) => set({ endpoint: event.target.value })} />
              <Field label={t('ui.admin.ai.model')} value={draft.model ?? data.model} disabled={locked} required maxLength={200} autoCapitalize="none" spellCheck={false} onChange={(event) => set({ model: event.target.value })} />
              <Field
                type="password" label={t('ui.admin.ai.key')} hint={t(data.hasApiKey ? 'ui.admin.ai.keySet' : 'ui.admin.ai.keyUnset')} value={draft.key ?? ''} maxLength={1024} autoComplete="new-password"
                disabled={locked || !data.canStoreKey || !!draft.removeKey} onChange={(event) => set({ key: event.target.value })}
              />
              {data.hasApiKey && <Check label={t('ui.admin.ai.removeKey')} hint={t('ui.admin.ai.removeKeyHint')} checked={!!draft.removeKey} disabled={locked} onChange={(removeKey) => set({ removeKey, ...(removeKey ? { enabled: false, key: '' } : { enabled: undefined }) })} />}
              {theirs && <div className="grid gap-2"><p className="type-row font-semibold">{t('ui.admin.ai.theirs')}</p><Values items={facts(theirs)} /></div>}
              <Failure failure={failure?.text} />
              {tested && <Note tone="good" role="status">{t('ui.admin.ai.tested')}</Note>}
              <SaveBar dirty={dirty} busy={busy === 'save'} onReset={() => { clear(); setTheirs(null); setDraft({}); }}>
                {!dirty && data.hasApiKey && data.canStoreKey && <Button type="button" variant="outline" loading={busy === 'test'} disabled={locked && busy !== 'test'} onClick={test}><PlugZap aria-hidden="true" strokeWidth={1.75} />{t('ui.admin.ai.test')}</Button>}
              </SaveBar>
              {data.hasApiKey && <p className="type-sub text-text2">{t('ui.admin.ai.testHint')}</p>}
              <HowTo names={['NOTIFICATION_AI_SETTINGS_KEY']}>{t('ui.admin.ai.howTo')}</HowTo>
            </form>
          );
        }}
      </Loaded>
    </Panel>
  );
}
