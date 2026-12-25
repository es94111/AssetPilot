'use client';

import { createContext, useCallback, useContext, useMemo, useState, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { isUncertain } from '@/lib/clientApi';
import { useExplain } from './api';

export type JobName = 'compress' | 'encrypt' | 'stocks';
export interface Job { running: boolean; tone?: 'good' | 'warn' | 'bad'; text?: string }
interface Jobs { of: (name: JobName) => Job; start: (name: JobName, work: () => Promise<{ tone: 'good' | 'warn' | 'bad'; text: string }>) => void }

const Context = createContext<Jobs>({ of: () => ({ running: false }), start: () => {} });
/** 要做好幾分鐘的工作。換到後台的其他區再回來，還看得到正在做或做完的結果。 */
export const useJobs = () => useContext(Context);

export function JobsProvider({ children }: { children: ReactNode }) {
  const { t } = useT();
  const explain = useExplain();
  const [jobs, setJobs] = useState<Partial<Record<JobName, Job>>>({});
  const start = useCallback<Jobs['start']>((name, work) => {
    const online = navigator.onLine !== false;
    setJobs((all) => ({ ...all, [name]: { running: true } }));
    work().then(
      (result) => setJobs((all) => ({ ...all, [name]: { running: false, ...result } })),
      (error: unknown) => {
        const unsure = isUncertain(error) && online;
        setJobs((all) => ({ ...all, [name]: { running: false, tone: unsure ? 'warn' : 'bad', text: unsure ? t('ui.admin.act.jobUnsure') : explain(error, online) } }));
      },
    );
  }, [explain, t]);
  const value = useMemo<Jobs>(() => ({ of: (name) => jobs[name] ?? { running: false }, start }), [jobs, start]);
  return <Context value={value}>{children}</Context>;
}
