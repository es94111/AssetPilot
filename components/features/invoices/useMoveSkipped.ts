'use client';

import { useEffect, useRef } from 'react';
import { notifyDataChanged } from '@/lib/clientApi';
import type { InvoiceDetail, InvoiceSummary } from '@/types/api';
import { isConflict, isGone, write } from '../accounts/save';
import { isPending } from './model';

const keyOf = (ledgerId: string) => `assetpilot.invoices-skipped:${ledgerId}`;

function read(ledgerId: string): string[] {
  try {
    const saved = JSON.parse(window.localStorage.getItem(keyOf(ledgerId)) ?? '[]');
    return Array.isArray(saved) ? saved.filter((id: unknown) => typeof id === 'string') : [];
  } catch {
    return [];
  }
}

function forget(ledgerId: string, id: string) {
  const left = read(ledgerId).filter((other) => other !== id);
  try {
    if (left.length) window.localStorage.setItem(keyOf(ledgerId), JSON.stringify(left));
    else window.localStorage.removeItem(keyOf(ledgerId));
  } catch { /* 下次再搬一次，結果相同 */ }
}

/**
 * 「不處理」以前只記在這台裝置。打開發票頁時搬到伺服器，搬好一張就從裝置刪掉一張，沒成功的下次再搬。
 * unlinked 是還沒綁定的全部發票，還沒讀完時是 null。
 */
export function useMoveSkipped(ledgerId: string, unlinked: readonly InvoiceSummary[] | null, onMoved: (next: InvoiceDetail) => void) {
  const started = useRef(false);
  useEffect(() => {
    if (!ledgerId || !unlinked || started.current) return;
    started.current = true;
    const waiting = new Set(unlinked.filter(isPending).map((invoice) => invoice.id));
    void (async () => {
      let moved = false;
      for (const id of read(ledgerId)) {
        // 已經綁定、折抵或不在了，就不用搬。
        if (waiting.has(id)) {
          try {
            onMoved(await write<InvoiceDetail>('PATCH', `/api/invoices/${encodeURIComponent(id)}`, { ignored: true }, ledgerId, (reply) => reply?.id === id));
            moved = true;
          } catch (failure) {
            if (!isConflict(failure) && !isGone(failure)) break;
          }
        }
        forget(ledgerId, id);
      }
      if (moved) notifyDataChanged('transactions');
    })();
  }, [ledgerId, onMoved, unlinked]);
}
