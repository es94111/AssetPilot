'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog';

const KEYS = [['↑', '↓'], ['Enter'], ['Esc'], ['X'], ['/'], ['Alt', 'N'], ['?']];
const NAMES = ['move', 'open', 'close', 'select', 'search', 'add', 'help'] as const;

export default function ShortcutHelp({ onClose }: { onClose: () => void }) {
  const { t } = useT();
  return (
    <Dialog open onOpenChange={(open) => { if (!open) onClose(); }}>
      <DialogContent className="tx-dialog">
        <DialogHeader>
          <DialogTitle>{t('ui.tx.keys.title')}</DialogTitle>
          <DialogDescription>{t('ui.tx.keys.hint')}</DialogDescription>
        </DialogHeader>
        <dl className="tx-keys">
          {NAMES.map((name, index) => <div key={name}><dt>{t(`ui.tx.keys.${name}`)}</dt><dd>{KEYS[index].map((key) => <kbd key={key}>{key}</kbd>)}</dd></div>)}
        </dl>
      </DialogContent>
    </Dialog>
  );
}
