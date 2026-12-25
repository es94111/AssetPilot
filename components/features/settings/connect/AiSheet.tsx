'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Sheet } from '@/components/ui/Sheet';
import { Switch } from '@/components/ui/Switch';
import { notifyDataChanged } from '@/lib/clientApi';
import { ledgerApi } from '@/lib/saveOnce';
import { Facts, Failure, useLast } from '../../plan/parts';
import { useSubmit } from '../../plan/useSubmit';
import { linkUrl, type AiLink } from './aiLinks';
import { useDay, useWhen } from './format';

type Permission = 'allowCreate' | 'allowUpdateNote';
interface Props { item: AiLink | null; onClose: () => void; onCut: (item: AiLink) => void }

/** 一個 AI 工具能做什麼。開關按了馬上生效。 */
export function AiSheet(props: Props) {
  const shown = useLast(props.item);
  return shown ? <Panel key={shown.key} {...props} shown={shown} /> : null;
}

function Panel({ item, shown, onClose, onCut }: Props & { shown: AiLink }) {
  const { t } = useT();
  const when = useWhen(), day = useDay();
  const { busy, failure, run } = useSubmit();
  const [wanted, setWanted] = useState<Partial<Record<Permission, boolean>>>({});
  const toggle = async (key: Permission, next: boolean) => {
    setWanted((now) => ({ ...now, [key]: next }));
    const done = await run(() => ledgerApi('').send('PATCH', linkUrl(shown), { [key]: next }));
    // 成功時留著選好的樣子，等清單更新；沒成功就回到清單上的樣子。
    if (!done) setWanted((now) => ({ ...now, [key]: undefined }));
    notifyDataChanged('mcp');
  };
  const permission = (key: Permission, label: string, hint: string) => <Switch label={t(label)} hint={t(hint)} checked={wanted[key] ?? shown[key]} disabled={busy} onChange={(next) => toggle(key, next)} />;
  return (
    <Sheet
      open={item !== null} onOpenChange={(open) => { if (!open && !busy) onClose(); }} title={<span className="[overflow-wrap:anywhere]">{shown.name}</span>} description={shown.kind === 'pat' ? t('ui.ai.list.personal') : undefined}
      footer={<Button type="button" variant="destructive" disabled={busy} onClick={() => onCut(shown)}>{t(shown.kind === 'oauth' ? 'ui.ai.cut.action' : 'ui.api.revoke')}</Button>}
    >
      <div className="space-y-6">
        <Facts items={[
          { label: t('ui.api.lastUsed'), value: shown.lastUsedAt ? when(shown.lastUsedAt) : t('ui.api.neverUsed') },
          { label: t(shown.kind === 'oauth' ? 'ui.ai.sheet.since' : 'ui.api.created'), value: when(shown.since) },
          ...(shown.kind === 'pat' ? [{ label: t('ui.api.expires'), value: shown.expiresAt ? day(shown.expiresAt) : t('ui.api.noExpiry') }] : []),
        ]} />
        <section aria-labelledby="ai-can">
          <h3 id="ai-can" className="type-section">{t('ui.ai.sheet.can')}</h3>
          <div className="py-2"><p className="type-row">{t('ui.ai.sheet.read')}</p><p className="type-sub text-text2">{t('ui.ai.sheet.readWhat')}</p></div>
          {permission('allowCreate', 'ui.ai.can.create', 'ui.ai.sheet.createHint')}
          {permission('allowUpdateNote', 'ui.ai.can.note', 'ui.ai.sheet.noteHint')}
          <Failure text={failure} className="mt-2" />
          <p className="type-sub mt-3 text-text2">{t('ui.ai.sheet.never')}</p>
        </section>
      </div>
    </Sheet>
  );
}
