'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field } from '@/components/ui/Field';
import { Sheet } from '@/components/ui/Sheet';
import { defaultTokenExpiresAtInputValue } from '@/lib/apiIntegrationUi';
import { notifyDataChanged } from '@/lib/clientApi';
import { isUnsure, ledgerApi, Refused } from '@/lib/saveOnce';
import { Failure } from '../../plan/parts';
import { useSubmit } from '../../plan/useSubmit';
import { CREDENTIALS_URL, type Credential } from './aiLinks';
import { createSecretOnce } from './createSecret';
import { Expiry } from './Expiry';
import { expiryOf } from './format';

/** 新增個人憑證。新的憑證只能看，要多給權限另外打開。每次打開都用新的 key。 */
export function CredentialForm({ open, onClose, onCreated }: { open: boolean; onClose: () => void; onCreated: (token: string) => void }) {
  const { t } = useT();
  const { busy, failure, run } = useSubmit();
  const [create] = useState(() => createSecretOnce<Credential, { token: string }>({
    api: ledgerApi(''), url: CREDENTIALS_URL, secretOf: ({ token }) => token,
    rows: (reply) => (reply.credentials ?? []).filter(({ status }: Credential) => status === 'active'), matches: (row, body) => row.name === body.name && !row.lastUsedAt,
  }));
  const [name, setName] = useState('');
  const [term, setTerm] = useState(() => ({ choice: '90', date: defaultTokenExpiresAtInputValue().slice(0, 10) }));
  const [errors, setErrors] = useState<{ name?: string; date?: string }>({});

  async function save() {
    const found: typeof errors = {}, now = Date.now();
    if (!name.trim()) found.name = t('ui.api.needName');
    if (term.choice === 'custom' && !(Date.parse(`${term.date}T23:59:59`) > now)) found.date = t('ui.api.needDate');
    setErrors(found);
    if (Object.keys(found).length) return;
    let token = '';
    const done = await run(async () => {
      try {
        ({ token } = await create({ name: name.trim(), expiresAt: expiryOf(term.choice, term.date, now) }));
      } catch (error) {
        throw isUnsure(error) && navigator.onLine ? new Refused(t('ui.api.lost')) : error;
      } finally {
        notifyDataChanged('mcp');
      }
    });
    if (!done) return;
    onClose();
    onCreated(token);
  }

  return (
    <Sheet
      open={open} onOpenChange={(next) => { if (!next && !busy) onClose(); }} title={t('ui.ai.pat.add')}
      footer={<Button type="submit" form="credential-form" loading={busy}>{t(failure ? 'ui.core.tryAgain' : 'ui.ai.pat.create')}</Button>}
    >
      <form id="credential-form" noValidate onSubmit={(event) => { event.preventDefault(); void save(); }}>
        <fieldset disabled={busy} className="min-w-0 space-y-5">
          <Field label={t('ui.api.name')} hint={t('ui.ai.pat.nameHint')} value={name} maxLength={100} autoComplete="off" error={errors.name} onChange={(event) => { setErrors((now) => ({ ...now, name: undefined })); setName(event.target.value); }} />
          <Expiry none term={term} onChange={setTerm} error={errors.date} min={defaultTokenExpiresAtInputValue(new Date(Date.now() - 90 * 86_400_000)).slice(0, 10)} />
        </fieldset>
        <Failure text={failure} className="mt-5" />
      </form>
    </Sheet>
  );
}
