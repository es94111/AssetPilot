'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field } from '@/components/ui/Field';
import { Sheet } from '@/components/ui/Sheet';
import { useToast } from '@/components/ui/Toast';
import { defaultWebhookEvents, intersectKnown, toggleOption, WEBHOOK_EVENT_OPTIONS, type WebhookEvent } from '@/lib/apiIntegrationUi';
import { notifyDataChanged } from '@/lib/clientApi';
import { isUnsure, ledgerApi, Refused } from '@/lib/saveOnce';
import { Failure } from '../../plan/parts';
import { useSubmit } from '../../plan/useSubmit';
import { Checks } from './Checks';
import { createSecretOnce } from './createSecret';
import { HOOKS_URL, type Subscription } from './Webhooks';

const ALL = WEBHOOK_EVENT_OPTIONS.map(({ value }) => value);
const WORDS: Record<WebhookEvent, string> = { 'transaction.created': 'ui.api.hook.created', 'transaction.updated': 'ui.api.hook.updated', 'transaction.deleted': 'ui.api.hook.deleted' };

/** 新增或修改 Webhook。每次打開都用新的 key。 */
export function WebhookForm({ open, item, onClose, onCreated }: { open: boolean; item: Subscription | null; onClose: () => void; onCreated: (secret: string) => void }) {
  const { t } = useT();
  const show = useToast();
  const { busy, failure, run } = useSubmit();
  const [create] = useState(() => createSecretOnce<Subscription, { secret: string }>({
    api: ledgerApi(''), url: HOOKS_URL, secretOf: ({ secret }) => secret, rows: (reply) => reply.subscriptions ?? [], matches: (row, body) => row.url === body.url,
  }));
  const [url, setUrl] = useState(item?.url ?? '');
  const [events, setEvents] = useState<WebhookEvent[]>(() => (item ? intersectKnown(item.events, ALL) : defaultWebhookEvents()));
  const [errors, setErrors] = useState<{ url?: string; events?: string }>({});

  async function save() {
    let address = url.trim();
    const found: typeof errors = {};
    if (!address) found.url = t('ui.api.hook.needUrl');
    else if (!/^https:\/\//i.test(address) || !URL.canParse(address)) found.url = t('ui.api.hook.badUrl');
    else address = new URL(address).href;
    if (!events.length) found.events = t('ui.api.hook.needEvent');
    setErrors(found);
    if (Object.keys(found).length) return;
    let secret = '';
    const done = await run(async () => {
      try {
        if (item) {
          // 只送改過的，才不會蓋掉別處剛改的。
          const patch = { ...(address !== item.url ? { url: address } : {}), ...(events.join() !== intersectKnown(item.events, ALL).join() ? { events } : {}) };
          if (Object.keys(patch).length) await ledgerApi('').send('PATCH', `${HOOKS_URL}/${encodeURIComponent(item.id)}`, patch);
        } else ({ secret } = await create({ url: address, events }));
      } catch (error) {
        throw !item && isUnsure(error) && navigator.onLine ? new Refused(t('ui.api.lost')) : error;
      } finally {
        notifyDataChanged('webhooks');
      }
    });
    if (!done) return;
    onClose();
    if (item) show(t('ui.api.hook.saved'), 'success');
    else onCreated(secret);
  }

  return (
    <Sheet
      open={open} onOpenChange={(next) => { if (!next && !busy) onClose(); }} title={t(item ? 'ui.api.hook.edit' : 'ui.api.hook.add')}
      footer={<Button type="submit" form="webhook-form" loading={busy}>{t(failure ? 'ui.core.tryAgain' : item ? 'ui.plan.saveChanges' : 'ui.api.hook.create')}</Button>}
    >
      <form id="webhook-form" noValidate onSubmit={(event) => { event.preventDefault(); void save(); }}>
        <fieldset disabled={busy} className="min-w-0 space-y-5">
          <Field
            type="url" inputMode="url" label={t('ui.api.hook.url')} hint={t('ui.api.hook.urlHint')} placeholder="https://" value={url} maxLength={2048} autoComplete="off" autoCapitalize="none" spellCheck={false}
            error={errors.url} onChange={(event) => { setErrors((now) => ({ ...now, url: undefined })); setUrl(event.target.value); }}
          />
          <Checks
            label={t('ui.api.hook.events')} selected={events} error={errors.events} options={ALL.map((value) => ({ value, label: t(WORDS[value]) }))}
            onToggle={(event) => { setErrors((now) => ({ ...now, events: undefined })); setEvents((now) => toggleOption(now, event, ALL)); }}
          />
        </fieldset>
        <Failure text={failure} className="mt-5" />
      </form>
    </Sheet>
  );
}
