'use client';

import { X } from 'lucide-react';
import { useEffect, useId, useLayoutEffect, useRef, type ComponentType, type ReactNode, type SVGProps } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { IconButton } from '@/components/ui/button';
import { Card, type CardProps } from '@/components/ui/Card';
import { FADE_IN, play } from '@/lib/motion';
import { StepUpError } from '../../settings/Reauth';
import type { ActError } from '../../settings/shared/act';
import { FIRST_INVITE } from './model';

/**
 * 把焦點帶到使用者要看的內容，例如剛從連結打開的邀請。從鈴鐺點過來時，等清單關好再移，否則會被它收回去；
 * 正在打字、或開著別的視窗時不搶。
 */
function focusWhenFree(node: HTMLElement | null) {
  const until = performance.now() + 1000;
  let frame = 0;
  const step = () => {
    if (!node?.isConnected || document.activeElement?.matches('input, textarea, select')) return;
    if (!document.querySelector('[role="dialog"]')) node.focus();
    else if (performance.now() < until) frame = requestAnimationFrame(step);
  };
  frame = requestAnimationFrame(step);
  return () => cancelAnimationFrame(frame);
}

export interface InviteFrameProps extends Omit<CardProps, 'title' | 'id'> {
  icon: ComponentType<SVGProps<SVGSVGElement>>;
  title: ReactNode;
  /** 標題下面的小字：邀請的人的信箱、帳本名稱。 */
  detail?: ReactNode;
  actions?: ReactNode;
  error?: ActError;
  onClose?: () => void;
  /** 使用者就是為了這張卡片來的，出現時把焦點移到標題。 */
  focus?: boolean;
  /** 畫面已經在看了才出現的，淡入。跟著整頁一起出現的不動。 */
  late?: boolean;
  /** 這一頁的第一張。 */
  first?: boolean;
}

/** 邀請用的卡片：圖示、標題、說明、按鈕。首頁和帳本頁是同一個樣子。字級放大到放不下時，圖示和關閉放在上面，文字用整個寬度。 */
export function InviteFrame({ icon: Icon, title, detail, children, actions, error, onClose, focus, late, first, ...card }: InviteFrameProps) {
  const { t } = useT();
  const generated = useId();
  const id = first ? FIRST_INVITE : generated;
  const heading = useRef<HTMLHeadingElement>(null);
  useLayoutEffect(() => { if (late) play(heading.current?.closest('section'), FADE_IN, { id: 'invite' }); }, []); // eslint-disable-line react-hooks/exhaustive-deps -- 只在出現的那一刻
  useEffect(() => (focus ? focusWhenFree(heading.current) : undefined), [focus]);
  return (
    <Card className="@container desktop:p-6" aria-labelledby={id} {...card}>
      <div className="relative flex items-start gap-3 @max-[15rem]:block">
        <span aria-hidden="true" className="mt-0.5 grid size-10 shrink-0 place-items-center rounded-control bg-surface2 text-text2 @max-[15rem]:mb-2 forced-colors:border"><Icon strokeWidth={1.75} className="size-5" /></span>
        <div className="min-w-0 flex-1 [overflow-wrap:anywhere]">
          <h2 ref={heading} id={id} tabIndex={-1} className="type-section text-pretty outline-none">{title}</h2>
          {detail && <p className="type-sub text-text2">{detail}</p>}
          <div className="type-body mt-1.5 grid max-w-[40rem] gap-1 text-pretty text-text2">{children}</div>
        </div>
        {onClose && <IconButton label={t('common.close')} icon={<X />} className="-me-2 -mt-1.5 @max-[15rem]:absolute @max-[15rem]:end-0 @max-[15rem]:top-0" onClick={onClose} />}
      </div>
      {error && <div className="mt-3 tablet:ps-[3.25rem]"><StepUpError flush error={error} /></div>}
      {actions && <div className="mt-3.5 flex flex-wrap items-center gap-2 tablet:ps-[3.25rem]">{actions}</div>}
    </Card>
  );
}
