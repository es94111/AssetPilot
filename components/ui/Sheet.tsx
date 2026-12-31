'use client';

import { Drawer } from '@base-ui/react/drawer';
import { X } from 'lucide-react';
import { useRef, useSyncExternalStore, type ReactNode, type RefObject } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { IconButton } from '@/components/ui/button';
import { popupBox, usePresence } from '@/components/ui/Presence';
import { isInsideToast } from '@/components/ui/Toast';
import { useBackToClose } from '@/components/ui/useBackToClose';
import { cn } from '@/lib/utils';

const WIDE = '(min-width: 37.5rem)';
function onWidthChange(listener: () => void) {
  const query = window.matchMedia(WIDE);
  query.addEventListener('change', listener);
  return () => query.removeEventListener('change', listener);
}

export interface SheetProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  title: ReactNode;
  /** 標題下的一句說明。 */
  description?: ReactNode;
  children: ReactNode;
  /** 固定在底部的按鈕，不會跟著內容捲走。 */
  footer?: ReactNode;
  /** 打開後游標要停的地方。預設是面板本身，手機才不會馬上跳出鍵盤。 */
  initialFocus?: RefObject<HTMLElement | null>;
  className?: string;
}

/**
 * 看明細、編輯、篩選用的面板：手機從底部滑出，可以往下拉關閉；600px 以上在右邊。
 * 焦點會留在裡面，關閉後回到原本的按鈕，按返回鍵也會關閉。只問一句「確定嗎」時用 <Dialog>。
 */
export function Sheet({
  open, onOpenChange, title, description, children, footer, initialFocus, className,
}: SheetProps) {
  const { t } = useT();
  const popup = useRef<HTMLDivElement>(null);
  const wide = useSyncExternalStore(onWidthChange, () => window.matchMedia(WIDE).matches, () => false);
  const presence = usePresence(open);
  useBackToClose(presence.open, () => onOpenChange(false));

  return (
    <Drawer.Root
      {...presence}
      swipeDirection={wide ? 'right' : 'down'}
      onOpenChange={(next, details) => {
        // 按通知上的「復原」不算點到外面。
        if (!next && isInsideToast(details.event.target)) details.cancel();
        else onOpenChange(next);
      }}
    >
      <Drawer.VirtualKeyboardProvider>
        <Drawer.Portal>
          <Drawer.Backdrop className="ui-scrim" data-sheet="" />
          <Drawer.Viewport className="ui-sheet-viewport">
            <Drawer.Popup ref={popup} render={popupBox} initialFocus={initialFocus ?? popup} className={cn('ui-sheet', className)}>
              <div aria-hidden="true" className="mx-auto mt-2 h-1 w-9 shrink-0 rounded-pill bg-line-strong/60 tablet:hidden" />
              <header className="flex shrink-0 items-start gap-2 ps-5 pe-2 pt-2 pb-2 tablet:pt-3">
                <div className="min-w-0 flex-1 py-2.5">
                  <Drawer.Title className="type-section">{title}</Drawer.Title>
                  {description && <Drawer.Description className="type-sub mt-0.5 text-text2">{description}</Drawer.Description>}
                </div>
                <Drawer.Close render={<IconButton label={t('common.close')} icon={<X />} />} />
              </header>
              <Drawer.Content className="min-h-0 flex-1 overflow-y-auto overscroll-contain px-5 pt-1 pb-5">
                {children}
              </Drawer.Content>
              {footer && (
                <footer className="flex shrink-0 flex-wrap justify-end gap-2 border-t border-line px-5 pt-3 pb-[calc(0.75rem+env(safe-area-inset-bottom))] *:grow tablet:*:grow-0">
                  {footer}
                </footer>
              )}
            </Drawer.Popup>
          </Drawer.Viewport>
        </Drawer.Portal>
      </Drawer.VirtualKeyboardProvider>
    </Drawer.Root>
  );
}
