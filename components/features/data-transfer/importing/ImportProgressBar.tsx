'use client';

import { useEffect, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Progress } from '@/components/ui/Progress';
import { announceTransactionsChanged } from '@/hooks/useTransactionsChanged';
import { readProgress, type ImportProgress } from './send';

/** 進行中的匯入，沒有時是 null。打開頁面時先問一次：上次離開時可能還沒做完。 */
export function useRunningImport(ledgerId: string, sending: boolean): ImportProgress | null {
  const [progress, setProgress] = useState<ImportProgress | null>(null);
  useEffect(() => {
    let active = true;
    let timer: ReturnType<typeof setTimeout>;
    let seen = false;
    const ask = async () => {
      const now = await readProgress(ledgerId).catch(() => undefined);
      if (!active) return;
      const running = now?.active && !now.completedAt ? now : null;
      if (now) setProgress(running);
      if (running) seen = true;
      else if (seen && now && !sending) announceTransactionsChanged();
      if (sending || running || (!now && seen)) timer = setTimeout(ask, 1000);
    };
    void ask();
    return () => { active = false; clearTimeout(timer); };
  }, [ledgerId, sending]);
  return progress;
}

const PHASES = ['parsing', 'validating', 'auto_create', 'writing', 'pairing', 'finalizing', 'matching'];

export function ImportProgressBar({ progress, total, elsewhere, silent }: {
  progress: ImportProgress | null; total?: number;
  /** 不是在這裡按的，例如離開後回來，或另一個分頁。 */
  elsewhere?: boolean;
  /** 這一種匯入查不到做到哪裡。 */
  silent?: boolean;
}) {
  const { t } = useT();
  const all = progress?.total || total || 0;
  const count = Math.min(progress?.processed ?? 0, all);
  const text = silent || !progress ? t('ui.transfer.progress.plain', { total: all }) : t('ui.transfer.progress.count', { count, total: all });
  return (
    <div role="group" aria-label={t('ui.transfer.progress.label')} className="rounded-control bg-surface2 px-3.5 py-3 forced-colors:border">
      <p className="type-row tabular-nums">{elsewhere ? t('ui.transfer.progress.elsewhere') : text}</p>
      {!silent && progress && <Progress kind="goal" value={count} max={all || 1} label={t('ui.transfer.progress.label')} valueText={text} className="mt-2" />}
      <p className="type-sub mt-2 text-text2">{!silent && progress?.phase && PHASES.includes(progress.phase) && `${t(`ui.transfer.progress.phase.${progress.phase}`)}。`}{t(elsewhere ? 'ui.transfer.progress.elsewhereHint' : 'ui.transfer.progress.leave')}</p>
    </div>
  );
}
