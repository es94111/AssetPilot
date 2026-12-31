'use client';

import { useEffect, useState } from 'react';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { useActiveLedger } from '../LedgerSwitcher';
import type { HomeCards } from './HomeCards';
import { useInvites } from './InvitesProvider';
import { joinKey } from './model';

type Cards = typeof HomeCards;
/** 大部分時候沒有邀請，有東西要顯示才下載卡片的程式，首頁不會變慢。 */
let loaded: Cards | null = null;
const load = () => import('./HomeCards').then((module) => (loaded = module.HomeCards));

/** 「誰加入了」在眼前停留這麼久才算看過，一閃而過的下次還會再出現。 */
const SEEN_MS = 3000;

/** 卡片的程式還在下載。先留差不多高的位置，下面的內容才不會看到一半被往下推。 */
const Waiting = ({ tall }: { tall: boolean }) => <div data-invite="waiting"><Loading><Skeleton className={`rounded-card ${tall ? 'h-72 tablet:h-56' : 'h-13'}`} /></Loading></div>;

/** 首頁天空下面的帳本消息：剛加入的說明、還沒回覆的邀請、有人加入我的帳本。late 是首頁的內容已經出現了。 */
export function useHomeNews(late: boolean) {
  const { expanded, joins, sawJoins, joined } = useInvites();
  const { activeId } = useActiveLedger();

  // 記成看過以後這一次還留著，下次回到首頁才不見。
  const [kept, setKept] = useState(joins);
  const fresh = joins.filter((join) => !kept.some((one) => joinKey(one) === joinKey(join)));
  if (fresh.length) setKept([...fresh, ...kept]);

  const welcome = joined?.ledgerId === activeId ? joined : null;
  // 剛加入時先看說明，其他的邀請收在待處理。
  const invite = welcome ? null : expanded;
  const wanted = Boolean(welcome || invite || kept.length);
  const [Cards, setCards] = useState(() => loaded);
  const [failed, setFailed] = useState(false);
  useEffect(() => {
    if (!wanted || Cards) return;
    let gone = false;
    load().then((cards) => { if (!gone) setCards(() => cards); }, () => { if (!gone) setFailed(true); });
    return () => { gone = true; };
  }, [wanted, Cards]);

  const showing = Boolean(Cards);
  useEffect(() => {
    if (!showing || !joins.length) return;
    const timer = window.setInterval(() => { if (document.visibilityState === 'visible') sawJoins(); }, SEEN_MS);
    return () => window.clearInterval(timer);
  }, [showing, joins, sawJoins]);

  return {
    /** 一直掛著：最後一張收起來以後，確認視窗才播得完離場動畫。 */
    cards: !Cards ? wanted && !failed && <Waiting tall={Boolean(welcome || invite)} /> : <Cards welcome={welcome} invite={invite} joins={kept} late={late} onCloseJoins={() => { sawJoins(); setKept([]); }} />,
    /** 有一張邀請正展開著，待處理就不再列一次。卡片下載不了時照樣列出來。 */
    expanded: invite !== null && !failed,
    /** 多一張、少一張時才會變，下面的內容跟著滑動。 */
    version: Cards ? [welcome?.ledgerId, typeof invite === 'string' ? invite : invite?.id, ...kept.map(joinKey)].join() : '',
  };
}
