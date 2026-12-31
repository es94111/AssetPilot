'use client';

import { useState } from 'react';
import { useHomeData } from '@/components/features/home/useHomeData';
import { useT } from '@/components/i18n/I18nProvider';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { SearchField } from '@/components/ui/Field';
import { Presence } from '@/components/ui/Presence';
import { Segmented } from '@/components/ui/Segmented';
import { Sheet } from '@/components/ui/Sheet';
import type { SectionProps } from '../AdminClient';
import { API, roleOf, type Role, type User } from '../data';
import { Loaded, Note, Values } from '../parts';
import { More, PAGE, Records, type Column } from '../Records';
import { useAdminTime } from '../time';
import UserChangeDialog, { type UserChange } from './UserChangeDialog';

const ROLES: Role[] = ['user', 'readonly', 'super'];
type Kind = 'all' | 'admins';

/** 使用者與權限。按一個人打開明細，改角色與刪除都在裡面，做之前還會再確認一次。 */
export function UsersSection({ canWrite, onRoleChanged }: SectionProps) {
  const { t } = useT();
  const { date } = useAdminTime();
  const me = useCurrentUser().user?.id;
  const users = useHomeData<User[]>(API.users);
  const [keyword, setKeyword] = useState('');
  const [kind, setKind] = useState<Kind>('all');
  const [shown, setShown] = useState(PAGE);
  const [opened, setOpened] = useState('');
  const [change, setChange] = useState<UserChange | null>(null);
  const [warning, setWarning] = useState('');

  const word = keyword.trim().toLowerCase();
  const all = users.data ?? [];
  const list = all.filter((user) => (kind === 'all' || roleOf(user) !== 'user') && (!word || `${user.email} ${user.displayName}`.toLowerCase().includes(word)));
  const user = all.find((item) => item.id === opened);
  const roleName = (item: User) => t(`ui.admin.role.${roleOf(item)}`);
  const linkStatus = (linked?: boolean) =>
    linked === undefined ? '—' : t(linked ? 'ui.admin.users.linked' : 'ui.admin.users.notLinked');
  const columns: Column<User>[] = [
    { head: t('ui.admin.users.who'), cell: (item) => item.email },
    { head: t('ui.admin.users.name'), cell: (item) => item.displayName || '—' },
    { head: t('ui.admin.users.role'), cell: (item) => roleName(item) },
    { head: t('ui.admin.users.google'), cell: (item) => linkStatus(Boolean(item.googleId)) },
    { head: t('ui.admin.users.apple'), cell: (item) => linkStatus(item.appleLinked) },
    { head: t('ui.admin.users.joined'), cell: (item) => date(item.createdAt) },
  ];
  const ask = (target: User, to?: Role) => { setOpened(''); setChange({ userId: target.id, email: target.email, name: target.displayName, from: roleOf(target), to, self: target.id === me }); };

  return (
    <>
      {warning && <Note tone="warn" role="alert" action={<Button type="button" variant="outline" size="sm" onClick={() => setWarning('')}>{t('common.close')}</Button>}>{warning}</Note>}
      <Card padded={false} aria-label={t('ui.admin.sections.users')} className="py-4">
        <div className="mb-3 flex flex-wrap items-center gap-3 px-4 desktop:px-6">
          <SearchField label={t('ui.admin.users.search')} value={keyword} onChange={(value) => { setKeyword(value); setShown(PAGE); }} className="min-w-0 flex-1 basis-56" autoCapitalize="none" />
          <Segmented label={t('ui.admin.users.role')} value={kind} onChange={(value) => { setKind(value); setShown(PAGE); }} options={[{ value: 'all', label: t('ui.admin.users.all') }, { value: 'admins', label: t('ui.admin.users.admins') }]} />
        </div>
        <div className={users.data ? undefined : 'px-4 desktop:px-6'}>
          <Loaded from={users} lines={5}>
            {() => (
              <>
                <p role="status" className="type-body px-4 pb-1 text-text2 desktop:px-6">{t('ui.admin.users.count', { count: list.length })}</p>
                <Records
                  label={t('ui.admin.users.list')} rows={list.slice(0, shown)} columns={columns} keyOf={(item) => item.id} onOpen={(item) => setOpened(item.id)}
                  line={(item) => ({ title: item.email, detail: item.displayName || t('ui.admin.users.noName'), aside: roleOf(item) === 'user' ? undefined : roleName(item) })}
                  empty={{ title: t('ui.admin.users.none'), action: <Button type="button" variant="outline" onClick={() => { setKeyword(''); setKind('all'); }}>{t('ui.admin.records.clear')}</Button> }}
                />
                <More shown={shown} total={list.length} onMore={() => setShown(shown + PAGE)} unit="users" />
              </>
            )}
          </Loaded>
        </div>
      </Card>
      <Presence>{user && (
        <UserSheet user={user} self={user.id === me} canWrite={canWrite} onlySuper={roleOf(user) === 'super' && all.filter((item) => roleOf(item) === 'super').length <= 1} onClose={() => setOpened('')} onAsk={ask}>
          <Values items={[
            { label: t('ui.admin.users.name'), value: user.displayName || t('ui.admin.users.noName') },
            { label: t('ui.admin.users.role'), value: roleName(user), note: t(`ui.admin.roleHint.${roleOf(user)}`) },
            { label: t('ui.admin.users.google'), value: linkStatus(Boolean(user.googleId)), note: t('ui.admin.users.passkeyNote') },
            { label: t('ui.admin.users.apple'), value: linkStatus(user.appleLinked) },
            { label: t('ui.admin.users.joined'), value: date(user.createdAt) },
          ]} />
        </UserSheet>
      )}</Presence>
      <Presence>{change && (
        <UserChangeDialog
          change={change} onClose={() => setChange(null)} onUnsure={users.reload}
          onSaved={(text) => {
            setChange(null);
            users.reload();
            setWarning(text ?? '');
            // 改到自己時，這一頁能做的事可能已經不同。
            if (change.self) onRoleChanged();
          }}
        />
      )}</Presence>
    </>
  );
}

