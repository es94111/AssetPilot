'use client';

import { MailQuestionMark } from 'lucide-react';
import { useRef } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { useToast } from '@/components/ui/Toast';
import { fadeOut } from '@/lib/motion';
import { reloginUrl } from '@/lib/reauthClient';
import { InviteFrame } from './InviteFrame';
import { INVITED_PATH } from './model';

/**
 * 有邀請寄到這個信箱，但伺服器還不能確定信箱是登入的人的（很早以前建立的帳號）。
 * 內容要證明以後才看得到，所以只說怎麼證明。重新登入不必先登出，反悔時還在原本的帳號裡。
 */
export function UnverifiedInvite({ onLater, ...frame }: { onLater?: () => void; focus?: boolean; late?: boolean; first?: boolean }) {
  const { t } = useT();
  const tj = (key: string) => t(`ui.ledgers.join.${key}`);
  const toast = useToast();
  const box = useRef<HTMLParagraphElement>(null);
  const later = async () => {
    await fadeOut(box.current?.closest('section'));
    onLater?.();
    toast(tj('laterDone'), 'success');
  };
  return (
    <InviteFrame
      icon={MailQuestionMark} title={tj('unverifiedTitle')} data-invite="unverified" data-move="invite:unverified" {...frame}
      actions={(
        <>
          <Button type="button" variant="secondary" onClick={() => window.location.assign(reloginUrl(INVITED_PATH))}>{t('settings.account.reauth.relogin')}</Button>
          {onLater && <Button type="button" variant="outline" onClick={later}>{tj('later')}</Button>}
        </>
      )}
    >
      <p ref={box}>{tj('unverified')}</p>
    </InviteFrame>
  );
}
