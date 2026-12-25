'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import './form.css';

/** 名稱、帳上現在的、你改的，第四個是一樣時也要列出來。 */
export type ConflictRow = readonly [label: string, latest: string, mine: string, always?: boolean];

/** 別的地方剛改過同一筆：並排寫出現在的內容和你改的，由使用者選一個。關掉就回到表單，什麼都不存。 */
export function ConflictDialog({ rows, onLatest, onMine, onClose }: { rows: readonly ConflictRow[]; onLatest: () => void; onMine: () => void; onClose: () => void }) {
  const { t } = useT();
  return (
    <Dialog open onOpenChange={(open) => { if (!open) onClose(); }}>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>{t('ui.add.conflictTitle')}</DialogTitle>
          <DialogDescription>{t('ui.add.conflictHint')}</DialogDescription>
        </DialogHeader>
        <table className="txf-compare">
          <thead><tr><td /><th scope="col">{t('ui.add.conflictLatest')}</th><th scope="col">{t('ui.add.conflictMine')}</th></tr></thead>
          <tbody>
            {rows.filter(([, latest, mine, always]) => always || latest !== mine).map(([label, latest, mine]) => (
              <tr key={label}>
                <th scope="row">{label}</th>
                <td data-label={t('ui.add.conflictLatest')}>{latest || '—'}</td>
                <td data-label={t('ui.add.conflictMine')}>{mine || '—'}</td>
              </tr>
            ))}
          </tbody>
        </table>
        <DialogFooter>
          <Button type="button" variant="outline" className="txf-choice" onClick={onMine}>{t('ui.add.conflictUseMine')}</Button>
          <Button type="button" className="txf-choice" onClick={onLatest}>{t('ui.add.conflictUseLatest')}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
