'use client';

import { Ellipsis, House, Plus } from 'lucide-react';
import { useEffect, useId, useState } from 'react';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogTitle } from '@/components/ui/dialog';
import { useT } from '@/components/i18n/I18nProvider';
import { DEFAULT_QUICK_NAV, QUICK_NAV_IDS, type QuickNavId, type QuickNavSlots } from '@/lib/navigationPreferences';
import { quickNavIcon } from './MobileNav';
import { QUICK_NAV } from './navigation';
import { useQuickNav } from './useQuickNav';

/** 換掉手機底部中間兩格。上面是真的底部導覽的樣子，點格子再選頁面。 */
export default function QuickNavEditor({ open, onClose }: { open: boolean; onClose: () => void }) {
  const { t } = useT();
  const { slots, save, canSave } = useQuickNav();
  const [draft, setDraft] = useState<QuickNavSlots>(slots);
  const [editing, setEditing] = useState<0 | 1>(0);
  const name = useId();

  useEffect(() => {
    if (!open) return;
    setDraft(slots);
    setEditing(0);
    // eslint-disable-next-line react-hooks/exhaustive-deps -- 打開時才帶入目前的設定
  }, [open]);

  function choose(id: QuickNavId) {
    // 選到另一格已經有的頁面時，兩格對調，不會出現兩個一樣的。
    const other = editing === 0 ? 1 : 0;
    const next: [QuickNavId, QuickNavId] = [...draft];
    if (next[other] === id) next[other] = next[editing];
    next[editing] = id;
    setDraft(next);
  }

  const slot = (index: 0 | 1) => {
    const id = draft[index];
    const Icon = quickNavIcon(id);
    const label = t(QUICK_NAV[id].label);
    return (
      <button type="button" className="dock-link" aria-pressed={editing === index} aria-label={t('ui.shell.quickNav.slot', { index: index + 1, name: label })} onClick={() => setEditing(index)}>
        <span className="dock-icon"><Icon size={24} strokeWidth={1.75} aria-hidden="true" /></span><span>{label}</span>
      </button>
    );
  };

  return (
    <Dialog open={open} onOpenChange={next => { if (!next) onClose(); }}>
      <DialogContent className="shell-note shell-quick">
        <DialogTitle className="shell-panel-title">{t('ui.shell.quickNav.edit')}</DialogTitle>
        <DialogDescription>{t('ui.shell.quickNav.description')}</DialogDescription>
        <div className="quick-preview">
          <span className="dock-link" aria-hidden="true"><span className="dock-icon"><House size={24} strokeWidth={1.75} /></span><span>{t('ui.shell.nav.home')}</span></span>
          {slot(0)}
          <span className="dock-add" aria-hidden="true"><Plus size={26} strokeWidth={2} /></span>
          {slot(1)}
          <span className="dock-link" aria-hidden="true"><span className="dock-icon"><Ellipsis size={24} strokeWidth={1.75} /></span><span>{t('ui.shell.nav.more')}</span></span>
        </div>
        <fieldset className="quick-choices">
          <legend className="sr-only">{t('ui.shell.quickNav.choices')}</legend>
          {QUICK_NAV_IDS.map(id => {
            const Icon = quickNavIcon(id);
            return (
              <label key={id}>
                <input type="radio" name={name} checked={draft[editing] === id} onChange={() => choose(id)} />
                <Icon size={20} strokeWidth={1.75} aria-hidden="true" /><span>{t(QUICK_NAV[id].label)}</span>
              </label>
            );
          })}
        </fieldset>
        <div className="quick-actions">
          <Button type="button" variant="ghost" onClick={() => setDraft(DEFAULT_QUICK_NAV)}>{t('ui.shell.quickNav.reset')}</Button>
          <Button type="button" disabled={!canSave} onClick={() => { save(draft); onClose(); }}>{t('ui.shell.quickNav.save')}</Button>
        </div>
      </DialogContent>
    </Dialog>
  );
}
