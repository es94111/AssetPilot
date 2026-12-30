'use client';

import { ChevronLeft, ChevronRight, Download, Trash2 } from 'lucide-react';
import { useEffect, useMemo, useRef, useState } from 'react';
import { useHomeData } from '@/components/features/home/useHomeData';
import { downloadCsv } from '@/components/features/transactions/list/exportCsv';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Field, SelectField } from '@/components/ui/Field';
import { Presence } from '@/components/ui/Presence';
import { Sheet } from '@/components/ui/Sheet';
import { useToast } from '@/components/ui/Toast';
import { errorText, isNetworkError, isUncertain } from '@/lib/clientApi';
import type { SectionProps } from '../AdminClient';
import { send, useAction } from '../api';
import { API, type AuditLog, type AuditPage, type User } from '../data';
import { ConfirmDialog, Failure, Loaded, Note, Panel, SaveBar, Values } from '../parts';
import { Filters, Records, type Column } from '../Records';
import { useAdminTime } from '../time';
import { useFresh } from '../useFresh';
import { ACTION_GROUPS, auditDetails, auditParams, auditUrl, filterCount, metaKey, NO_FILTER, PER_PAGE, RETENTIONS, wordKey, type AuditFilter } from './auditRows';

/** 誰在什麼時候改了什麼。先列紀錄，保留多久與清除放在下面。 */
export function AuditSection({ canWrite }: SectionProps) {
  const [version, setVersion] = useState(0);
  return <><AuditList canWrite={canWrite} version={version} /><Retention canWrite={canWrite} onPurged={() => setVersion(version + 1)} /></>;
}

/** users 是 null 時還沒讀到名單，failed 是讀不到：只寫識別碼，不能說他已經刪除。 */
function useAuditWords(users: readonly User[] | null, failed: boolean) {
  const { t } = useT();
  return useMemo(() => {
    const word = (group: string, code: string) => { const path = `ui.admin.audit.${group}.${wordKey(code)}`, text = t(path); return text === path ? '' : text; };
    const value = (name: string, raw: unknown): string => {
      if (typeof raw === 'boolean') return t(raw ? 'ui.admin.yes' : 'ui.admin.no');
      if ((name === 'old_role' || name === 'new_role') && typeof raw === 'string') return word('roles', raw) || raw;
      if (name === 'changed_fields' && typeof raw === 'string') return raw.split(/,\s*/).map((field) => word('fields', field) || field).join('、');
      return typeof raw === 'object' ? JSON.stringify(raw) : String(raw);
    };
    return {
      action: (log: AuditLog) => word('actions', log.action) || log.action || '—',
      result: (log: AuditLog) => word('results', log.result) || log.result || '—',
      role: (log: AuditLog) => word('roles', log.role) || log.role || '—',
      who: (log: AuditLog) => {
        // 自動輪替金鑰時，伺服器寫的使用者是 system。
        if (!log.user_id || log.user_id === 'system') return t('ui.admin.audit.system');
        if (!users) return failed ? log.user_id : '…';
        return users.find((user) => user.id === log.user_id)?.email || t('ui.admin.audit.gone');
      },
      details: (log: AuditLog) => auditDetails(log).map(([name, raw]) => ({ label: word('meta', metaKey(name)) || name, value: value(name, raw) })),
    };
  }, [t, users, failed]);
}

/** 伺服器有兩種寫法，都是失敗。 */
const failed = ({ result }: AuditLog) => result === 'failed' || result === 'failure';

