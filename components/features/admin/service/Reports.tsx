'use client';

import { Plus } from 'lucide-react';
import { useState } from 'react';
import { useHomeData } from '@/components/features/home/useHomeData';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { EmptyState } from '@/components/ui/EmptyState';
import { Presence } from '@/components/ui/Presence';
import { Sheet } from '@/components/ui/Sheet';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError } from '@/lib/clientApi';
import type { SectionProps } from '../AdminClient';
import { send, useAction } from '../api';
import { API, summaryFailed, type EmailProviders, type Schedule, type User } from '../data';
import { ConfirmDialog, Failure, Loaded, Note, Values } from '../parts';
import { More, PAGE, Records, type Column } from '../Records';
import { useAdminTime } from '../time';
import { ReportForm } from './ReportForm';
import { summaryBody } from './summary';

interface RunResult { status: string; reason?: string; channels?: string[] }

/** 每天、每週、每月五點：`每週一 09:00`、`每月最後一天 09:00`。 */
export function useScheduleText() {
  const { t } = useT();
  return ({ freq, weekday, dayOfMonth, hour, minute }: Pick<Schedule, 'freq' | 'weekday' | 'dayOfMonth' | 'hour' | 'minute'>) => {
    const time = `${String(hour).padStart(2, '0')}:${String(minute ?? 0).padStart(2, '0')}`;
    if (freq === 'weekly') return t('ui.admin.reports.weekly', { day: t(`ui.admin.weekday.${weekday}`), time });
    if (freq === 'monthly') return dayOfMonth ? t('ui.admin.reports.monthly', { day: dayOfMonth, time }) : t('ui.admin.reports.monthEnd', { time });
    return t('ui.admin.reports.daily', { time });
  };
}

