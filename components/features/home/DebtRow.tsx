'use client';

import { ChevronRight, LoaderCircle } from 'lucide-react';
import { useRouter } from 'next/navigation';
import { useEffect, useState, type ComponentType, type ReactNode } from 'react';
import type { Account, Rates } from '@/components/features/accounts/model';
import type { RepaySheet as Sheet } from '@/components/features/accounts/repay/RepaySheet';
import { useT } from '@/components/i18n/I18nProvider';
import { useHomeData } from './useHomeData';
// 樣式不能跟著延後載入，原因見 LazyTransactionForm.tsx。
import '@/components/features/accounts/accounts.css';

type Repay = ComponentType<Parameters<typeof Sheet>[0]>;

/** 信用卡欠款：整列可以按，直接在首頁記錄還款，不必先到帳戶頁。 */
export function DebtRow({ today, className, name, children }: { today: string; className: string; name: ReactNode; /** 金額，靠右。 */ children: ReactNode }) {
  const { t } = useT();
  const [open, setOpen] = useState(false);
  const [ready, setReady] = useState(false);
  const show = (on: boolean) => { setOpen(on); setReady(false); };
  const waiting = open && !ready;
  return (
    <>
      <button type="button" aria-haspopup="dialog" aria-busy={waiting || undefined} onClick={() => show(true)} className={className}>
        {/* 箭頭跟著名稱，金額才會和上面兩列對齊。 */}
        <span className="inline-flex items-center gap-1">{name}{waiting ? <LoaderCircle aria-hidden="true" className="size-4 shrink-0 animate-spin text-text2" /> : <ChevronRight aria-hidden="true" className="size-4 shrink-0 text-accent-text" />}</span>
        {children}
        <span className="sr-only">{t('features.accounts.repayment.title')}</span>
      </button>
      {open && <Loaded today={today} onReady={() => setReady(true)} onClose={() => show(false)} />}
    </>
  );
}

/** 按了才讀還款要用的帳戶與匯率。讀不到就改到帳戶頁，那裡會說明原因。 */
function Loaded({ today, onReady, onClose }: { today: string; onReady: () => void; onClose: () => void }) {
  const router = useRouter();
  const [Form, setForm] = useState<Repay | null>(null);
  const [failed, setFailed] = useState(false);
  const accounts = useHomeData<Account[]>('/api/accounts'), rates = useHomeData<Rates>('/api/exchange-rates');
  useEffect(() => { import('@/components/features/accounts/repay/RepaySheet').then((module) => setForm(() => module.RepaySheet), () => setFailed(true)); }, []);
  // 上次離開帳戶頁時留下的餘額可能是舊的，要等讀到新的。打開之後的更新不必再等。
  const [fresh, setFresh] = useState(false);
  if (!fresh && Form && accounts.data && rates.data && !accounts.recalled && !rates.recalled) setFresh(true);
  const broken = !fresh && (failed || !!accounts.error || !!rates.error);
  useEffect(() => { if (fresh) onReady(); else if (broken) { onClose(); router.push('/finance/accounts'); } }, [fresh, broken]); // eslint-disable-line react-hooks/exhaustive-deps -- 只在讀好或讀不到時各做一次
  return fresh && Form && accounts.data && rates.data ? <Form accounts={accounts.data} rates={rates.data.rates} today={today} onClose={onClose} /> : null;
}