function AuditList({ canWrite, version }: { canWrite: boolean; version: number }) {
  const { t } = useT();
  const { when, exact, timezone } = useAdminTime();
  const toast = useToast();
  const users = useHomeData<User[]>(API.users);
  const words = useAuditWords(users.data, !!users.error);
  const [filter, setFilter] = useState(NO_FILTER);
  const [page, setPage] = useState(1);
  const [opened, setOpened] = useState<AuditLog | null>(null);
  const url = auditUrl(filter, page, timezone);
  const list = useHomeData<AuditPage>(url);
  const { busy, failure, run } = useAction();
  // 換頁或換條件時先留著上一份變淡，畫面才不會跳動。
  const last = useRef<AuditPage | null>(null);
  if (list.data) last.current = list.data;
  const reload = useRef(list.reload);
  useEffect(() => { reload.current = list.reload; });
  useEffect(() => { if (version) reload.current(); }, [version]);

  const top = useRef<HTMLDivElement>(null);
  const change = (patch: Partial<AuditFilter>) => { setFilter({ ...filter, ...patch }); setPage(1); };
  const turn = (to: number) => { setPage(to); top.current?.scrollIntoView({ block: 'start' }); };
  const count = filterCount(filter);
  const exportAll = () => run('export', async () => {
    const params = auditParams(filter, timezone).toString();
    const response = await fetch(`${API.audit}/export${params ? `?${params}` : ''}`, { credentials: 'include', cache: 'no-store' });
    if (!response.ok) throw new Error(errorText(await response.json().catch(() => ({})), response.status));
    // 收到網頁而不是 CSV，多半是公共 Wi-Fi 的登入頁，不能存成紀錄。
    if (!response.headers.get('Content-Type')?.includes('text/csv')) throw new TypeError('BadReply');
    downloadCsv(await response.text(), /filename="([^"]+)"/.exec(response.headers.get('Content-Disposition') ?? '')?.[1] ?? 'audit-log.csv');
    toast(t('ui.admin.audit.exported'), 'success');
  });

  const columns: Column<AuditLog>[] = [
    { head: t('ui.admin.logins.time'), cell: (log) => when(log.timestamp) },
    { head: t('ui.admin.audit.what'), cell: words.action },
    { head: t('ui.admin.audit.who'), cell: words.who },
    { head: t('ui.admin.logins.result'), cell: (log) => <span className={failed(log) ? 'font-semibold text-danger' : undefined}>{words.result(log)}</span> },
    { head: t('ui.admin.audit.detail'), cell: (log) => words.details(log).map(({ label, value }) => `${label} ${value}`).join('，') || '—' },
    { head: t('ui.admin.logins.ip'), cell: (log) => log.ip_address || '—' },
  ];
  const shown = list.data ?? (list.error ? null : last.current);
  return (
    <div ref={top} className="scroll-mt-24">
    <Card padded={false} aria-label={t('ui.admin.sections.audit')} className="grid grid-cols-1 gap-3 pt-4">
      <Filters count={count} onClear={() => { setFilter(NO_FILTER); setPage(1); }} result={shown ? t('ui.admin.records.found', { count: shown.total.toLocaleString('zh-TW') }) : ''}>
        <SelectField label={t('ui.admin.audit.kind')} value={filter.group} onChange={(event) => change({ group: event.target.value })} options={[{ value: '', label: t('ui.admin.audit.anyKind') }, ...Object.keys(ACTION_GROUPS).map((id) => ({ value: id, label: t(`ui.admin.audit.groups.${id}`) }))]} />
        <SelectField label={t('ui.admin.audit.who')} value={filter.user} onChange={(event) => change({ user: event.target.value })} options={[{ value: '', label: t('ui.admin.logins.everyone') }, ...(users.data ?? []).map((user) => ({ value: user.id, label: user.email }))]} />
        <SelectField label={t('ui.admin.logins.result')} value={filter.result} onChange={(event) => change({ result: event.target.value })} options={[{ value: '', label: t('ui.admin.records.anyResult') }, ...['success', 'failed', 'rolled_back'].map((id) => ({ value: id, label: t(`ui.admin.audit.results.${id}`) }))]} />
        <Field type="date" label={t('ui.admin.records.from')} value={filter.from} max={filter.to || undefined} onChange={(event) => change({ from: event.target.value })} />
        <Field type="date" label={t('ui.admin.records.to')} value={filter.to} min={filter.from || undefined} onChange={(event) => change({ to: event.target.value })} />
      </Filters>
      {failure && <div className="px-4 desktop:px-6"><Failure failure={failure.text} /></div>}
      <div className={shown ? undefined : 'px-4 pb-4 desktop:px-6'}>
        <Loaded from={{ ...list, data: shown }} lines={6}>
          {({ data, total, totalPages }) => (
            <>
              <Records
                label={t('ui.admin.audit.list')} rows={data} columns={columns} keyOf={(log) => log.id} onOpen={setOpened} busy={!list.data && list.loading}
                line={(log) => ({ title: words.action(log), aside: when(log.timestamp), detail: <>{log.result !== 'success' && <b className={failed(log) ? 'font-semibold text-danger' : 'font-semibold'}>{words.result(log)}・</b>}{words.who(log)}</> })}
                empty={{ title: t('ui.admin.audit.none'), action: count ? <Button type="button" variant="outline" onClick={() => { setFilter(NO_FILTER); setPage(1); }}>{t('ui.admin.records.clear')}</Button> : undefined }}
              />
              <div className="flex flex-wrap items-center justify-between gap-2 border-t border-line px-4 py-2 desktop:px-6">
                {total > PER_PAGE ? (
                  <nav aria-label={t('ui.admin.audit.pages')} className="flex flex-wrap items-center gap-2">
                    <Button type="button" variant="outline" size="icon" aria-label={t('ui.admin.audit.newer')} disabled={page <= 1} onClick={() => turn(page - 1)}><ChevronLeft aria-hidden="true" /></Button>
                    <span className="type-body tabular-nums" role="status">{t('ui.admin.audit.page', { page, pages: totalPages })}</span>
                    <Button type="button" variant="outline" size="icon" aria-label={t('ui.admin.audit.older')} disabled={page >= totalPages} onClick={() => turn(page + 1)}><ChevronRight aria-hidden="true" /></Button>
                  </nav>
                ) : <span />}
                {canWrite && <Button type="button" variant="ghost" loading={busy === 'export'} disabled={!total} onClick={exportAll}><Download aria-hidden="true" strokeWidth={1.75} />{t(count ? 'ui.admin.audit.exportSome' : 'ui.admin.audit.exportAll', { count: total.toLocaleString('zh-TW') })}</Button>}
              </div>
            </>
          )}
        </Loaded>
      </div>
      <Presence>{opened && (
        <Sheet open onOpenChange={(open) => { if (!open) setOpened(null); }} title={words.action(opened)} description={exact(opened.timestamp)}>
          <Values items={[
            { label: t('ui.admin.audit.who'), value: words.who(opened), note: words.role(opened) }, { label: t('ui.admin.logins.result'), value: words.result(opened) },
            ...words.details(opened), { label: t('ui.admin.logins.ip'), value: opened.ip_address || '—' },
            { label: t('ui.admin.logins.agent'), value: <span className="type-sub">{opened.user_agent || '—'}</span> },
          ]} />
        </Sheet>
      )}</Presence>
    </Card>
    </div>
  );
}

