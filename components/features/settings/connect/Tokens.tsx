'use client';

import { KeyRound, Plus } from 'lucide-react';
import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { ErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { Card, CardHeader } from '@/components/ui/Card';
import Disclosure from '@/components/ui/Disclosure';
import { EmptyState } from '@/components/ui/EmptyState';
import { Row } from '@/components/ui/Row';
import { Sheet } from '@/components/ui/Sheet';
import { SkeletonRows } from '@/components/ui/Skeleton';
import { API_TOKEN_SCOPE_OPTIONS, intersectKnown } from '@/lib/apiIntegrationUi';
import { ApiResponseError, notifyDataChanged } from '@/lib/clientApi';
import { ledgerApi } from '@/lib/saveOnce';
import { useHomeData } from '../../home/useHomeData';
import { Facts, Notice, useLast } from '../../plan/parts';
import { ConfirmDialog, type Confirmation } from './ConfirmDialog';
import { daysLeft, useDay, useWhen } from './format';
import { Glyph } from './Glyph';
import { SecretDialog, type Secret } from './SecretDialog';
import { TokenForm } from './TokenForm';

export interface ApiToken { id: string; name: string; status: string; scopes: string[]; prefix: string; createdAt: string; lastUsedAt: string | null; expiresAt: string | null }

const URL = '/api/user/api-tokens';
const SCOPES = API_TOKEN_SCOPE_OPTIONS.map(({ value }) => value);

export function Tokens() {
  const { t } = useT();
  const when = useWhen(), day = useDay();
  const list = useHomeData<{ tokens: ApiToken[] | null }>(URL);
  const [form, setForm] = useState<{ key: number; open: boolean; token?: ApiToken } | null>(null);
  const [opened, setOpened] = useState('');
  const [secret, setSecret] = useState<Secret | null>(null);
  const [confirm, setConfirm] = useState<Confirmation | null>(null);

  const all = list.data?.tokens ?? [], active = all.filter(({ status }) => status === 'active'), past = all.filter(({ status }) => status !== 'active');
  const token = all.find(({ id }) => id === opened) ?? null, shown = useLast(token);
  const scopeText = (item: ApiToken) => intersectKnown(item.scopes, SCOPES).map((scope) => t(API_TOKEN_SCOPE_OPTIONS.find(({ value }) => value === scope)!.labelKey)).join('、');
  const usedText = (item: ApiToken) => (item.lastUsedAt ? t('ui.api.lastUsedAt', { time: when(item.lastUsedAt) }) : t('ui.api.neverUsed'));
  const expiry = (item: ApiToken) => {
    const days = daysLeft(item.expiresAt, Date.now());
    if (days === null) return t('ui.api.noExpiry');
    if (days > 14) return t('ui.api.expiresOn', { date: day(item.expiresAt!) });
    return <span className="font-medium text-warn">{days < 1 ? t('ui.api.expiresToday') : t('ui.api.expiresSoon', { days })}</span>;
  };

  const askRevoke = (item: ApiToken) => {
    setOpened('');
    setConfirm({
      title: t('ui.api.token.revokeTitle'), name: item.name, detail: usedText(item), action: t('ui.api.revoke'),
      effects: [t('ui.api.token.revokeEffect'), t('ui.api.token.revokeKeep'), t('ui.api.token.revokeNoUndo')],
      work: () => ledgerApi('').send('DELETE', `${URL}/${encodeURIComponent(item.id)}`).catch((error: unknown) => { if (!(error instanceof ApiResponseError && error.status === 404)) throw error; }),
      done: t('ui.api.token.revokeDone', { name: item.name }), onDone: () => notifyDataChanged('api-tokens'), focusAfter: 'api-tokens',
    });
  };

  const add = <Button type="button" variant="outline" onClick={() => setForm({ key: Date.now(), open: true })}><Plus aria-hidden="true" />{t('ui.api.token.add')}</Button>;
  const content = () => {
    if (!list.data) return list.error ? <ErrorState error={list.error} onRetry={list.reload} className="px-0 py-4" /> : <SkeletonRows count={2} />;
    return (
      <>
        {Boolean(list.error) && <Notice className="mx-(--pad) mb-3" action={<Button type="button" variant="outline" size="sm" onClick={list.reload}>{t('ui.core.tryAgain')}</Button>}>{t('ui.tags.stats.failed')}</Notice>}
        {active.length ? (
          <ul className="plan-rows">
            {active.map((item) => <li key={item.id}><Row icon={<Glyph icon={KeyRound} />} title={item.name} detail={<>{usedText(item)}・{expiry(item)}<br />{scopeText(item)}</>} onClick={() => setOpened(item.id)} /></li>)}
          </ul>
        ) : <EmptyState compact title={t('ui.api.token.empty')} action={add} />}
        {past.length > 0 && (
          <Disclosure className="mx-(--pad) mb-4" title={t('ui.api.past', { count: past.length })}>
            <ul className="divide-y divide-line">
              {past.map((item) => <li key={item.id} className="py-2 [overflow-wrap:anywhere]"><span className="type-body block font-medium">{item.name}</span><span className="type-sub text-text2">{item.status === 'expired' && item.expiresAt ? t('ui.api.expiredOn', { date: day(item.expiresAt) }) : t('ui.api.revoked')}・{usedText(item)}</span></li>)}
            </ul>
          </Disclosure>
        )}
      </>
    );
  };

  return (
    <Card padded={false} aria-labelledby="api-tokens" className="connect-card">
      <CardHeader id="api-tokens" title={t('ui.api.token.title')} action={active.length > 0 ? add : undefined} className="px-(--pad) pt-4 pb-1 tablet:pt-5" />
      <p className="type-body px-(--pad) pb-2 text-pretty text-text2">{t('ui.api.token.intro')}</p>
      {content()}
      {shown && (
        <Sheet
          open={token !== null} onOpenChange={(open) => { if (!open) setOpened(''); }} title={shown.name}
          footer={<>
            <Button type="button" variant="outline" onClick={() => { setOpened(''); setForm({ key: Date.now(), open: true, token: shown }); }}>{t('common.edit')}</Button>
            <Button type="button" variant="destructive" onClick={() => askRevoke(shown)}>{t('ui.api.revoke')}</Button>
          </>}
        >
          <div className="space-y-6">
            <Facts items={[
              { label: t('ui.api.lastUsed'), value: shown.lastUsedAt ? when(shown.lastUsedAt) : t('ui.api.neverUsed') },
              { label: t('ui.api.expires'), value: shown.expiresAt ? day(shown.expiresAt) : t('ui.api.noExpiry') },
              { label: t('ui.api.created'), value: when(shown.createdAt) },
              { label: t('ui.api.token.starts'), value: <code className="font-mono text-sm">{shown.prefix}…</code> },
            ]} />
            <section aria-labelledby="token-scopes">
              <h3 id="token-scopes" className="type-row">{t('ui.api.token.scopes')}</h3>
              <ul className="type-body mt-1 grid list-disc gap-1 ps-[1.125rem] text-text2">{intersectKnown(shown.scopes, SCOPES).map((scope) => <li key={scope}>{t(API_TOKEN_SCOPE_OPTIONS.find(({ value }) => value === scope)!.labelKey)}</li>)}</ul>
            </section>
          </div>
        </Sheet>
      )}
      {form && (
        <TokenForm
          key={form.key} token={form.token} open={form.open} onClose={() => setForm((now) => now && { ...now, open: false })}
          onCreated={(value) => setSecret({ title: t('ui.api.token.once'), warning: t('ui.api.token.onceHint'), label: t('ui.api.token.title'), value, focusAfter: 'api-tokens' })}
        />
      )}
      <SecretDialog secret={secret} onClose={() => setSecret(null)} />
      <ConfirmDialog item={confirm} onClose={() => setConfirm(null)} />
    </Card>
  );
}
