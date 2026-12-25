'use client';

import { Check } from 'lucide-react';
import { useMemo, useState } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { Button } from '@/components/ui/button';
import { Chip } from '@/components/ui/Chip';
import { Field, SelectField } from '@/components/ui/Field';
import { useToast } from '@/components/ui/Toast';
import { currencyName } from '@/lib/currencyName';
import { localeTag } from '@/lib/i18n/localeTag';
import { partsInTz } from '@/lib/userTime';
import { useHomeData } from '../../home/useHomeData';
import { StepUpError } from '../Reauth';
import { send, useAct } from '../shared/act';
import { Group, Setting, SwitchSetting } from '../shared/list';
import { allZones, COMMON_ZONES, deviceZone, zoneName } from '../shared/zones';
import { EditSheet } from '../shared/EditSheet';
import type { Profile } from './safety';

const CURRENCIES = ['TWD', 'USD', 'JPY', 'EUR', 'CNY', 'HKD', 'KRW', 'GBP', 'AUD', 'SGD'];
const OTHER = 'other';

/** 名稱與信箱。 */
export function ProfileSettings({ profile, onChange }: { profile: Profile; onChange: () => void }) {
  const { t } = useT();
  const tp = (key: string) => t(`ui.settings.profile.${key}`);
  const [open, setOpen] = useState(0);
  return (
    <>
      <Group id="profile" title={tp('title')}>
        <Setting name={tp('name')} hint={tp('nameHint')} value={profile.displayName || tp('unset')} onClick={() => setOpen(Date.now())} />
        <Setting name={tp('email')} hint={<><span className="type-body block [overflow-wrap:anywhere]">{profile.email}</span>{tp('emailHint')}</>} />
      </Group>
      <NameSheet key={open} open={open > 0} now={profile.displayName ?? ''} onClose={() => setOpen(0)} onChange={onChange} />
    </>
  );
}

function NameSheet({ open, now, onClose, onChange }: { open: boolean; now: string; onClose: () => void; onChange: () => void }) {
  const { t } = useT();
  const tp = (key: string) => t(`ui.settings.profile.${key}`);
  const toast = useToast();
  const act = useAct(onChange);
  const [name, setName] = useState(now);
  const [missing, setMissing] = useState(false);
  const save = async () => {
    if (!name.trim()) return setMissing(true);
    if (!await act.run(() => send('PUT', '/api/account/display-name', { displayName: name.trim() }))) return;
    toast(tp('nameSaved'), 'success');
    onClose();
    onChange();
  };
  return (
    <EditSheet open={open} title={tp('nameSheet')} description={tp('nameHint')} act={act} onClose={onClose} onSubmit={save}>
      <Field label={tp('name')} value={name} maxLength={50} autoComplete="name" error={missing ? tp('nameNeeded') : undefined} onChange={(event) => { setName(event.target.value); setMissing(false); }} />
    </EditSheet>
  );
}

interface Pinned { pinnedCurrencies?: string[]; updatedAt?: number }
/** 伺服器最多收 50 種。 */
const MOST_PINNED = 50;
/** 台幣一定在裡面。 */
const pinnedOf = (data: Pinned | null) => [...new Set(['TWD', ...(data?.pinnedCurrencies ?? []).map((code) => String(code).toUpperCase())])];