/** 定期把收支報表寄給使用者。新增、停用、馬上寄一次、刪除。 */
export function ReportsSection({ canWrite }: SectionProps) {
  const { t } = useT();
  const { when } = useAdminTime();
  const toast = useToast();
  const text = useScheduleText();
  const list = useHomeData<Schedule[]>(API.schedules), users = useHomeData<User[]>(API.users), email = useHomeData<EmailProviders>(API.email);
  const [adding, setAdding] = useState(false);
  const [shown, setShown] = useState(PAGE);
  const [opened, setOpened] = useState('');
  const [asking, setAsking] = useState<Schedule | null>(null);
  const [result, setResult] = useState<{ tone: 'good' | 'warn' | 'bad'; text: string } | null>(null);
  const { busy, failure, run, clear } = useAction(list.reload);

  const who = (item: Schedule) => users.data?.find((user) => user.id === item.userId)?.email ?? (users.data ? t('ui.admin.reports.gone') : '…');
  const state = (item: Schedule) => (!item.notifyEmail ? t('ui.admin.reports.oldChannel') : t(item.enabled ? 'ui.admin.reports.on' : 'ui.admin.reports.paused'));
  const last = (item: Schedule) => (item.lastSummary ? summaryBody(item.lastSummary) : t('ui.admin.reports.neverSent'));
  const mark = (item: Schedule, content: string) => (summaryFailed(item.lastSummary) ? <span className="font-semibold text-danger">{content}</span> : content);
  const item = list.data?.find((one) => one.id === opened);
  const noMail = !!email.data && !email.data.primary && !email.data.fallback;

  const update = (target: Schedule, body: Partial<Schedule>, done: string) => run('update', async () => {
    await send('PUT', `${API.schedules}/${encodeURIComponent(target.id)}`, body);
    toast(done, 'success');
  });
  const sendNow = (target: Schedule) => run('send', async () => {
    setResult(null);
    const reply: RunResult = await send('POST', `${API.schedules}/${encodeURIComponent(target.id)}/run-now`, undefined, 0);
    const detail = reply.channels?.join('、') || reply.reason || '';
    const [tone, key] = ({ completed: ['good', 'sent'], partial: ['warn', 'partly'], failed: ['bad', 'failed'], already_running: ['warn', 'sending'], not_found: ['bad', 'missing'], disabled: ['warn', 'disabled'] } as const)[reply.status] ?? (['warn', 'skipped'] as const);
    setResult({ tone, text: t(`ui.admin.reports.result.${key}`, { detail, email: who(target) }) });
  });
  const remove = () => run('delete', async () => {
    if (!asking) return;
    // 別處已經刪掉的也算刪好了。
    await send('DELETE', `${API.schedules}/${encodeURIComponent(asking.id)}`).catch((error) => { if (!(error instanceof ApiResponseError && error.status === 404)) throw error; });
    setAsking(null);
    toast(t('ui.admin.reports.deleted'), 'success');
  });

  const columns: Column<Schedule>[] = [
    { head: t('ui.admin.reports.to'), cell: who }, { head: t('ui.admin.reports.when'), cell: text }, { head: t('ui.admin.reports.state'), cell: state },
    { head: t('ui.admin.reports.lastAt'), cell: (one) => when(one.lastRun) }, { head: t('ui.admin.reports.lastResult'), cell: (one) => mark(one, last(one)) },
  ];
  const open = (one: Schedule) => { clear(); setResult(null); setOpened(one.id); };
  const add = <Button type="button" onClick={() => setAdding(true)} disabled={!users.data}><Plus aria-hidden="true" />{t('ui.admin.reports.add')}</Button>;
  return (
    <>
      {noMail && <Note tone="warn">{t('ui.admin.reports.noMail')}</Note>}
      <Card padded={false} aria-label={t('ui.admin.sections.reports')} className="grid grid-cols-1 gap-3 pt-4">
        <div className="flex flex-wrap items-center justify-between gap-3 px-4 desktop:px-6">
          <h3 className="type-section">{t('ui.admin.reports.list')}</h3>
          {canWrite && !!list.data?.length && add}
        </div>
        <div className={list.data ? undefined : 'px-4 pb-4 desktop:px-6'}>
          <Loaded from={list} lines={4}>
            {(rows) => (rows.length ? (
              <>
                <Records
                  label={t('ui.admin.reports.list')} rows={rows.slice(0, shown)} columns={columns} keyOf={(one) => one.id} onOpen={open} empty={{ title: '' }}
                  line={(one) => ({ title: who(one), detail: <>{text(one)}{summaryFailed(one.lastSummary) && <b className="font-semibold text-danger">・{t('ui.admin.reports.lastFailed')}</b>}</>, aside: state(one) })}
                />
                <More shown={shown} total={rows.length} onMore={() => setShown(shown + PAGE)} unit="records" />
              </>
            ) : <EmptyState compact title={t('ui.admin.reports.none')} hint={t('ui.admin.reports.noneHint')} action={canWrite && add} />)}
          </Loaded>
        </div>
      </Card>
      <Presence>{item && (
        <Sheet
          open onOpenChange={(next) => { if (!next && !busy) setOpened(''); }} title={<span className="[overflow-wrap:anywhere]">{who(item)}</span>} description={text(item)}
          footer={canWrite && (
            <>
              <Button type="button" variant="ghost" className="text-danger hover:bg-danger-soft hover:text-danger tablet:me-auto" disabled={!!busy} onClick={() => { clear(); setAsking(item); setOpened(''); }}>{t('ui.plan.delete')}</Button>
              {item.notifyEmail
                ? <Button type="button" variant="outline" disabled={!!busy} onClick={() => update(item, { enabled: !item.enabled }, t(item.enabled ? 'ui.admin.reports.nowPaused' : 'ui.admin.reports.nowOn'))}>{t(item.enabled ? 'ui.recurring.pause' : 'ui.recurring.resume')}</Button>
                : <Button type="button" variant="outline" disabled={!!busy} onClick={() => update(item, { notifyEmail: true }, t('ui.admin.reports.nowEmail'))}>{t('ui.admin.reports.useEmail')}</Button>}
              {item.enabled && item.notifyEmail && !noMail && <Button type="button" loading={busy === 'send'} disabled={!!busy && busy !== 'send'} onClick={() => sendNow(item)}>{t('ui.admin.reports.sendNow')}</Button>}
            </>
          )}
        >
          <div className="grid gap-4">
            <Values items={[
              { label: t('ui.admin.reports.state'), value: state(item) }, { label: t('ui.admin.reports.lastAt'), value: when(item.lastRun) }, { label: t('ui.admin.reports.lastResult'), value: mark(item, last(item)) },
            ]} />
            <p className="type-sub text-text2">{t(item.freq === 'monthly' ? 'ui.admin.reports.monthlyNote' : 'ui.admin.reports.zoneNote')}</p>
            {busy === 'send' && <p role="status" className="type-body text-text2">{t('ui.admin.email.sending')}</p>}
            {result && <Note tone={result.tone} role={result.tone === 'bad' ? 'alert' : 'status'}>{result.text}</Note>}
            <Failure failure={failure?.text} />
          </div>
        </Sheet>
      )}</Presence>
      <Presence>{asking && (
        <ConfirmDialog
          title={t('ui.admin.reports.deleteAsk')} description={t('ui.plan.noUndo')} subject={<>{who(asking)}<span className="type-sub block font-normal text-text2">{text(asking)}</span></>}
          effects={[t('ui.admin.reports.deleteStop'), t('ui.admin.reports.deleteKeep')]} action={t('ui.admin.reports.deleteGo')} busy={!!busy} failure={failure?.text} onClose={() => setAsking(null)} onConfirm={remove}
        />
      )}</Presence>
      <Presence>{adding && users.data && <ReportForm users={users.data} existing={list.data ?? []} onClose={() => setAdding(false)} onSaved={() => { setAdding(false); list.reload(); }} onUnsure={list.reload} />}</Presence>
    </>
  );
}