function UserSheet({ user, self, canWrite, onlySuper, onClose, onAsk, children }: { user: User; self: boolean; canWrite: boolean; onlySuper: boolean; onClose: () => void; onAsk: (user: User, to?: Role) => void; children: React.ReactNode }) {
  const { t } = useT();
  const role = roleOf(user);
  return (
    <Sheet open onOpenChange={(open) => { if (!open) onClose(); }} title={<span className="[overflow-wrap:anywhere]">{user.email}</span>} description={self ? t('ui.admin.users.self') : undefined}>
      <div className="grid gap-6">
        {children}
        {canWrite && onlySuper && <Note>{t('ui.admin.users.onlySuper')}</Note>}
        {canWrite && !onlySuper && (
          <>
            <section aria-labelledby="user-role">
              <h3 id="user-role" className="type-section">{t('ui.admin.users.changeRole')}</h3>
              <ul className="ad-danger">
                {ROLES.filter((item) => item !== role).map((item) => (
                  <li key={item}>
                    <div><p className="type-row">{t(`ui.admin.role.${item}`)}</p><p className="type-sub text-text2">{t(`ui.admin.roleHint.${item}`)}</p></div>
                    <Button type="button" variant="outline" onClick={() => onAsk(user, item)}>{t(`ui.admin.users.to.${item}`)}</Button>
                  </li>
                ))}
              </ul>
            </section>
            <section aria-labelledby="user-delete">
              <h3 id="user-delete" className="type-section">{t('ui.admin.users.remove')}</h3>
              <p className="type-body mt-1 mb-3 text-text2">{t('ui.admin.users.removeHint')}</p>
              <Button type="button" variant="destructive" onClick={() => onAsk(user)}>{t('ui.admin.users.remove')}</Button>
            </section>
          </>
        )}
      </div>
    </Sheet>
  );
}
