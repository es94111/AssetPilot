'use client';

import Link from 'next/link';
import { useEffect, useRef, useState, type CSSProperties, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { EntryPage, EntrySky } from '@/components/public/EntrySky';
import { Plane } from '@/components/charts/Plane';
import { Ticket, TicketPart } from '@/components/ui/Ticket';
import { cn } from '@/lib/utils';

/** 山腳下的地面：一句說明與條款、隱私的連結。 */
export function EntryFooter({ note }: { note?: ReactNode }) {
  const { t } = useT();
  return (
    <footer className="type-sub flex flex-col items-center gap-x-5 px-5 pt-1 pb-3 text-center text-text2">
      {note && <p>{note}</p>}
      <nav aria-label={t('ui.entry.home.footerNav')} className="flex flex-wrap justify-center gap-x-5 [&_a]:inline-flex [&_a]:min-h-11 [&_a]:items-center [&_a]:underline [&_a]:underline-offset-4 [&_a:hover]:text-text">
        <Link href="/privacy">{t('public.common.privacy')}</Link>
        <Link href="/terms">{t('public.common.terms')}</Link>
      </nav>
    </footer>
  );
}

/** 天空中間放一張票：首次設定、救回帳號、App 轉接。children 是一段一段的 <TicketPart>。 */
export function EntryTicketPage({ children, footer = true }: { children: ReactNode; footer?: boolean }) {
  return (
    <EntryPage>
      <main className="entry-air entry-full">
        <EntrySky />
        <div className="mx-auto flex w-full max-w-[29rem] flex-1 flex-col justify-center px-4 pt-6 pb-[clamp(5rem,16svh,9rem)]">
          <Link href="/" className="type-row mx-auto mb-4 inline-flex min-h-11 items-center gap-2.5 rounded-control px-2">
            <img src="/logo.svg" alt="" width="36" height="36" className="size-9" />
            AssetPilot
          </Link>
          <Ticket className="entry-paper text-text">{children}</Ticket>
        </div>
      </main>
      {footer && <EntryFooter />}
    </EntryPage>
  );
}

export { TicketPart };

/** 現在第幾步。飛機停在目前這一步，走過的是實線，還沒到的是點線。換一步時飛過去，接在後面的 <TicketPart> 淡入。 */
export function EntrySteps({ name, step, total }: { name: string; step: number; total: number }) {
  const { t } = useT();
  const at = total > 1 ? ((step - 1) / (total - 1)) * 100 : 100;
  // 剛打開頁面時不動，換過一步才動。
  const [shown, setShown] = useState({ step, moved: false });
  if (shown.step !== step) setShown({ step, moved: true });
  return (
    <TicketPart className={cn('px-6 pt-4 pb-4', shown.moved && 'entry-moved')}>
      <p className="type-sub flex flex-wrap justify-between gap-x-3 text-text2">
        <span className="font-semibold text-text">{name}</span>
        <span>{t('ui.entry.steps', { step, total })}</span>
      </p>
      <div aria-hidden="true" className="entry-steps mt-3" style={{ '--at': `${at}%` } as CSSProperties}>
        {Array.from({ length: total }, (_, index) => <i key={index} data-done={index < step - 1 || undefined} />)}
        <svg viewBox="0 0 48 48"><Plane /></svg>
      </div>
    </TicketPart>
  );
}

/** 每一步的標題。換到下一步時把焦點移過來，報讀軟體才知道畫面換了。 */
export function StepTitle({ children, focus = true, className }: { children: ReactNode; /** 剛打開頁面時不要搶焦點。 */ focus?: boolean; className?: string }) {
  const ref = useRef<HTMLHeadingElement>(null);
  useEffect(() => { if (focus) ref.current?.focus(); }, [focus]);
  return <h1 ref={ref} tabIndex={-1} className={cn('type-title outline-none', className)}>{children}</h1>;
}
