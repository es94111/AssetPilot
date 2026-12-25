'use client';

import { ShieldAlert, ShieldCheck, ShieldQuestion } from 'lucide-react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { cn } from '@/lib/utils';
import { Facts } from '../../plan/parts';
import { judge } from './safety';

/** 帳號頁最上面：現在安不安全，少了什麼就直接給按鈕。讀不到時說不知道，不猜。 */
export function SafetySummary({ methods, codes, devices, failed, onRetry, onAddPasskey, onMakeCodes }: {
  /** null 代表還沒讀到。 */
  methods: number | null; codes: number | null; devices: number | null; failed: boolean;
  onRetry: () => void; onAddPasskey: () => void; onMakeCodes: () => void;
}) {
  const { t } = useT();
  const ts = (key: string, vars?: Record<string, string | number>) => t(`ui.settings.safety.${key}`, vars);
  const known = methods !== null && codes !== null;
  if (!known && !failed) {
    return <Card className="desktop:p-6"><Loading className="grid gap-3"><Skeleton className="h-7 w-40" /><Skeleton className="w-64 max-w-full" /><Skeleton className="h-11 w-full" /></Loading></Card>;
  }
  const level = known ? judge(methods, codes) : null;
  const fine = level === 'good' || level === 'single';
  const Icon = !level ? ShieldQuestion : fine ? ShieldCheck : ShieldAlert;
  const count = (value: number | null, key: string) => (value === null ? t('ui.settings.unread') : value === 0 ? ts('zero') : ts(key, { count: value }));
  const passkey = level === 'none' || level === 'risk' || level === 'single';
  const code = level === 'risk' || level === 'noCodes' || level === 'low';
  return (
    <Card className="desktop:p-6" aria-labelledby="safety-title" data-safety={level ?? 'unknown'}>
      <div className="flex items-start gap-3">
        <span aria-hidden="true" className={cn('grid size-11 shrink-0 place-items-center rounded-control', fine ? 'bg-accent-soft text-accent-text' : 'bg-warn-soft text-warn')}><Icon strokeWidth={1.75} className="size-6" /></span>
        <div className="min-w-0 flex-1">
          <h2 id="safety-title" className="type-sub font-medium text-text2">{ts('title')}</h2>
          <p className="type-title text-pretty">{ts(level ?? 'unknown')}</p>
          <p className="type-body mt-0.5 text-pretty text-text2">{ts(`${level ?? 'unknown'}Hint`, { methods: methods ?? 0, count: codes ?? 0 })}</p>
        </div>
      </div>
      {(passkey || code || !level) && (
        <div className="mt-4 flex flex-wrap gap-2">
          {!level && <Button type="button" variant="outline" onClick={onRetry}>{t('ui.core.tryAgain')}</Button>}
          {code && <Button type="button" variant="secondary" onClick={onMakeCodes}>{ts('makeCodes')}</Button>}
          {passkey && <Button type="button" variant={level === 'none' ? 'secondary' : 'outline'} onClick={onAddPasskey}>{ts('addPasskey')}</Button>}
        </div>
      )}
      <Facts
        className="mt-4 border-t border-line pt-4 [--fact:6rem]"
        items={[
          { label: ts('methods'), value: count(methods, 'methodCount') },
          { label: ts('codes'), value: count(codes, 'codeCount') },
          { label: ts('devices'), value: count(devices, 'deviceCount') },
        ]}
      />
    </Card>
  );
}