function Retention({ canWrite, onPurged }: { canWrite: boolean; onPurged: () => void }) {
  const { t } = useT();
  const { exact } = useAdminTime();
  const show = useToast();
  const saved = useFresh<{ retention_days: string }>(API.retention);
  const [draft, setDraft] = useState('');
  /** 確認視窗上寫的保留時間。空白時沒有在問。 */
  const [asking, setAsking] = useState('');
  const [done, setDone] = useState('');
  const { busy, failure, run, clear } = useAction(saved.reload);
  const name = (days: string) => (days === 'forever' ? t('ui.admin.audit.forever') : t('ui.admin.audit.days', { days }));
  const save = () => run('save', async () => {
    const { retention_days } = await send('PUT', API.retention, { retention_days: draft });
    saved.apply({ retention_days });
    setDraft('');
    show(t('ui.admin.act.saved'), 'success');
  });
  const purge = () => run('purge', async () => {
    // 伺服器照它現在的保留時間刪。別人剛改過的話，會刪掉和視窗上寫的不一樣的紀錄，要停下來。
    const { retention_days: now } = await send('GET', API.retention).catch((error) => {
      if (!isUncertain(error)) throw error;
      // 還沒有送出，確定什麼都沒刪。
      throw new Error(t(isNetworkError(error) ? 'ui.settings.offline' : 'ui.add.serverBusy'));
    });
    if (now !== asking) {
      saved.apply({ retention_days: now });
      throw new Error(t('ui.admin.audit.purgeChanged', { keep: name(now) }));
    }
    const result = await send('POST', `${API.audit}/purge`, { confirm: 'PURGE_EXPIRED_AUDIT_LOGS' });
    setDone(t(result.cutoff ? 'ui.admin.audit.purged' : 'ui.admin.audit.purgedNone', { count: (result.deleted || 0).toLocaleString('zh-TW'), time: exact(result.cutoff) }));
    setAsking('');
    onPurged();
  });
  return (
    <Panel title={t('ui.admin.audit.keep')} hint={t('ui.admin.audit.keepHint')}>
      <Loaded from={saved} lines={1}>
        {({ retention_days: days }) => {
          const dirty = !!draft && draft !== days;
          if (!canWrite) return <Values items={[{ label: t('ui.admin.audit.keepFor'), value: name(days) }]} />;
          return (
            <>
              <form onSubmit={(event) => { event.preventDefault(); void save(); }} className="grid gap-4">
                <SelectField className="max-w-64" label={t('ui.admin.audit.keepFor')} value={draft || days} disabled={!!busy} options={RETENTIONS.map((value) => ({ value, label: name(value) }))} onChange={(event) => { clear(); setDraft(event.target.value); }} />
                {failure?.name === 'save' && <Failure failure={failure.text} />}
                <SaveBar dirty={dirty} busy={busy === 'save'} onReset={() => setDraft('')} />
              </form>
              <ul className="ad-danger border-t border-line">
                <li>
                  <div><p className="type-row">{t('ui.admin.audit.purge')}</p><p className="type-sub text-text2">{t(days === 'forever' ? 'ui.admin.audit.purgeForever' : dirty ? 'ui.admin.audit.purgeUnsaved' : 'ui.admin.audit.purgeHint', { days })}</p></div>
                  {days !== 'forever' && <Button type="button" variant="destructive" disabled={dirty || !!busy} onClick={() => { clear(); setDone(''); setAsking(days); }}><Trash2 aria-hidden="true" strokeWidth={1.75} />{t('ui.admin.audit.purge')}</Button>}
                </li>
              </ul>
              {done && <Note tone="good" role="status">{done}</Note>}
              <Presence>{asking && (
                <ConfirmDialog
                  title={t('ui.admin.audit.purgeAsk')} description={t('ui.plan.noUndo')} effects={[t('ui.admin.audit.purgeWhat', { days: asking }), t('ui.admin.audit.purgeSafe'), t('ui.admin.audit.purgeTrace')]}
                  action={t('ui.admin.audit.purge')} busy={!!busy} failure={failure?.name === 'purge' ? failure.text : null} onClose={() => setAsking('')} onConfirm={purge}
                />
              )}</Presence>
            </>
          );
        }}
      </Loaded>
    </Panel>
  );
}
