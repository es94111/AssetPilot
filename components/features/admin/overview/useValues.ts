'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { activeRotation, PURPOSES, roleOf } from '../data';
import type { SectionId } from '../sections';
import { useAdminTime } from '../time';
import { failedLogins, lastBackupAt } from './attention';
import type { OverviewData } from './useOverview';

export const MAIL_NAMES: Record<string, string> = { smtp: 'SMTP', resend: 'Resend' };

/** 首頁每一列右邊目前的值。undefined 是還在讀，null 是讀不到。 */
export function useValues(data: Omit<OverviewData, 'canWrite'>): Record<SectionId, string | null | undefined> {
  const { t } = useT();
  const { when, date, span } = useAdminTime();
  const v = (key: string, vars?: Record<string, string | number>) => t(`ui.admin.value.${key}`, vars);
  const { snapshot, settings, users, email, push, ai, photos, retention } = data;
  const missing = (one: { data: unknown; error: unknown }) => (one.error ? null : undefined);
  const part = <T,>(value: T | null, show: (value: T) => string) => (value === null ? (data.waiting ? undefined : null) : show(value));

  const signup = () => {
    if (!settings.data) return missing(settings);
    const { allowedRegistrationEmails: list, publicRegistration } = settings.data;
    return list.length ? v('signupList', { count: list.length }) : v(publicRegistration ? 'signupOpen' : 'signupClosed');
  };
  const keys = part(snapshot.keys, (status) => {
    if (status.keyringErrorCode) return v('keysBroken');
    if (!status.keyringEnabled) return v('keysOff');
    if (PURPOSES.some((purpose) => activeRotation(status, purpose))) return v('keysRunning');
    const on = status.schedules.filter((item) => item.enabled && !item.paused).length;
    return on ? v('keysAuto', { count: on }) : v('keysManual');
  });
  const backupAt = lastBackupAt(snapshot);
  return {
    users: users.data ? v('users', { count: users.data.length, admins: users.data.filter((user) => roleOf(user) !== 'user').length }) : missing(users),
    signup: signup(),
    logins: part(snapshot.logins, (logins) => { const { count } = failedLogins(logins, data.now); return count ? v('logins', { count }) : v('loginsNone'); }),
    email: email.data ? ([email.data.primary, email.data.fallback].filter(Boolean).map((name) => MAIL_NAMES[name] ?? name).join('、') || v('unset')) : missing(email),
    push: push.data ? v(push.data.enabled ? 'pushOn' : 'pushOff') : missing(push),
    reports: part(snapshot.schedules, (list) => (list.length ? v('reports', { count: list.length, on: list.filter((item) => item.enabled).length }) : v('reportsNone'))),
    stocks: settings.data ? (settings.data.stockAutoUpdateEnabled ? v('stocks', { minutes: settings.data.stockAutoUpdateIntervalMin }) : v('off')) : missing(settings),
    ai: ai.data ? v(ai.data.enabled ? 'aiOn' : ai.data.hasApiKey ? 'aiOff' : 'unset') : missing(ai),
    photos: photos.data && settings.data ? [v(settings.data.transactionPhotoStorage === 's3' && photos.data.s3.configured ? 'photosCloud' : 'photosHere'), v(photos.data.encryptionEnabled ? 'photosLocked' : 'photosOpen')].join('、') : missing(photos.error ? photos : settings),
    backup: backupAt ? v('backup', { time: when(backupAt) }) : part(snapshot.lastBackup, () => v(snapshot.restic ? 'backupNone' : 'backupManualNone')),
    audit: retention.data ? (retention.data.retention_days === 'forever' ? v('auditForever') : v('audit', { days: retention.data.retention_days })) : missing(retention),
    keys,
    certs: part(snapshot.certs, ({ originCert }) => (!originCert ? v('certsNone') : originCert.error ? v('certsBroken') : v('certs', { date: date(originCert.validTo) }))),
    time: part(snapshot.time, ({ clockGap, slack }) => (Math.abs(clockGap) - slack < 1000 ? v('timeFine') : v('timeGap', { gap: span(clockGap) }))),
  };
}
