'use client';

import Link from 'next/link';
import { useT } from '@/components/i18n/I18nProvider';
import { useToast } from '@/components/ui/Toast';
import { ApiResponseError } from '@/lib/clientApi';
import { confirmIdentity } from '@/lib/reauthClient';
import { send, useAction } from '../api';
import type { Role } from '../data';
import { ConfirmDialog } from '../parts';
import { hrefOf } from '../sections';

const RANK: Record<Role, number> = { user: 0, readonly: 1, super: 2 };
const PROTECTED: Record<string, string> = { last_admin_protected: 'lastAdmin', last_super_admin_protected: 'lastSuperAdmin' };

/** 沒有 to 代表刪除這個人。 */
export interface UserChange { userId: string; email: string; name: string; from: Role; to?: Role; self: boolean }

/**
 * 調整角色或刪除使用者前的確認。提高權限與刪除還要確認身分，Safari 只在按下按鈕時顯示 Passkey 提示，
 * 所以在「改成…」「刪除使用者」這顆按鈕裡直接開始。warning 是做完之後要管理員另外處理的事。
 */
export default function UserChangeDialog({ change, onClose, onSaved, onUnsure }: { change: UserChange; onClose: () => void; onSaved: (warning?: string) => void; onUnsure: () => void }) {
  const { t } = useT();
  const show = useToast();
  const { to, from, self, email } = change;
  const raises = !!to && RANK[to] > RANK[from];
  const { busy, failure, run } = useAction(onUnsure);

  const apply = () => run('apply', async () => {
    if (!to || raises) await confirmIdentity();
    const url = `/api/admin/users/${encodeURIComponent(change.userId)}`;
    let warning: string | undefined;
    try {
      if (to) await send('PUT', url, { isAdmin: to !== 'user', adminRole: to === 'readonly' ? 'readonly' : 'super' });
      // 刪除要連照片一起清掉，照片多的時候會比較久。
      else warning = (await send('DELETE', url, undefined, 0))?.warning;
    } catch (error) {
      const reason = error instanceof ApiResponseError ? PROTECTED[error.code] : undefined;
      // 沒收到回應後再按一次，人已經不在就是上一次刪好了。
      if (!to && error instanceof ApiResponseError && error.status === 404) warning = undefined;
      else throw reason ? new Error(t(`admin.${to ? 'roleChange' : 'userDelete'}.${reason}`)) : error;
    }
    show(t(to ? 'ui.admin.users.changed' : 'ui.admin.users.removed', { email }), 'success');
    onSaved(warning);
  });

  const effects = to
    ? [t(`ui.admin.roleHint.${to}`), self && t('ui.admin.users.selfRole'), raises && t('ui.admin.users.raise')]
    : [t('ui.admin.users.removeData'), t('ui.admin.users.removeAccess'), t('ui.admin.users.removeShared'), self && t('ui.admin.users.selfRemove')];
  return (
    <ConfirmDialog
      title={t(to ? 'admin.roleChange.title' : 'ui.admin.users.removeAsk')} description={to ? t('ui.admin.users.roleAsk', { from: t(`ui.admin.role.${from}`), to: t(`ui.admin.role.${to}`) }) : t('ui.plan.noUndo')}
      subject={<>{email}{change.name && <span className="type-sub block font-normal text-text2">{change.name}</span>}</>} effects={effects.filter((item) => !!item)}
      word={to ? undefined : email} wordLabel={t('ui.admin.users.typeEmail')} action={t(to ? `ui.admin.users.to.${to}` : 'admin.userDelete.title')} danger={!to}
      busy={!!busy} failure={failure?.text} returnTo={hrefOf('users')} onConfirm={apply} onClose={onClose}
    >
      {!to && <p className="type-body text-pretty text-text2">{t('ui.admin.users.backupFirst')} <Link href="/settings/export" className="font-semibold text-accent-text underline underline-offset-4">{t('ui.admin.toTransfer')}</Link></p>}
    </ConfirmDialog>
  );
}
