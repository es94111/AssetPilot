'use client';

import Link from 'next/link';
import { useHomeData } from '@/components/features/home/useHomeData';
import { useT } from '@/components/i18n/I18nProvider';
import { buttonVariants } from '@/components/ui/button';
import type { ResticBackupStatus } from '@/lib/resticBackupPolicy';
import type { SectionProps } from '../AdminClient';
import { API, type AuditPage, type MegaStatus } from '../data';
import { Loaded, Note, Panel, Values } from '../parts';
import { useAdminTime } from '../time';

/** 備份的狀態。下載、還原、改備份位置和自動備份的條件都在「匯入匯出」，這裡不放第二份。 */
export function BackupSection({ canWrite }: SectionProps) {
  const { t } = useT();
  const { when } = useAdminTime();
  const restic = useHomeData<ResticBackupStatus>(canWrite ? API.restic : null);
  const mega = useHomeData<MegaStatus>(API.mega);
  const manual = useHomeData<AuditPage>(API.lastBackup);
  const go = (key: string) => <div><Link href="/settings/export" className={buttonVariants({ variant: 'outline' })}>{t(key)}</Link></div>;
  return (
    <>
      <Panel title={t('ui.admin.backup.auto')} hint={t('ui.admin.backup.autoHint')}>
        {!canWrite ? <Note>{t('ui.admin.backup.autoHidden')}</Note> : (
          <Loaded from={restic} lines={4}>
            {({ configured, settings, lastRun, lastSuccess, nextRunAt, secretsSealed }) => {
              const failed = lastRun?.status === 'failed';
              const code = lastRun?.errorCode ? `features.dataTransfer.restic.errors.${lastRun.errorCode}` : '', reason = code && t(code);
              return (
                <>
                  {!configured && <Note tone="warn">{t('ui.admin.backup.autoUnset')}</Note>}
                  {failed && <Note tone="bad">{t('ui.admin.backup.failed', { time: when(lastRun.finishedAt ?? lastRun.requestedAt) })}{reason !== code && reason}</Note>}
                  {(lastSuccess?.knownGaps ?? 0) > 0 && <Note tone="warn">{t('features.dataTransfer.restic.knownGaps', { count: lastSuccess!.knownGaps })}</Note>}
                  {lastRun?.maintenanceError && <Note tone="warn">{t('features.dataTransfer.restic.maintenanceFailed')}</Note>}
                  <Values items={[
                    { label: t('ui.admin.backup.state'), value: !configured ? t('ui.admin.value.unset') : settings.enabled ? t('ui.admin.backup.every', { hours: settings.intervalHours }) : t('ui.admin.backup.autoOff') },
                    { label: t('ui.admin.backup.lastGood'), value: lastSuccess ? when(lastSuccess.finishedAt) : t('ui.admin.backup.never') },
                    { label: t('ui.admin.backup.lastRun'), value: lastRun ? t(`features.dataTransfer.restic.status.${lastRun.status}`) : t('ui.admin.backup.never') },
                    !!nextRunAt && { label: t('ui.admin.backup.next'), value: when(nextRunAt) },
                    configured && { label: t('ui.admin.backup.keep'), value: t('ui.admin.backup.keepValue', { days: settings.retentionDays, count: settings.minimumSnapshots }) },
                    configured && { label: t('ui.admin.backup.secrets'), value: t(secretsSealed ? 'ui.admin.backup.sealed' : 'ui.admin.backup.unsealed') },
                  ]} />
                  {go('ui.admin.backup.goAuto')}
                </>
              );
            }}
          </Loaded>
        )}
      </Panel>
      <Panel title={t('ui.admin.backup.manual')} hint={t('ui.admin.backup.manualHint')}>
        <Loaded from={manual} lines={2}>
          {({ data }) => <Values items={[{ label: t('ui.admin.backup.lastManual'), value: data[0] ? when(data[0].timestamp) : t('ui.admin.backup.neverManual'), note: data[0] ? t(data[0].action === 'mega_s4_backup' ? 'ui.admin.backup.byMega' : 'ui.admin.backup.byDownload') : undefined }]} />}
        </Loaded>
        <Loaded from={mega} lines={1}>
          {({ configured, bucket }) => <Values className="border-t border-line pt-2.5" items={[{ label: t('ui.admin.backup.mega'), value: t(configured ? 'ui.admin.value.set' : 'ui.admin.value.unset'), note: configured && bucket ? bucket : undefined }]} />}
        </Loaded>
        {canWrite && go('ui.admin.backup.goManual')}
      </Panel>
      {canWrite && (
        <Panel title={t('ui.admin.backup.restore')} hint={t('ui.admin.backup.restoreHint')}>
          {go('ui.admin.backup.goRestore')}
        </Panel>
      )}
    </>
  );
}