/** 時區、預設幣別、常用幣別、智慧輔助。 */
export function HabitSettings({ profile, onChange }: { profile: Profile; onChange: () => void }) {
  const { t, locale } = useT();
  const tp = (key: string) => t(`ui.settings.prefs.${key}`);
  const zone = useCurrentUser().user?.timezone ?? '';
  const [open, setOpen] = useState<{ what: 'timezone' | 'currency' | 'pinned'; key: number } | null>(null);
  const pinned = useHomeData<Pinned>('/api/user/settings/pinned-currencies');
  const currency = String(profile.defaultCurrency || 'TWD').toUpperCase();
  return (
    <>
      <Group id="habits" title={tp('title')}>
        <Setting name={tp('timezone')} hint={tp('timezoneHint')} value={zone && zoneName(zone, localeTag(locale))} onClick={zone ? () => setOpen({ what: 'timezone', key: Date.now() }) : undefined} />
        <Setting name={tp('currency')} hint={tp('currencyHint')} value={currencyName(currency)} onClick={() => setOpen({ what: 'currency', key: Date.now() })} />
        <Setting
          name={tp('pinned')} hint={tp('pinnedHint')} value={pinned.data ? pinnedOf(pinned.data).join('、') : pinned.error ? t('ui.settings.unread') : undefined}
          onClick={pinned.data ? () => setOpen({ what: 'pinned', key: Date.now() }) : pinned.error ? pinned.reload : undefined}
        />
        <SmartAssist />
      </Group>
      {zone && <ZoneSheet key={`zone-${open?.key ?? 0}`} open={open?.what === 'timezone'} now={zone} onClose={() => setOpen(null)} />}
      <CurrencySheet key={`currency-${open?.key ?? 0}`} open={open?.what === 'currency'} now={currency} onClose={() => setOpen(null)} onChange={onChange} />
      {pinned.data && <PinnedSheet key={`pinned-${open?.key ?? 0}`} open={open?.what === 'pinned'} now={pinned.data} onClose={() => setOpen(null)} onChange={pinned.reload} />}
    </>
  );
}

/** 常用幣別：選好的排在幣別清單最前面。台幣拿不掉。 */
function PinnedSheet({ open, now: latest, onClose, onChange }: { open: boolean; now: Pinned; onClose: () => void; onChange: () => void }) {
  const { t } = useT();
  const tp = (key: string) => t(`ui.settings.prefs.${key}`);
  const toast = useToast();
  const act = useAct(onChange);
  const [now] = useState(latest); // 打開之後清單重讀，不能換掉正在選的
  const [picked, setPicked] = useState(() => pinnedOf(now));
  const save = async () => {
    if (picked.join() !== pinnedOf(now).join()) {
      if (!await act.run(() => send('PUT', '/api/user/settings/pinned-currencies', { pinnedCurrencies: picked, expectedUpdatedAt: now.updatedAt }))) return;
      toast(tp('pinnedSaved'), 'success');
      onChange();
    }
    onClose();
  };
  const toggle = (code: string) => setPicked((old) => (old.includes(code) ? old.filter((other) => other !== code) : [...old, code]));
  const full = picked.length >= MOST_PINNED;
  return (
    <EditSheet open={open} title={tp('pinned')} description={tp('pinnedBody')} act={act} onClose={onClose} onSubmit={save}>
      <div role="group" aria-label={tp('pinned')} className="flex flex-wrap gap-2.5">
        <span className="inline-flex min-h-10 items-center gap-1.5 rounded-control bg-accent-soft px-3 py-1.5 text-sm leading-5 font-medium text-accent-text forced-colors:border-2">{currencyName('TWD')}<Check aria-hidden="true" strokeWidth={2} className="size-4 -me-1 shrink-0" /></span>
        {[...new Set([...CURRENCIES, ...pinnedOf(now)])].filter((code) => code !== 'TWD').map((code) => (
          <Chip key={code} selected={picked.includes(code)} disabled={full && !picked.includes(code)} onClick={() => toggle(code)}>{currencyName(code)}</Chip>
        ))}
      </div>
    </EditSheet>
  );
}

function SmartAssist() {
  const { t } = useT();
  const tp = (key: string) => t(`ui.settings.prefs.${key}`);
  const toast = useToast();
  const feed = useHomeData<{ enabled?: boolean }>('/api/user/settings/smart-assist');
  const act = useAct(feed.reload);
  const [wanted, setWanted] = useState<boolean | null>(null);
  const checked = wanted ?? feed.data?.enabled !== false;
  const change = async (next: boolean) => {
    setWanted(next);
    if (await act.run(() => send('PUT', '/api/user/settings/smart-assist', { enabled: next }))) {
      toast(tp(next ? 'assistOn' : 'assistOff'), 'success');
      feed.reload();
    } else setWanted(null);
  };
  return (
    <>
      <SwitchSetting label={tp('assist')} hint={feed.data || !feed.error ? tp('assistHint') : t('ui.settings.unread')} checked={Boolean(feed.data) && checked} disabled={!feed.data || act.busy} onChange={change} />
      {act.error && <li className="px-(--pad) pb-2"><StepUpError flush error={act.error} /></li>}
    </>
  );
}

