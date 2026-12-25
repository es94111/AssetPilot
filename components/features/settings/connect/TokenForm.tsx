'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field } from '@/components/ui/Field';
import { Sheet } from '@/components/ui/Sheet';
import { API_TOKEN_SCOPE_OPTIONS, defaultApiTokenScopes, intersectKnown, defaultTokenExpiresAtInputValue, toggleOption, type ApiTokenScope } from '@/lib/apiIntegrationUi';
import { notifyDataChanged } from '@/lib/clientApi';
import { isUnsure, ledgerApi, Refused } from '@/lib/saveOnce';
import { Failure } from '../../plan/parts';
import { useSubmit } from '../../plan/useSubmit';
import { Checks } from './Checks';
import { createSecretOnce } from './createSecret';
import { Expiry } from './Expiry';
import { expiryOf, useDay } from './format';
import type { ApiToken } from './Tokens';

const ALL = API_TOKEN_SCOPE_OPTIONS.map(({ value }) => value);
type Errors = { name?: string; scopes?: string; date?: string };

/** 新增權杖。每次打開都用新的 key，預設期限才會從現在算起。 */
export function TokenForm({ open, onClose, onCreated, token }: { token?: ApiToken; open: boolean; onClose: () => void; onCreated: (secret: string) => void }) {
  const { t } = useT();
  const { busy, failure, run } = useSubmit();
  const [create] = useState(() => createSecretOnce<ApiToken, { secret: string }>({
    api: ledgerApi(''), url: '/api/user/api-tokens', secretOf: ({ secret }) => secret,
    rows: (reply) => (reply.tokens ?? []).filter(({ status }: ApiToken) => status === 'active'), matches: (row, body) => row.name === body.name && !row.lastUsedAt,
  }));
  const day = useDay();
  const [name, setName] = useState(token?.name ?? '');
  const [scopes, setScopes] = useState<ApiTokenScope[]>(() => token ? intersectKnown(token.scopes, ALL) : defaultApiTokenScopes());
  const [term, setTerm] = useState(() => ({ choice: token ? 'keep' : '90', date: defaultTokenExpiresAtInputValue().slice(0, 10) }));
  const [errors, setErrors] = useState<Errors>({});

  async function save() {
    const found: Errors = {}, now = Date.now();
    if (!name.trim()) found.name = t('ui.api.needName');
    if (!scopes.length) found.scopes = t('ui.api.token.needScope');
    if (term.choice === 'custom' && !(Date.parse(`${term.date}T23:59:59`) > now)) found.date = t('ui.api.needDate');
    setErrors(found);
    if (Object.keys(found).length) return;
    let secret = '';
    const done = await run(async () => {
      try {
        if (token) {
          const patch = {
            ...(scopes.join() !== intersectKnown(token.scopes, ALL).join() ? { scopes } : {}),
            ...(term.choice === 'keep' ? {} : { expiresAt: expiryOf(term.choice, term.date, now) ?? null }),
          };
          if (Object.keys(patch).length) await ledgerApi('').send('PATCH', `/api/user/api-tokens/${encodeURIComponent(token.id)}`, patch);
          return;
        }
        ({ secret } = await create({ name: name.trim(), scopes, expiresAt: expiryOf(term.choice, term.date, now) }));
      } catch (error) {
        throw !token && isUnsure(error) && navigator.onLine ? new Refused(t('ui.api.lost')) : error;
      } finally {
        notifyDataChanged('api-tokens');
      }
    });
    if (!done) return;
    onClose();
    if (!token) onCreated(secret);
  }
  const group = (write: boolean) => API_TOKEN_SCOPE_OPTIONS.filter(({ value }) => value.endsWith(':read') !== write).map(({ value, labelKey }) => ({ value, label: t(labelKey) }));
  const toggle = (scope: ApiTokenScope) => { setErrors((now) => ({ ...now, scopes: undefined })); setScopes((now) => toggleOption(now, scope, ALL)); };

  return (
    <Sheet
      open={open} onOpenChange={(next) => { if (!next && !busy) onClose(); }} title={token ? `${t('common.edit')} · ${token.name}` : t('ui.api.token.add')}
      footer={<Button type="submit" form="token-form" loading={busy}>{t(failure ? 'ui.core.tryAgain' : token ? 'common.save' : 'ui.api.token.create')}</Button>}
    >
      <form id="token-form" noValidate onSubmit={(event) => { event.preventDefault(); void save(); }}>
        <fieldset disabled={busy} className="min-w-0 space-y-5">
          {!token && <Field label={t('ui.api.name')} hint={t('ui.api.token.nameHint')} value={name} maxLength={100} autoComplete="off" error={errors.name} onChange={(event) => { setErrors((now) => ({ ...now, name: undefined })); setName(event.target.value); }} />}
          <Checks label={t('ui.api.token.canRead')} options={group(false)} selected={scopes} onToggle={toggle} error={errors.scopes} />
          <Checks label={t('ui.api.token.canWrite')} options={group(true)} selected={scopes} onToggle={toggle} />
          <Expiry none={!!token} keep={token ? (token.expiresAt ? t('ui.api.expiresOn', { date: day(token.expiresAt) }) : t('ui.api.noExpiry')) : undefined} term={term} onChange={setTerm} error={errors.date} min={defaultTokenExpiresAtInputValue(new Date(Date.now() - 90 * 86_400_000)).slice(0, 10)} />
        </fieldset>
        <Failure text={failure} className="mt-5" />
      </form>
    </Sheet>
  );
}
