'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field } from '@/components/ui/Field';
import { Sheet } from '@/components/ui/Sheet';
import { API_TOKEN_SCOPE_OPTIONS, defaultApiTokenScopes, defaultTokenExpiresAtInputValue, toggleOption, type ApiTokenScope } from '@/lib/apiIntegrationUi';
import { notifyDataChanged } from '@/lib/clientApi';
import { isUnsure, ledgerApi, Refused } from '@/lib/saveOnce';
import { Failure } from '../../plan/parts';
import { useSubmit } from '../../plan/useSubmit';
import { Checks } from './Checks';
import { createSecretOnce } from './createSecret';
import { Expiry } from './Expiry';
import { expiryOf } from './format';
import type { ApiToken } from './Tokens';

const ALL = API_TOKEN_SCOPE_OPTIONS.map(({ value }) => value);
type Errors = { name?: string; scopes?: string; date?: string };

/** 新增權杖。每次打開都用新的 key，預設期限才會從現在算起。 */
export function TokenForm({ open, onClose, onCreated }: { open: boolean; onClose: () => void; onCreated: (secret: string) => void }) {
  const { t } = useT();
  const { busy, failure, run } = useSubmit();
  const [create] = useState(() => createSecretOnce<ApiToken, { secret: string }>({
    api: ledgerApi(''), url: '/api/user/api-tokens', secretOf: ({ secret }) => secret,
    rows: (reply) => (reply.tokens ?? []).filter(({ status }: ApiToken) => status === 'active'), matches: (row, body) => row.name === body.name && !row.lastUsedAt,
  }));
  const [name, setName] = useState('');
  const [scopes, setScopes] = useState<ApiTokenScope[]>(defaultApiTokenScopes);
  const [term, setTerm] = useState(() => ({ choice: '90', date: defaultTokenExpiresAtInputValue().slice(0, 10) }));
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
        ({ secret } = await create({ name: name.trim(), scopes, expiresAt: expiryOf(term.choice, term.date, now) }));
      } catch (error) {
        throw isUnsure(error) && navigator.onLine ? new Refused(t('ui.api.lost')) : error;
      } finally {
        notifyDataChanged('api-tokens');
      }
    });
    if (!done) return;
    onClose();
    onCreated(secret);
  }
  const group = (write: boolean) => API_TOKEN_SCOPE_OPTIONS.filter(({ value }) => value.endsWith(':read') !== write).map(({ value, labelKey }) => ({ value, label: t(labelKey) }));
  const toggle = (scope: ApiTokenScope) => { setErrors((now) => ({ ...now, scopes: undefined })); setScopes((now) => toggleOption(now, scope, ALL)); };

  return (
    <Sheet
      open={open} onOpenChange={(next) => { if (!next && !busy) onClose(); }} title={t('ui.api.token.add')}
      footer={<Button type="submit" form="token-form" loading={busy}>{t(failure ? 'ui.core.tryAgain' : 'ui.api.token.create')}</Button>}
    >
      <form id="token-form" noValidate onSubmit={(event) => { event.preventDefault(); void save(); }}>
        <fieldset disabled={busy} className="min-w-0 space-y-5">
          <Field label={t('ui.api.name')} hint={t('ui.api.token.nameHint')} value={name} maxLength={100} autoComplete="off" error={errors.name} onChange={(event) => { setErrors((now) => ({ ...now, name: undefined })); setName(event.target.value); }} />
          <Checks label={t('ui.api.token.canRead')} options={group(false)} selected={scopes} onToggle={toggle} error={errors.scopes} />
          <Checks label={t('ui.api.token.canWrite')} options={group(true)} selected={scopes} onToggle={toggle} />
          <Expiry term={term} onChange={setTerm} error={errors.date} min={defaultTokenExpiresAtInputValue(new Date(Date.now() - 90 * 86_400_000)).slice(0, 10)} />
        </fieldset>
        <Failure text={failure} className="mt-5" />
      </form>
    </Sheet>
  );
}
