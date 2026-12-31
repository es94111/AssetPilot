'use client';

import { X } from 'lucide-react';
import { useEffect, useRef, type ReactNode } from 'react';
import { IconButton } from '@/components/ui/button';
import { useLeaving } from '@/components/ui/Presence';
import { Sheet } from '@/components/ui/Sheet';
import { useWords } from '../words';

/** 明細的外框：電腦停在右側，清單照常操作；手機從底部、平板從旁邊滑出。和交易明細相同。 */
export function AccountPanel({ id, desktop, footer, children, dialogs, onClose }: {
  id: string; desktop: boolean; footer?: ReactNode; children: ReactNode;
  /** 從面板打開的表單與確認。放在面板裡，手機的面板才不會把它當成外面。 */
  dialogs?: ReactNode;
  onClose: () => void;
}) {
  const { t } = useWords();
  const leaving = useLeaving();
  const panel = useRef<HTMLElement>(null);
  useEffect(() => { panel.current?.querySelector('.acct-panel-body')?.scrollTo(0, 0); }, [id]);
  const title = t('ui.accounts.detail.title');
  if (!desktop) {
    return <Sheet open onOpenChange={(open) => { if (!open) onClose(); }} title={title} footer={footer} className="acct-sheet">{children}{dialogs}</Sheet>;
  }
  return (
    <aside ref={panel} {...leaving} id="account-detail" className="acct-panel" aria-label={title} tabIndex={-1}>
      <header>
        <h2>{title}</h2>
        <IconButton label={t('ui.accounts.detail.close')} icon={<X strokeWidth={1.75} />} onClick={onClose} />
      </header>
      <div className="acct-panel-body">{children}</div>
      {footer && <footer>{footer}</footer>}
      {dialogs}
    </aside>
  );
}
