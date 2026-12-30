'use client';

import { usePathname } from 'next/navigation';
import { createContext, useCallback, useContext, useMemo, useState, useSyncExternalStore, type ReactNode } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import type { SkyName } from '@/lib/generated/design';
import type { TransactionFormInitial } from '@/components/features/transactions/form/types';

export type ShellPanel = 'search' | 'todo' | 'readOnly' | 'quickNav' | 'unsent' | 'guide' | null;

type ShellValue = {
  panel: ShellPanel;
  setPanel: (panel: ShellPanel) => void;
  sky: SkyName | null;
  /** 由 <PageHeader sky> 呼叫，頁面不必直接用。 */
  setSky: (sky: SkyName | null) => void;
  /** 在目前的頁面打開記一筆，可以帶日期或類型。檢視者會看到為什麼不能記。 */
  quickAdd: (initial?: QuickAddInitial) => void;
  /** 打開中的記一筆，沒有打開時是 null。 */
  adding: QuickAddInitial | null;
  closeQuickAdd: () => void;
};

export type QuickAddInitial = Pick<TransactionFormInitial, 'date' | 'type' | 'transaction'>;

const ShellContext = createContext<ShellValue>({ panel: null, setPanel: () => {}, sky: null, setSky: () => {}, quickAdd: () => {}, adding: null, closeQuickAdd: () => {} });

export const useShell = () => useContext(ShellContext);

export function ShellProvider({ children }: { children: ReactNode }) {
  const { readOnly } = useActiveLedger();
  const [panel, setPanel] = useState<ShellPanel>(null);
  const [sky, setSky] = useState<SkyName | null>(null);
  const [adding, setAdding] = useState<QuickAddInitial | null>(null);

  // 換頁時收起打開的面板。在畫面算好以前就收，新的一頁才能接著打開自己的，例如網址帶 ?action=add。
  const pathname = usePathname();
  const [shown, setShown] = useState(pathname);
  if (shown !== pathname) {
    setShown(pathname);
    setPanel(null);
    setAdding(null);
  }

  const quickAdd = useCallback((initial?: QuickAddInitial) => {
    if (readOnly) {
      setPanel('readOnly');
      return;
    }
    setPanel(null);
    setAdding(initial ?? {});
  }, [readOnly]);
  const closeQuickAdd = useCallback(() => setAdding(null), []);

  const value = useMemo(
    () => ({ panel, setPanel, sky, setSky, quickAdd, adding, closeQuickAdd }),
    [panel, sky, quickAdd, adding, closeQuickAdd],
  );
  return <ShellContext.Provider value={value}>{children}</ShellContext.Provider>;
}

function watchDark(listener: () => void) {
  const observer = new MutationObserver(listener);
  observer.observe(document.documentElement, { attributes: true, attributeFilter: ['class'] });
  return () => observer.disconnect();
}

/** 現在畫面是不是深色，「跟隨系統」也算在內。 */
export function useIsDark(): boolean {
  return useSyncExternalStore(watchDark, () => document.documentElement.classList.contains('dark-mode'), () => false);
}
