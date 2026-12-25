'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Field, SelectField } from '@/components/ui/Field';
import { Segmented } from '@/components/ui/Segmented';
import { Sheet } from '@/components/ui/Sheet';
import { useToast } from '@/components/ui/Toast';
import { send, useAction } from '../api';
import { API, type Schedule, type User } from '../data';
import { Failure, Note } from '../parts';
import { useScheduleText } from './Reports';

/** 星期從星期一開始，值和伺服器相同（0 是星期日）。 */
const WEEKDAYS = [1, 2, 3, 4, 5, 6, 0];

/** 新增一份定期報表。伺服器沒有防重複，所以沒收到回應時先請人看清單，不能直接再按。 */
export function ReportForm({ users, existing, onClose, onSaved, onUnsure }: { users: User[]; existing: Schedule[]; onClose: () => void; onSaved: () => void; onUnsure: () => void }) {
  const { t } = useT();
  const show = useToast();
  const text = useScheduleText();
  const [form, setForm] = useState({ userId: users[0]?.id ?? '', freq: 'daily' as Schedule['freq'], time: '09:00', weekday: '1', dayOfMonth: '1' });
  const { busy, failure, run, clear } = useAction(onUnsure);
  const set = (patch: Partial<typeof form>) => { clear(); setForm({ ...form, ...patch }); };
  const [hour, minute] = form.time.split(':').map(Number);
  const body = { userId: form.userId, freq: form.freq, hour, minute, weekday: Number(form.weekday), dayOfMonth: Number(form.dayOfMonth) };
  const ready = !!form.userId && !!form.time;
  // 已經有一模一樣的，多半是剛才那一次其實有存好。
  const twin = existing.some((item) => item.userId === body.userId && item.freq === body.freq && item.hour === hour && (item.minute ?? 0) === minute
    && (body.freq !== 'weekly' || item.weekday === body.weekday) && (body.freq !== 'monthly' || item.dayOfMonth === body.dayOfMonth));
  const save = () => run('save', async () => {
    await send('POST', API.schedules, body);
    show(t('ui.admin.reports.added'), 'success');
    onSaved();
  });
  return (
    <Sheet
      open onOpenChange={(open) => { if (!open && !busy) onClose(); }} title={t('ui.admin.reports.add')} description={t('ui.admin.reports.addHint')}
      footer={<><Button type="button" variant="outline" disabled={!!busy} onClick={onClose}>{t('common.cancel')}</Button><Button type="button" loading={!!busy} disabled={!ready || twin} onClick={save}>{t('ui.plan.save')}</Button></>}
    >
      <fieldset disabled={!!busy} className="grid min-w-0 gap-5" aria-busy={!!busy}>
        <SelectField label={t('ui.admin.reports.to')} value={form.userId} onChange={(event) => set({ userId: event.target.value })} options={users.map((user) => ({ value: user.id, label: user.displayName ? `${user.email}（${user.displayName}）` : user.email }))} />
        <div>
          <p className="mb-1.5 text-sm font-semibold">{t('ui.admin.reports.often')}</p>
          <Segmented label={t('ui.admin.reports.often')} value={form.freq} onChange={(freq) => set({ freq })} options={(['daily', 'weekly', 'monthly'] as const).map((value) => ({ value, label: t(`ui.admin.reports.freq.${value}`) }))} />
        </div>
        {form.freq === 'weekly' && <SelectField label={t('ui.admin.reports.weekday')} value={form.weekday} onChange={(event) => set({ weekday: event.target.value })} options={WEEKDAYS.map((day) => ({ value: day, label: t(`ui.admin.weekday.${day}`) }))} />}
        {form.freq === 'monthly' && (
          <SelectField
            label={t('ui.admin.reports.day')} hint={t('ui.admin.reports.monthlyNote')} value={form.dayOfMonth} onChange={(event) => set({ dayOfMonth: event.target.value })}
            options={[...Array.from({ length: 28 }, (_, index) => ({ value: index + 1, label: t('ui.admin.reports.dayOf', { day: index + 1 }) })), { value: 0, label: t('ui.admin.reports.lastDay') }]}
          />
        )}
        <Field type="time" className="max-w-48" label={t('ui.admin.reports.time')} value={form.time} required onChange={(event) => set({ time: event.target.value })} />
        {ready && <Note tone={twin ? 'warn' : 'info'} role="status">{t(twin ? 'ui.admin.reports.twin' : 'ui.admin.reports.preview', { when: text(body) })}</Note>}
        <p className="type-sub text-text2">{t('ui.admin.reports.zoneNote')}</p>
        <Failure failure={failure?.text} />
      </fieldset>
    </Sheet>
  );
}
