'use client';

import { Bot, KeyRound, Plus } from 'lucide-react';
import { useEffect, useMemo, useRef, useState, useSyncExternalStore } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import PageHeader from '@/components/layout/PageHeader';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card, CardHeader } from '@/components/ui/Card';
import Disclosure from '@/components/ui/Disclosure';
import { EmptyState } from '@/components/ui/EmptyState';
import { Row } from '@/components/ui/Row';
import { SkeletonRows } from '@/components/ui/Skeleton';
import { ApiResponseError, notifyDataChanged } from '@/lib/clientApi';
import { ledgerApi } from '@/lib/saveOnce';
import { useHomeData } from '../home/useHomeData';
import { Notice } from '../plan/parts';
import '../plan/plan.css';
import { AiSheet } from './connect/AiSheet';
import { aiLinks, CONNECTIONS_URL, CREDENTIALS_URL, linkUrl, type AiLink, type Connection, type Credential } from './connect/aiLinks';
import { ConfirmDialog, type Confirmation } from './connect/ConfirmDialog';
import './connect/connect.css';
import { CopyField } from './connect/CopyField';
import { CredentialForm } from './connect/CredentialForm';
import { useDay, useWhen } from './connect/format';
import { Glyph } from './connect/Glyph';
import { SecretDialog, type Secret } from './connect/SecretDialog';
import { Columns } from './shared/list';

const still = () => () => {};
/** 這個網站的網址。靜態匯出時還不知道，打開後才有。 */
const useOrigin = () => useSyncExternalStore(still, () => window.location.origin, () => '');

