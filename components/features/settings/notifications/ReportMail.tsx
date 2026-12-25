'use client';

import { Pencil, Plus } from 'lucide-react';
import { useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, IconButton } from '@/components/ui/button';
import { Field, SelectField } from '@/components/ui/Field';
import { Segmented } from '@/components/ui/Segmented';
import { SkeletonRows } from '@/components/ui/Skeleton';
import { Switch } from '@/components/ui/Switch';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError } from '@/lib/clientApi';
import { newQueueId } from '@/lib/offlineQueueCore';
import { useHomeData } from '../../home/useHomeData';
import { Notice } from '../../plan/parts';
import { EditSheet } from '../shared/EditSheet';
import { StepUpError } from '../Reauth';
import { send, useAct } from '../shared/act';
import type { Confirmation } from '../shared/Confirm';
import { Group, Setting } from '../shared/list';
import { useWhen } from '../shared/when';
import { clock, describe, lastResult, WEEKDAYS, weekdayName, type Freq, type ReportSchedule } from './reports';

const API = '/api/user/report-schedules';

/** 定期寄送報表：每一封的開關、上次有沒有寄出，還有新增、修改與刪除。 */
export function ReportMail({ feed, onConfirm }: { feed: ReturnType<typeof useHomeData<ReportSchedule[]>>; onConfirm: (item: Confirmation) => void }) {
  const { t } = useT();
  const tn = (key: string, vars?: Record<string, string>) => t(`ui.settings.notify.${key}`, vars);
  const toast = useToast();
  const { when } = useWhen();
  const email = useHomeData<{ user?: { email?: string } }>('/api/auth/me').data?.user?.email;
  const { ledgers } = useActiveLedger();
  const act = useAct(feed.reload);
  const [wanted, setWanted] = useState<Record<string, boolean>>({});
  const [form, setForm] = useState<{ item: ReportSchedule | null; key: number; open: boolean }>({ item: null, key: 0, open: false });
  const edit = (item: ReportSchedule | null) => setForm({ item, key: Date.now(), open: true });
  const close = () => setForm((old) => ({ ...old, open: false }));

  const ledgerName = (id: string) => {
    if (id.startsWith('personal:')) return t('ledger.personal');
    const ledger = ledgers.find((one) => one.id === id);
    return ledger ? (ledger.isShared ? ledger.name : t('ledger.personal')) : ledgers.length ? tn('mailLost') : '';
  };
  const result = (item: ReportSchedule) => {
    const last = lastResult(item);
    if (last === 'never') return tn('mailNever');
    if (last === 'sending') return tn('mailSending');
    return last === 'sent' ? tn('mailSent', { when: when(item.lastRun) }) : <span className="font-medium text-warn">{tn('mailFail', { reason: tn(last) })}</span>;
  };
  const change = async (item: ReportSchedule, next: boolean) => {
    setWanted({ [item.id]: next });
    if (await act.run(() => send('PUT', `${API}/${encodeURIComponent(item.id)}`, next ? { enabled: true, notifyEmail: true } : { enabled: false }))) {
      toast(tn(next ? 'mailOn' : 'mailOff'), 'success');
      feed.reload();
    } else setWanted({});
  };
  const remove = (item: ReportSchedule) => {
    close();
    onConfirm({
      title: tn('mailDeleteTitle'), name: describe(t, item), detail: ledgerName(item.ledgerId), action: tn('mailDelete'), danger: true, effects: [tn('mailDeleteEffect'), tn('mailDeleteKeep')],
      run: () => send('DELETE', `${API}/${encodeURIComponent(item.id)}`).catch((reason) => { if (!(reason instanceof ApiResponseError && reason.status === 404)) throw reason; }),
      done: tn('mailDeleted'), onDone: feed.reload, onUnsure: feed.reload, focusAfter: 'report-mail',
    });
  };
  const items = feed.data;
  return (
    <>
      <Group
        id="report-mail" title={tn('mail')} hint={tn('mailHint', { email: email || tn('mailMine') })}
        foot={!items ? (feed.error
          ? <Notice role="alert" action={<Button type="button" variant="outline" size="sm" onClick={feed.reload}>{t('ui.core.tryAgain')}</Button>}>{tn('mailUnread')}</Notice>
          : <SkeletonRows count={1} />) : (
          <>
            <StepUpError flush error={act.error} />
            <Button type="button" variant="outline" className="justify-self-start" onClick={() => edit(null)}><Plus aria-hidden="true" strokeWidth={1.75} />{tn('mailAdd')}</Button>
          </>
        )}
      >
        {items && (items.length ? items.map((item) => (
          <li key={item.id}>
            <div className="ui-row flex min-h-row-phone items-center gap-2 desktop:min-h-row-desktop">
              <Switch
                className="min-w-0 flex-1" label={describe(t, item)} hint={<>{ledgerName(item.ledgerId)}<br />{result(item)}</>}
                checked={wanted[item.id] ?? item.enabled} disabled={act.busy} onChange={(next) => change(item, next)}
              />
              <IconButton label={tn('mailEditName', { name: describe(t, item) })} icon={<Pencil strokeWidth={1.75} />} className="-me-2.5" onClick={() => edit(item)} />
            </div>
          </li>
        )) : <Setting name={tn('mailNone')} hint={tn('mailNoneHint')} />)}
      </Group>
      <ReportSheet key={form.key} open={form.open} item={form.item} onClose={close} onSaved={feed.reload} onDelete={remove} />
    </>
  );
}