function ZoneSheet({ open, now, onClose }: { open: boolean; now: string; onClose: () => void }) {
  const { t, locale } = useT();
  const tp = (key: string, vars?: Record<string, string>) => t(`ui.settings.prefs.${key}`, vars);
  const tag = localeTag(locale);
  const toast = useToast();
  const user = useCurrentUser(), ledger = useActiveLedger();
  const act = useAct();
  const [zone, setZone] = useState(now);
  const zones = useMemo(() => (open ? allZones(now).map((id) => ({ value: id, label: zoneName(id, tag) === id ? id : `${zoneName(id, tag)}（${id}）` })) : []), [open, now, tag]);
  const here = open ? deviceZone() : '';
  const { hour, minute } = partsInTz(zone, null);
  const save = async () => {
    if (zone !== now) {
      if (!await act.run(() => send('PATCH', '/api/users/me/timezone', { timezone: zone, source: 'manual' }))) return;
      toast(tp('timezoneSaved'), 'success');
      // 全站的「今天」都看這兩份。
      user.retry();
      ledger.retry();
    }
    onClose();
  };
  const common = zones.filter(({ value }) => COMMON_ZONES.includes(value)), rest = zones.filter(({ value }) => !COMMON_ZONES.includes(value));
  return (
    <EditSheet open={open} title={tp('timezoneSheet')} description={tp('timezoneBody')} act={act} onClose={onClose} onSubmit={save}>
      <SelectField label={tp('timezone')} value={zone} onChange={(event) => setZone(event.target.value)} hint={tp('timezoneNow', { name: zoneName(zone, tag), time: `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}` })}>
        <optgroup label="─">{common.map(({ value, label }) => <option key={value} value={value}>{label}</option>)}</optgroup>
        <optgroup label="─">{rest.map(({ value, label }) => <option key={value} value={value}>{label}</option>)}</optgroup>
      </SelectField>
      {here && here !== zone && (
        <p className="type-body text-text2">
          {tp('timezoneHere', { name: zoneName(here, tag) })}
          <Button type="button" variant="link" className="px-1" onClick={() => setZone(here)}>{tp('timezoneUse', { name: zoneName(here, tag) })}</Button>
        </p>
      )}
    </EditSheet>
  );
}

function CurrencySheet({ open, now, onClose, onChange }: { open: boolean; now: string; onClose: () => void; onChange: () => void }) {
  const { t } = useT();
  const tp = (key: string) => t(`ui.settings.prefs.${key}`);
  const toast = useToast();
  const act = useAct(onChange);
  const [code, setCode] = useState(now);
  const [custom, setCustom] = useState(false);
  const [bad, setBad] = useState(false);
  const save = async () => {
    if (!/^[A-Z]{3}$/.test(code)) return setBad(true);
    if (code !== now) {
      if (!await act.run(() => send('PUT', '/api/user/settings/default-currency', { defaultCurrency: code }))) return;
      toast(tp('currencySaved'), 'success');
      onChange();
    }
    onClose();
  };
  return (
    <EditSheet open={open} title={tp('currencySheet')} description={tp('currencyBody')} act={act} onClose={onClose} onSubmit={save}>
      <SelectField label={tp('currency')} value={custom ? OTHER : code} onChange={(event) => { const next = event.target.value; setCustom(next === OTHER); setCode(next === OTHER ? '' : next); setBad(false); }}>
        {[...new Set([...CURRENCIES, now])].map((value) => <option key={value} value={value}>{currencyName(value)}</option>)}
        <option value={OTHER}>{t('ui.add.otherCurrency')}</option>
      </SelectField>
      {custom && (
        <Field
          label={t('ui.add.currencyCode')} value={code} maxLength={3} autoFocus autoCapitalize="characters" autoComplete="off" placeholder="THB" error={bad ? tp('currencyBad') : undefined}
          onChange={(event) => { setCode(event.target.value.toUpperCase().replace(/[^A-Z]/g, '')); setBad(false); }}
        />
      )}
    </EditSheet>
  );
}
