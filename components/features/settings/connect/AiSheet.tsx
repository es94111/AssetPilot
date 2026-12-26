'use client';

import { useEffect, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Sheet } from '@/components/ui/Sheet';
import { Switch } from '@/components/ui/Switch';
import { notifyDataChanged } from '@/lib/clientApi';
import { ledgerApi } from '@/lib/saveOnce';
import { Facts, Failure, useLast } from '../../plan/parts';
import { useSubmit } from '../../plan/useSubmit';
import { linkUrl, type AiLink } from './aiLinks';
import { defaultTokenExpiresAtInputValue } from '@/lib/apiIntegrationUi';
import { Checks } from './Checks';
import { Expiry } from './Expiry';
import { readTools } from './readTools';
import { expiryOf, useDay, useWhen } from './format';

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
  // 清單重讀之後就照新的顯示，別處剛改的才看得到。正在送出時讀到的可能是舊的，先不換。
  const sending = useRef(busy);
  useEffect(() => { sending.current = busy; });
  useEffect(() => { if (!sending.current) setWanted({}); }, [shown]);
  /** 自己勾過的查詢。沒動過的照清單上的，別處剛改的才不會被蓋回去。 */
  const [picked, setPicked] = useState<Record<string, boolean>>({});
  const allowed = (tool: string) => shown.readTools?.includes(tool) ?? true;
  const selected = readTools.map(({ value }) => value).filter((tool) => picked[tool] ?? allowed(tool));
  const [term, setTerm] = useState({ choice: 'keep', date: defaultTokenExpiresAtInputValue().slice(0, 10) });
  const changed = readTools.some(({ value }) => picked[value] !== undefined && picked[value] !== allowed(value));
  const invalid = term.choice === 'custom' && !(Date.parse(`${term.date}T23:59:59`) > Date.now());
  const save = async () => {
    if (invalid || busy) return;
    const done = await run(() => ledgerApi('').send('PATCH', linkUrl(shown), {
      ...(changed ? { readTools: selected } : {}),
      ...(term.choice === 'keep' ? {} : { expiresAt: expiryOf(term.choice, term.date, Date.now()) ?? null }),
    }));
    notifyDataChanged('mcp');
    if (done) onClose();
  };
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
      footer={<>
        {(changed || term.choice !== 'keep') && <Button type="button" disabled={invalid || busy} onClick={save}>{t('common.save')}</Button>}
        <Button type="button" variant="destructive" disabled={busy} onClick={() => onCut(shown)}>{t(shown.kind === 'oauth' ? 'ui.ai.cut.action' : 'ui.api.revoke')}</Button>
      </>}
    >
      <div className="space-y-6">
        <Facts items={[
          { label: t('ui.api.lastUsed'), value: shown.lastUsedAt ? when(shown.lastUsedAt) : t('ui.api.neverUsed') },
          { label: t(shown.kind === 'oauth' ? 'ui.ai.sheet.since' : 'ui.api.created'), value: when(shown.since) },
          { label: t('ui.api.expires'), value: shown.expiresAt ? day(shown.expiresAt) : t('ui.api.noExpiry') },
        ]} />
        <section aria-labelledby="ai-can">
          <h3 id="ai-can" className="type-section">{t('ui.ai.sheet.can')}</h3>
          <p className="type-sub py-2 text-text2">{t('ui.ai.sheet.readWhat')}</p>
          {permission('allowCreate', 'ui.ai.can.create', 'ui.ai.sheet.createHint')}
          {permission('allowUpdateNote', 'ui.ai.can.note', 'ui.ai.sheet.noteHint')}
          <Failure text={failure} className="mt-2" />
          <p className="type-sub mt-3 text-text2">{t('ui.ai.sheet.never')}</p>
        </section>
        <fieldset disabled={busy} className="space-y-4">
          <Expiry none term={term} onChange={setTerm} keep={shown.expiresAt ? t('ui.api.expiresOn', { date: day(shown.expiresAt) }) : t('ui.api.noExpiry')}
            min={defaultTokenExpiresAtInputValue(new Date(Date.now() - 90 * 86_400_000)).slice(0, 10)} error={invalid ? t('ui.api.needDate') : undefined} />
          <Checks label={t('ui.ai.sheet.read')} options={readTools} selected={selected}
            onToggle={(name) => setPicked((now) => ({ ...now, [name]: !(now[name] ?? allowed(name)) }))} />
        </fieldset>
      </div>
    </Sheet>
  );
}