function ReportSheet({ open, item, onClose, onSaved, onDelete }: {
  open: boolean; item: ReportSchedule | null; onClose: () => void; onSaved: () => void; onDelete: (item: ReportSchedule) => void;
}) {
  const { t } = useT();
  const tn = (key: string, vars?: Record<string, number>) => t(`ui.settings.notify.${key}`, vars);
  const toast = useToast();
  const act = useAct(onSaved);
  const { ledgers, activeId } = useActiveLedger();
  const writable = ledgers.filter((ledger) => ledger.role !== 'viewer');
  const [freq, setFreq] = useState<Freq>(item?.freq ?? 'monthly');
  const [weekday, setWeekday] = useState(item?.weekday ?? 1);
  const [day, setDay] = useState(item?.dayOfMonth ?? 1);
  const [time, setTime] = useState(item ? clock(item) : '09:00');
  const [picked, setPicked] = useState(item?.ledgerId ?? '');
  const [ref] = useState(newQueueId); // 沒收到回應再按一次時用同一個，才不會變兩封
  const personal = writable.find((ledger) => ledger.isPersonal);
  const known = (id: string) => writable.find((ledger) => ledger.id === id)?.id;
  // 舊的排程寫 personal:<帳號>，和清單裡的個人帳本是同一本。
  const ledgerId = known(picked) ?? (picked.startsWith('personal:') || !known(activeId) ? personal?.id : known(activeId)) ?? '';
  const save = async () => {
    const [hour, minute] = (time || '09:00').split(':').map(Number);
    const body = { freq, hour, minute, weekday, dayOfMonth: day, ledgerId };
    const change = (id: string) => send('PUT', `${API}/${encodeURIComponent(id)}`, body);
    const add = async () => {
      const reply = await send('POST', API, { ...body, notifyEmail: true, enabled: true, clientRef: ref });
      if (reply?.inserted === false) await change(reply.id); // 上次其實有存到，換成現在的內容
    };
    if (!await act.run(() => (item ? change(item.id) : add()))) return;
    toast(tn('mailSaved'), 'success');
    onClose();
    onSaved();
  };
  return (
    <EditSheet
      open={open} title={tn(item ? 'mailEdit' : 'mailAdd')} description={tn('mailBody')} act={act} onClose={onClose} onSubmit={save}
      danger={item ? { label: tn('mailDelete'), onClick: () => onDelete(item) } : undefined}
    >
      <Segmented label={tn('freq')} value={freq} onChange={setFreq} options={(['daily', 'weekly', 'monthly'] as const).map((value) => ({ value, label: tn(value) }))} className="justify-self-start" />
      {freq === 'weekly' && <SelectField label={tn('weekday')} value={weekday} onChange={(event) => setWeekday(Number(event.target.value))} options={WEEKDAYS.map((value) => ({ value, label: weekdayName(t, value) }))} />}
      {freq === 'monthly' && (
        <SelectField label={tn('monthDay')} value={day} onChange={(event) => setDay(Number(event.target.value))} options={[...Array.from({ length: 28 }, (_, i) => ({ value: i + 1, label: tn('dayOf', { day: i + 1 }) })), { value: 0, label: tn('lastDay') }]} />
      )}
      <Field type="time" label={tn('time')} value={time} required onChange={(event) => setTime(event.target.value)} />
      <SelectField label={tn('ledger')} value={ledgerId} onChange={(event) => setPicked(event.target.value)} options={writable.map((ledger) => ({ value: ledger.id, label: ledger.isShared ? ledger.name : t('ledger.personal') }))} />
    </EditSheet>
  );
}
