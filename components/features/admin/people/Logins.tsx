'use client';

import { Download, Trash2 } from 'lucide-react';
import { useMemo, useState } from 'react';
import { useHomeData } from '@/components/features/home/useHomeData';
import { downloadCsv } from '@/components/features/transactions/list/exportCsv';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Field, SelectField } from '@/components/ui/Field';
import { Presence } from '@/components/ui/Presence';
import { Segmented } from '@/components/ui/Segmented';
import { Sheet } from '@/components/ui/Sheet';
import { useToast } from '@/components/ui/Toast';
import type { SectionProps } from '../AdminClient';
import { send, useAction } from '../api';
import { API, type Login } from '../data';
import { ConfirmDialog, Loaded, Values } from '../parts';
import { Filters, More, PAGE, Records, type Column } from '../Records';
import { useAdminTime } from '../time';
import { canDelete, filterCount, filterLogins, loginPeople, loginsCsv, NO_FILTER, type LoginFilter } from './loginRows';

type Scope = 'all' | 'mine';
/** 伺服器一次最多給 500 筆、刪 500 筆。 */
const SERVER_LIMIT = 500;

/** 登入紀錄：所有人的登入與失敗，或自己以管理員身分登入的紀錄。 */
export function LoginsSection({ canWrite }: SectionProps) {
  const [scope, setScope] = useState<Scope>('all');
  // 換一種紀錄就重新開始，選取與篩選都不能留著。
  return <LoginList key={scope} scope={scope} setScope={setScope} canWrite={canWrite} />;
}

function useNames() {
  const { t } = useT();
  const named = (group: string, key: string) => { const path = `ui.admin.logins.${group}.${key.replace(/[^a-z0-9]+/gi, '_').toLowerCase()}`, text = t(path); return text === path ? key : text; };
  return {
    how: (log: Login) => named('method', log.loginMethod || 'other'),
    place: (log: Login) => (log.country && log.country !== '-' ? log.country : '—'),
    result: (log: Login) => t(log.isSuccess === false ? 'ui.admin.logins.failed' : 'ui.admin.logins.ok'),
    reason: (log: Login) => (log.isSuccess === false && log.failureReason ? named('reason', log.failureReason.startsWith('integrity_') ? 'integrity' : log.failureReason) : ''),
  };
}

