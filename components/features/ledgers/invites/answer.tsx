'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError } from '@/lib/clientApi';
import { send, useAct } from '../../settings/shared/act';
import { ConfirmDialog, type Confirmation } from '../../settings/shared/Confirm';
import { useActiveLedger } from '../LedgerSwitcher';
import { rememberJoined } from './memory';
import { joinProblem, type InviteKey, type JoinedLedger, type JoinProblem, type ReceivedInvite } from './model';

/** 加入帳本：換到那一本、打開它的首頁。不能加入時由 onProblem 說明；沒收到回應時留在原地，再按一次不會重複加入。 */
export function useJoin(onProblem: (problem: JoinProblem) => void) {
  const { t } = useT();
  const toast = useToast();
  const { openLedger, retry } = useActiveLedger();
  const { busy, error, run } = useAct();
  // 換頁還要一下子，這段時間按鈕顯示打勾，也不能再按別的。
  const [joined, setJoined] = useState(false);
  const join = async (key: InviteKey) => {
    const result: { ledger?: JoinedLedger; problem?: JoinProblem | null } = {};
    const answered = await run(async () => {
      try {
        result.ledger = await send('POST', '/api/ledgers/invitations/accept', key);
      } catch (reason) {
        result.problem = joinProblem(reason, key);
        if (!result.problem) throw reason;
      }
    }, t('ui.ledgers.join.unsure'));
    if (!answered) return;
    if (!result.ledger) { onProblem(result.problem ?? 'gone'); return; }
    setJoined(true);
    rememberJoined(result.ledger);
    if (openLedger(result.ledger.ledgerId)) return;
    // 瀏覽器不給存，換不過去。已經加入了，帳本清單裡找得到。
    toast(t('ui.ledgers.welcome.title', { ledger: result.ledger.ledgerName }), 'success');
    retry();
    onProblem('already');
  };
  return { join, joined, busy: busy || joined, error };
}

/** 拒絕以前先說會怎樣。視窗要放在卡片外面，卡片拿掉時它才播得完離場動畫。 */
export function useDecline() {
  const { t } = useT();
  const tj = (key: string, vars?: Record<string, string>) => t(`ui.ledgers.join.${key}`, vars);
  const [item, setItem] = useState<Confirmation | null>(null);
  const ask = (invite: Pick<ReceivedInvite, 'ledgerName'>, key: InviteKey, onDone: () => void, focusAfter: string) => setItem({
    title: tj('declineTitle'), name: invite.ledgerName, action: tj('declineAction'), effects: [tj('declineGone'), tj('declineTold'), tj('declineAgain')],
    // 已經過期或被收回的，結果和拒絕一樣：不會再出現。
    run: () => send('POST', '/api/ledgers/invitations/decline', key).catch((reason) => { if (!(reason instanceof ApiResponseError && reason.status === 404)) throw reason; }),
    done: tj('declined', { ledger: invite.ledgerName }), unsure: tj('declineUnsure'), onDone, focusAfter,
  });
  return { ask, dialog: <ConfirmDialog item={item} onClose={() => setItem(null)} /> };
}
