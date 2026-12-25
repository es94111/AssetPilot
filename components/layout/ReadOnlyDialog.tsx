'use client';

import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogTitle } from '@/components/ui/dialog';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';

/** 檢視者按「記一筆」時，說明為什麼不能記，並給一條走得通的路。 */
export default function ReadOnlyDialog({ open, onClose }: { open: boolean; onClose: () => void }) {
  const { t } = useT();
  const { ledgers, activeId, selectLedger } = useActiveLedger();
  const active = ledgers.find(ledger => ledger.id === activeId);
  const personal = ledgers.find(ledger => ledger.isPersonal && ledger.id !== activeId);
  return (
    <Dialog open={open} onOpenChange={next => { if (!next) onClose(); }}>
      <DialogContent className="shell-note">
        <DialogTitle className="shell-panel-title">{t('ui.shell.readOnlyTitle')}</DialogTitle>
        <DialogDescription>{t('ui.shell.readOnlyBody', { name: active?.isShared ? active.name : t('ledger.personal') })}</DialogDescription>
        {personal && <Button type="button" onClick={() => selectLedger(personal.id)}>{t('ui.shell.toPersonal')}</Button>}
      </DialogContent>
    </Dialog>
  );
}