function LoginList({ scope, setScope, canWrite }: { scope: Scope; setScope: (scope: Scope) => void; canWrite: boolean }) {
  const { t } = useT();
  const { when, exact, timezone } = useAdminTime();
  const toast = useToast();
  const names = useNames();
  const mine = scope === 'mine';
  const list = useHomeData<{ logs: Login[] }>(mine ? API.ownLogins : API.logins);
  const [filter, setFilter] = useState(NO_FILTER);
  const [shown, setShown] = useState(PAGE);
  const [picked, setPicked] = useState<ReadonlySet<string>>(new Set());
  const [opened, setOpened] = useState<Login | null>(null);
  const [asking, setAsking] = useState<Login[] | null>(null);
  const { busy, failure, run, clear } = useAction(list.reload);

  const logs = useMemo(() => list.data?.logs ?? [], [list.data]);
  const people = useMemo(() => loginPeople(logs), [logs]);
  const rows = useMemo(() => filterLogins(logs, filter, timezone), [logs, filter, timezone]);
  // 選取的只算現在看得到的條件裡、而且還在的那些，確認視窗寫幾筆就刪幾筆。
  const chosen = rows.filter((log) => picked.has(log.id));
  const change = (patch: Partial<LoginFilter>) => { setFilter({ ...filter, ...patch }); setPicked(new Set()); setShown(PAGE); };

  const remove = () => run('delete', async () => {
    if (!asking) return;
    const ids = asking.map((log) => log.id);
    const { deleted } = ids.length === 1
      ? await send('DELETE', `${API.logins}/${encodeURIComponent(ids[0])}`)
      : await send('POST', `${API.logins}/batch-delete`, { ids, confirm: 'DELETE_LOGIN_AUDIT_LOGS' });
    toast(t('ui.admin.logins.deleted', { count: deleted || 0 }), 'success');
    setAsking(null);
    setPicked(new Set());
  });

  const who = (log: Login) => log.email || t('ui.admin.logins.nobody');
  const columns: Column<Login>[] = [
    { head: t('ui.admin.logins.time'), cell: (log) => when(log.loginAt) },
    ...(mine ? [] : [
      { head: t('ui.admin.users.who'), cell: (log: Login) => who(log) },
      { head: t('ui.admin.logins.result'), cell: (log: Login) => <span className={log.isSuccess === false ? 'font-semibold text-danger' : undefined}>{names.result(log)}{names.reason(log) && `・${names.reason(log)}`}</span> },
    ]),
    { head: t('ui.admin.logins.how'), cell: names.how },
    { head: t('ui.admin.logins.ip'), cell: (log) => log.ipAddress },
    { head: t('ui.admin.logins.place'), cell: names.place },
    { head: t('ui.admin.logins.device'), cell: (log) => log.device || '—' },
  ];

  return (
    <>
      <Card padded={false} aria-label={t('ui.admin.sections.logins')} className="grid grid-cols-1 gap-3 pt-4">
        <div className="flex flex-wrap items-center justify-between gap-3 px-4 desktop:px-6">
          <Segmented label={t('ui.admin.logins.whose')} value={scope} onChange={setScope} options={[{ value: 'all', label: t('ui.admin.logins.everyone') }, { value: 'mine', label: t('ui.admin.logins.mine') }]} />
          {canWrite && !mine && <Button type="button" variant="outline" disabled={!rows.length} onClick={() => downloadCsv(`\ufeff${loginsCsv(rows, exact)}`, `login-audit-${Date.now()}.csv`)}><Download aria-hidden="true" strokeWidth={1.75} />{t('ui.admin.records.export')}</Button>}
        </div>
        {!mine && (
          <Filters count={filterCount(filter)} onClear={() => change(NO_FILTER)} result={list.data ? t('ui.admin.records.found', { count: rows.length }) : ''}>
            <SelectField label={t('ui.admin.logins.person')} value={filter.email} onChange={(event) => change({ email: event.target.value })} options={[{ value: '', label: t('ui.admin.logins.everyone') }, ...people]} />
            <SelectField label={t('ui.admin.logins.result')} value={filter.failed ? 'failed' : ''} onChange={(event) => change({ failed: event.target.value === 'failed' })} options={[{ value: '', label: t('ui.admin.records.anyResult') }, { value: 'failed', label: t('ui.admin.logins.onlyFailed') }]} />
            <Field type="date" label={t('ui.admin.records.from')} value={filter.from} max={filter.to || undefined} onChange={(event) => change({ from: event.target.value })} />
            <Field type="date" label={t('ui.admin.records.to')} value={filter.to} min={filter.from || undefined} onChange={(event) => change({ to: event.target.value })} />
          </Filters>
        )}
        <div className={list.data ? undefined : 'px-4 pb-4 desktop:px-6'}>
          <Loaded from={list} lines={6}>
            {() => (
              <>
                <Records
                  label={t(mine ? 'ui.admin.logins.listMine' : 'ui.admin.logins.list')} rows={rows.slice(0, shown)} columns={columns} keyOf={(log) => log.id} onOpen={setOpened}
                  line={(log) => ({
                    title: mine ? names.how(log) : who(log), aside: when(log.loginAt),
                    detail: <>{log.isSuccess === false && <b className="font-semibold text-danger">{names.reason(log) || names.result(log)}・</b>}{[mine ? '' : names.how(log), log.ipAddress, names.place(log) === '—' ? '' : names.place(log)].filter(Boolean).join('・')}</>,
                  })}
                  selection={canWrite && !mine ? {
                    has: (log) => picked.has(log.id), can: canDelete, label: (log) => t('ui.admin.records.pick', { name: `${who(log)} ${when(log.loginAt)}` }),
                    toggle: (some, on) => setPicked((before) => { const next = new Set(before); for (const { id } of some) { if (on) next.add(id); else next.delete(id); } return next; }),
                  } : undefined}
                  empty={{ title: t('ui.admin.logins.none'), action: filterCount(filter) ? <Button type="button" variant="outline" onClick={() => change(NO_FILTER)}>{t('ui.admin.records.clear')}</Button> : undefined }}
                />
                <More shown={shown} total={rows.length} onMore={() => setShown(shown + PAGE)} unit="records" />
                {!mine && logs.length >= SERVER_LIMIT && <p className="type-sub border-t border-line px-4 py-3 text-text2 desktop:px-6">{t('ui.admin.logins.limit', { count: SERVER_LIMIT })}</p>}
              </>
            )}
          </Loaded>
        </div>
      </Card>
      {chosen.length > 0 && (
        <div className="ad-pick" role="region" aria-label={t('ui.admin.records.picked', { count: chosen.length })}>
          <b className="type-row" aria-live="polite">{t('ui.admin.records.picked', { count: chosen.length })}</b>
          <span className="flex flex-wrap gap-2">
            <Button type="button" variant="ghost" onClick={() => setPicked(new Set())}>{t('ui.admin.records.unpick')}</Button>
            <Button type="button" variant="destructive" onClick={() => { clear(); setAsking(chosen); }}><Trash2 aria-hidden="true" strokeWidth={1.75} />{t('ui.plan.delete')}</Button>
          </span>
        </div>
      )}
      <Presence>{opened && (
        <Sheet
          open onOpenChange={(open) => { if (!open) setOpened(null); }} title={<span className="[overflow-wrap:anywhere]">{mine ? names.how(opened) : who(opened)}</span>} description={exact(opened.loginAt)}
          footer={canWrite && !mine && canDelete(opened) && <Button type="button" variant="destructive" onClick={() => { clear(); setAsking([opened]); setOpened(null); }}>{t('ui.admin.logins.deleteOne')}</Button>}
        >
          <Values items={[
            !mine && { label: t('ui.admin.logins.result'), value: names.result(opened), note: names.reason(opened) || undefined },
            !mine && { label: t('ui.admin.users.name'), value: opened.displayName || '—' },
            { label: t('ui.admin.logins.how'), value: names.how(opened) }, { label: t('ui.admin.logins.ip'), value: opened.ipAddress },
            { label: t('ui.admin.logins.place'), value: names.place(opened) }, { label: t('ui.admin.logins.device'), value: opened.device || '—' },
            { label: t('ui.admin.logins.agent'), value: <span className="type-sub">{opened.userAgent || '—'}</span> },
          ]} />
        </Sheet>
      )}</Presence>
      <Presence>{asking && (
        <ConfirmDialog
          title={t('ui.admin.logins.deleteAsk', { count: asking.length })} description={t('ui.plan.noUndo')} busy={!!busy} failure={failure?.text} action={t('ui.admin.logins.deleteGo', { count: asking.length })}
          subject={asking.length === 1 ? <>{who(asking[0])}<span className="type-sub block font-normal text-text2">{exact(asking[0].loginAt)}・{asking[0].ipAddress}</span></> : undefined}
          effects={[t('ui.admin.logins.deleteTrace'), t('ui.admin.logins.deleteKeep')]} onClose={() => setAsking(null)} onConfirm={remove}
        />
      )}</Presence>
    </>
  );
}
