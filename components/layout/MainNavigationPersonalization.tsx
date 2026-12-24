'use client';

import { useState } from 'react';
import { ArrowDown, ArrowUp, RotateCcw } from 'lucide-react';
import { Button } from '@/components/ui/button';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from '@/components/ui/dialog';
import { useT } from '@/components/i18n/I18nProvider';
import { DEFAULT_PRIMARY_NAV_IDS, type PrimaryNavId } from '@/lib/navigationPreferences';
import { PRIMARY_NAV_OPTIONS } from './navigation';
import { useMainNavigation } from './useMainNavigation';

export default function MainNavigationPersonalization({
  compact = false,
}: {
  compact?: boolean;
}) {
  const { t } = useT();
  const { ids, save, canSave } = useMainNavigation();
  const [open, setOpen] = useState(false);
  const [draft, setDraft] = useState<PrimaryNavId[]>(ids);
  const [error, setError] = useState('');

  function onOpenChange(next: boolean) {
    setOpen(next);
    if (next) {
      setDraft([...ids]);
      setError('');
    }
  }

  function toggle(id: PrimaryNavId, checked: boolean) {
    setError('');
    if (checked) {
      if (draft.length >= 4) {
        setError(t('ux.primaryNavigationLimitError'));
        return;
      }
      setDraft(current => [...current, id]);
      return;
    }
    if (draft.length <= 1) {
      setError(t('ux.primaryNavigationMinimumError'));
      return;
    }
    setDraft(current => current.filter(item => item !== id));
  }

  function move(id: PrimaryNavId, delta: -1 | 1) {
    setDraft(current => {
      const next = [...current];
      const index = next.indexOf(id);
      const target = index + delta;
      if (index < 0 || target < 0 || target >= next.length) return current;
      [next[index], next[target]] = [next[target], next[index]];
      return next;
    });
  }

  const available = PRIMARY_NAV_OPTIONS.filter(item => !draft.includes(item.id));

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogTrigger asChild>
        <Button
          type="button"
          variant="outline"
          disabled={!canSave}
          className={`w-full rounded-[var(--radius-sm)] ${compact ? 'justify-center px-0' : 'justify-start gap-2'}`}
          aria-label={compact ? t('ux.editPrimaryNavigation') : undefined}
          title={compact ? t('ux.editPrimaryNavigation') : undefined}
        >
          <RotateCcw size={17} aria-hidden="true" />{!compact && t('ux.editPrimaryNavigation')}
        </Button>
      </DialogTrigger>
      <DialogContent className="max-h-[min(90vh,42rem)] overflow-y-auto sm:max-w-lg" closeLabel={t('common.close')}>
        <DialogHeader>
          <DialogTitle>{t('ux.editPrimaryNavigation')}</DialogTitle>
          <DialogDescription>{t('ux.editPrimaryNavigationDescription')}</DialogDescription>
        </DialogHeader>

        <p className="text-xs font-semibold text-[var(--text-muted)]">{t('ux.primaryNavigationSelected', { count: draft.length })}</p>
        <ol className="space-y-2">
          {draft.map((id, index) => {
            const item = PRIMARY_NAV_OPTIONS.find(option => option.id === id)!;
            const label = t(item.label);
            const Icon = item.icon;
            return (
              <li key={id} className="flex min-h-14 items-center gap-2 rounded-2xl border p-2" style={{ borderColor: 'var(--border)', background: 'var(--surface)' }}>
                <label className="flex min-w-0 flex-1 cursor-pointer items-center gap-3 px-2 py-1">
                  <input type="checkbox" checked aria-label={t('ux.primaryNavigationShown', { name: label })} onChange={event => toggle(id, event.target.checked)} className="h-5 w-5 accent-primary" />
                  <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-xl" style={{ background: 'var(--primary-light-bg)' }} aria-hidden="true"><Icon size={18} /></span>
                  <span className="truncate font-medium" style={{ color: 'var(--text)' }}>{label}</span>
                </label>
                <Button type="button" variant="ghost" size="icon-sm" disabled={index === 0} onClick={() => move(id, -1)} aria-label={t('ux.primaryNavigationMoveUp', { name: label })}><ArrowUp aria-hidden="true" /></Button>
                <Button type="button" variant="ghost" size="icon-sm" disabled={index === draft.length - 1} onClick={() => move(id, 1)} aria-label={t('ux.primaryNavigationMoveDown', { name: label })}><ArrowDown aria-hidden="true" /></Button>
              </li>
            );
          })}
        </ol>

        {available.length > 0 && (
          <div className="space-y-2">
            <p className="text-xs font-semibold text-[var(--text-muted)]">{t('ux.primaryNavigationAvailable')}</p>
            <div className="grid gap-2 sm:grid-cols-2">
              {available.map(item => {
                const Icon = item.icon;
                const label = t(item.label);
                return (
                  <label key={item.id} className="flex min-h-12 cursor-pointer items-center gap-2 rounded-xl border px-3 text-sm font-medium" style={{ borderColor: 'var(--border)' }}>
                    <input type="checkbox" checked={false} aria-label={t('ux.primaryNavigationAdd', { name: label })} onChange={event => toggle(item.id, event.target.checked)} className="h-5 w-5 accent-primary" />
                    <Icon size={17} aria-hidden="true" />{label}
                  </label>
                );
              })}
            </div>
          </div>
        )}

        {error && <p role="alert" className="text-sm text-[var(--danger)]">{error}</p>}
        <DialogFooter>
          <Button type="button" variant="ghost" onClick={() => setDraft([...DEFAULT_PRIMARY_NAV_IDS])}>
            <RotateCcw aria-hidden="true" />{t('dashboard.personalize.reset')}
          </Button>
          <Button type="button" onClick={() => { save(draft); setOpen(false); }} disabled={draft.length === 0}>
            {t('dashboard.personalize.apply')}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