/** AI 工具：先說怎麼連，再看連了哪些、各自能做什麼。showLinks 是舊網址「已連接 AI 工具」，直接捲到清單。 */
export default function McpSettingsClient({ showLinks = false }: { showLinks?: boolean }) {
  const { t } = useT();
  const when = useWhen(), day = useDay();
  const origin = useOrigin(), address = `${origin}/api/mcp`;
  const connections = useHomeData<{ connections: Connection[] | null }>(CONNECTIONS_URL);
  const credentials = useHomeData<{ credentials: Credential[] | null }>(CREDENTIALS_URL);
  // 每次打開都重新載入該連線的設定。關閉時保留元件，讓抽屜完成動畫與焦點復原。
  const [editor, setEditor] = useState({ id: '', revision: 0 });
  const closeEditor = () => setEditor((state) => ({ ...state, id: '' }));
  const [form, setForm] = useState<{ key: number; open: boolean } | null>(null);
  const [secret, setSecret] = useState<Secret | null>(null);
  const [confirm, setConfirm] = useState<Confirmation | null>(null);

  // 內容沒有重讀就是同一份，打開的那一筆才知道什麼時候換了新的。
  const links = useMemo(() => aiLinks(connections.data?.connections ?? [], credentials.data?.credentials ?? []), [connections.data, credentials.data]);
  const past = (credentials.data?.credentials ?? []).filter(({ status }) => status !== 'active');
  const both = [connections, credentials], waiting = both.some(({ data, error }) => !data && !error), error = connections.error ?? credentials.error;
  const reload = () => { for (const part of both) if (part.error) part.reload(); };

  const section = useRef<HTMLDivElement>(null), scrolled = useRef(false);
  useEffect(() => {
    if (!showLinks || waiting || scrolled.current) return;
    scrolled.current = true;
    section.current?.scrollIntoView({ block: 'start' });
  }, [showLinks, waiting]);

  const used = (item: { lastUsedAt: string | null }) => (item.lastUsedAt ? t('ui.api.lastUsedAt', { time: when(item.lastUsedAt) }) : t('ui.api.neverUsed'));
  const can = (item: AiLink) => {
    const extra = [item.allowCreate && t('ui.ai.can.createShort'), item.allowUpdateNote && t('ui.ai.can.noteShort')].filter(Boolean).join('、');
    if (item.readTools) return [`${t('ui.ai.sheet.read')} ${item.readTools.length}`, extra].filter(Boolean).join('・');
    return extra ? t('ui.ai.can.readAnd', { list: extra }) : t('ui.ai.can.read');
  };

  const askCut = (item: AiLink) => {
    const oauth = item.kind === 'oauth';
    closeEditor();
    setConfirm({
      title: t(oauth ? 'ui.ai.cut.title' : 'ui.ai.pat.revokeTitle'), name: item.name, detail: used(item), action: t(oauth ? 'ui.ai.cut.action' : 'ui.api.revoke'),
      effects: oauth ? [t('ui.ai.cut.effect'), t('ui.ai.cut.again'), t('ui.ai.cut.keep')] : [t('ui.ai.pat.revokeEffect'), t('ui.ai.pat.revokeNoUndo'), t('ui.ai.cut.keep')],
      // 已經不在了也算完成，例如在別台裝置先中斷了。
      work: () => ledgerApi('').send('DELETE', linkUrl(item)).catch((reason: unknown) => { if (!(reason instanceof ApiResponseError && reason.status === 404)) throw reason; }),
      done: t(oauth ? 'ui.ai.cut.done' : 'ui.api.token.revokeDone', { name: item.name }), onDone: () => notifyDataChanged('mcp'), focusAfter: 'connections',
    });
  };

  const content = () => {
    if (waiting) return <SkeletonRows count={2} />;
    if (error && !links.length) return <ErrorState error={error} onRetry={reload} className="px-0 py-4" />;
    return (
      <>
        {Boolean(error) && <Notice className="mx-(--pad) mb-3" action={<Button type="button" variant="outline" size="sm" onClick={reload}>{t('ui.core.tryAgain')}</Button>}>{t('ui.ai.list.partFailed')}</Notice>}
        {links.length ? (
          <ul className="plan-rows">
            {links.map((item) => (
              <li key={item.key}>
                <Row
                  icon={<Glyph icon={item.kind === 'oauth' ? Bot : KeyRound} />} title={item.name} onClick={() => setEditor(({ revision }) => ({ id: item.key, revision: revision + 1 }))}
                  detail={<>{can(item)}<br />{item.kind === 'pat' && <>{t('ui.ai.list.personal')}・</>}{used(item)}</>}
                />
              </li>
            ))}
          </ul>
        ) : <EmptyState compact title={t('ui.ai.list.empty')} hint={t('ui.ai.list.emptyHint')} />}
      </>
    );
  };

  const steps = (
    <>
      <ol className="type-body grid list-decimal gap-2 ps-5 text-pretty">{[1, 2, 3].map((step) => <li key={step}>{t(`ui.ai.how.step${step}`)}</li>)}</ol>
      <p className="type-body mt-4 text-pretty text-text2">{t('ui.ai.how.readOnly')}</p>
    </>
  );

  return (
    <div>
      <PageHeader title={t('ui.shell.nav.settings')} />
      <Columns wide="both">
        <Card aria-labelledby="ai-how" className="self-start desktop:p-6">
          <CardHeader id="ai-how" title={t('ui.ai.how.title')} />
          <p className="type-body mb-4 text-pretty text-text2">{t('ui.ai.how.intro')}</p>
          <CopyField label={t('ui.ai.how.address')} value={address} />
          {origin.startsWith('http:') && <Notice className="mt-3">{t('ui.ai.how.notPublic')}</Notice>}
          {/* 已經連過的人多半是來看連了哪些，步驟收起來，清單才不會被推到很下面。 */}
          {links.length ? <Disclosure title={t('ui.ai.how.steps')} className="mt-4">{steps}</Disclosure> : <div className="mt-4">{steps}</div>}
        </Card>
        <div className="plan-stack">
          <div ref={section} className="scroll-mt-28">
            <Card padded={false} aria-labelledby="connections" className="connect-card">
              <CardHeader id="connections" title={t('ui.ai.list.title')} className="px-(--pad) pt-4 pb-1 tablet:pt-5" />
              {content()}
            </Card>
          </div>
          <Disclosure title={t('ui.ai.pat.title')}>
            <p className="type-body text-pretty text-text2">{t('ui.ai.pat.intro')}</p>
            <Button type="button" variant="outline" className="mt-3" onClick={() => setForm({ key: Date.now(), open: true })}><Plus aria-hidden="true" />{t('ui.ai.pat.add')}</Button>
            {past.length > 0 && (
              <section aria-labelledby="past-credentials" className="mt-5">
                <h3 id="past-credentials" className="type-row">{t('ui.api.past', { count: past.length })}</h3>
                <ul className="divide-y divide-line">
                  {past.map((item) => <li key={item.id} className="py-2 [overflow-wrap:anywhere]"><span className="type-body block font-medium">{item.name}</span><span className="type-sub text-text2">{item.status === 'expired' && item.expiresAt ? t('ui.api.expiredOn', { date: day(item.expiresAt) }) : t('ui.api.revoked')}・{used(item)}</span></li>)}
                </ul>
              </section>
            )}
          </Disclosure>
        </div>
      </Columns>
      <AiSheet key={editor.revision} item={links.find(({ key }) => key === editor.id) ?? null} onClose={closeEditor} onCut={askCut} />
      {form && (
        <CredentialForm
          key={form.key} open={form.open} onClose={() => setForm((now) => now && { ...now, open: false })}
          onCreated={(value) => setSecret({ title: t('ui.ai.pat.once'), warning: t('ui.ai.pat.onceHint'), label: t('ui.ai.list.personal'), value, focusAfter: 'connections' })}
        />
      )}
      <SecretDialog secret={secret} onClose={() => setSecret(null)}><CopyField label={t('ui.ai.how.address')} value={address} /></SecretDialog>
      <ConfirmDialog item={confirm} onClose={() => setConfirm(null)} />
    </div>
  );
}
