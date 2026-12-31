'use client';

import { UserPlus } from 'lucide-react';
import { useState } from 'react';
import { useActiveLedger } from '../LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { useCurrentUser } from '@/components/layout/CurrentUserProvider';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/Card';
import { SkeletonRows } from '@/components/ui/Skeleton';
import { useHomeData } from '../../home/useHomeData';
import { Notice } from '../../plan/parts';
import { send } from '../../settings/shared/act';
import { ConfirmDialog, type Confirmation } from '../../settings/shared/Confirm';
import { Group, Setting } from '../../settings/shared/list';
import { ledgerUrl, memberName, type AuditEntry, type Invitation, type Ledger, type Member } from './model';
import { AuditLog, Pending } from './OwnerTools';
import { DeleteLedger } from './DeleteLedger';
import { InviteSheet, MemberSheet, RemindSheet, RenameSheet } from './sheets';

/** 一本帳：你能做什麼、有誰、還在等誰、怎麼離開。擁有者才看得到管理的部分。 */
export function LedgerDetail({ ledger, onChange, onLeft }: { ledger: Ledger; onChange: () => void; onLeft: () => void }) {
  const { t } = useT();
  const tl = (key: string, vars?: Record<string, string>) => t(`ui.ledgers.${key}`, vars);
  const me = useCurrentUser().user?.id;
  const { activeId, selectLedger, retry } = useActiveLedger();
  const owner = ledger.isShared && ledger.role === 'owner';
  const viewer = ledger.role === 'viewer';
  const people = useHomeData<{ members?: Member[] }>(ledger.isShared ? ledgerUrl(ledger.id, '/members') : null);
  const invitations = useHomeData<Invitation[]>(owner ? ledgerUrl(ledger.id, '/invitations?all=1') : null);
  const audit = useHomeData<AuditEntry[]>(owner ? ledgerUrl(ledger.id, '/audit?limit=50') : null);
  const [opened, setOpened] = useState<Member | null>(null);
  const [inviting, setInviting] = useState<{ key: number; open: boolean; initial?: Invitation }>({ key: 0, open: false });
  const [reminding, setReminding] = useState<Invitation | null>(null);
  const [renaming, setRenaming] = useState(0);
  const [confirmation, setConfirmation] = useState<Confirmation | null>(null);
  const members = people.data?.members ?? null;
  const refresh = () => { people.reload(); invitations.reload(); audit.reload(); onChange(); };
  /** 沒有給 initial 就從空白開始填。 */
  const invite = (initial?: Invitation) => setInviting({ key: Date.now(), open: true, initial });
  /** 名稱或帳本本身變了，側欄切換帳本的清單也要重讀。 */
  const refreshAll = () => { refresh(); retry(); };

  const hand = (member: Member) => setConfirmation({
    title: tl('handTitle', { name: memberName(member) }), name: ledger.name, detail: member.email, action: tl('handAction'), danger: true, effects: [tl('handThem'), tl('handYou'), tl('handKeep')],
    run: () => send('POST', ledgerUrl(ledger.id, '/transfer'), { userId: member.id }), done: tl('handed', { name: memberName(member) }), onDone: refresh, onUnsure: refresh, focusAfter: 'ledger-members',
  });
  const remove = (member: Member) => setConfirmation({
    title: tl('removeTitle', { name: memberName(member) }), name: ledger.name, detail: member.email, action: tl('remove'), danger: true, effects: [tl('removeNow'), tl('removeKeep'), tl('removeAgain')],
    run: () => send('DELETE', ledgerUrl(ledger.id, '/members'), { userId: member.id }), done: tl('removed', { name: memberName(member) }), onDone: refresh, onUnsure: refresh, focusAfter: 'ledger-members',
  });
  const leave = () => setConfirmation({
    title: tl('leaveAsk', { name: ledger.name }), action: tl('leave'), danger: true, effects: [tl(viewer ? 'leaveNowView' : 'leaveNow'), tl('leaveKeep'), tl('leaveAgain'), ...(ledger.id === activeId ? [tl('leaveBack')] : [])],
    run: () => send('POST', ledgerUrl(ledger.id, '/leave')), done: tl('left', { name: ledger.name }), unsure: tl('leaveUnsure'), onDone: onLeft, onUnsure: refresh,
  });

  return (
    <>
      <Card className="desktop:p-6" aria-labelledby="ledger-name" data-ledger-detail={ledger.id}>
        <h2 id="ledger-name" tabIndex={-1} className="type-title outline-none [overflow-wrap:anywhere]">{ledger.isShared ? ledger.name : t('ledger.personal')}</h2>
        <p className="type-body mt-1 text-pretty text-text2">{ledger.isShared ? tl(`you.${ledger.role}`) : tl('personalBody')}</p>
        {(ledger.id !== activeId || owner) && (
          <div className="mt-4 flex flex-wrap gap-2">
            {ledger.id !== activeId && <Button type="button" variant="secondary" onClick={() => selectLedger(ledger.id)}>{tl(viewer ? 'useView' : 'use')}</Button>}
            {owner && <Button type="button" variant="outline" onClick={() => setRenaming(Date.now())}>{tl('rename')}</Button>}
          </div>
        )}
      </Card>
      {ledger.isShared && (
        <>
          <Group
            id="ledger-members" title={tl('members')}
            foot={!members ? (people.error
              ? <Notice role="alert" action={<Button type="button" variant="outline" size="sm" onClick={people.reload}>{t('ui.core.tryAgain')}</Button>}>{tl('membersUnread')}</Notice>
              : <SkeletonRows count={2} />) : owner && <Button type="button" variant="outline" className="justify-self-start" onClick={() => invite()}><UserPlus aria-hidden="true" strokeWidth={1.75} />{tl('invite')}</Button>}
          >
            {members?.map((member) => (
              <Setting
                key={member.id} value={tl(`role.${member.role}`)} onClick={owner && member.role !== 'owner' ? () => setOpened(member) : undefined}
                name={<>{memberName(member)}{member.id === me && <span className="font-normal text-text2">（{tl('me')}）</span>}</>}
                hint={<>{member.displayName && <span className="block">{member.email}</span>}{tl(`does.${member.role}`)}</>}
              />
            ))}
          </Group>
          {owner && <Pending ledgerId={ledger.id} feed={invitations} onConfirm={setConfirmation} onRemind={setReminding} onInvite={invite} />}
          {owner && <AuditLog feed={audit} members={members ?? []} />}
          <Group
            id="ledger-leave" title={tl(owner ? 'endTitle' : 'leaveTitle')}
            foot={owner
              // 還有成員時伺服器會拒絕刪除，先說要做什麼，不放按了沒用的按鈕。
              ? members?.length === 1
                ? <><p className="type-body text-pretty text-text2">{tl('ownerAlone')}</p><DeleteLedger ledger={ledger} active={ledger.id === activeId} onDeleted={onLeft} onUnsure={refreshAll} /></>
                : <><p className="type-body text-pretty text-text2">{tl('ownerLeave')}</p>{members && <p className="type-body text-pretty text-text2">{tl('ownerDelete')}</p>}</>
              : <><p className="type-body text-text2">{tl(viewer ? 'leaveHintView' : 'leaveHint')}</p><Button type="button" variant="destructive" className="justify-self-start" onClick={leave}>{tl('leave')}</Button></>}
          />
        </>
      )}
      <InviteSheet
        key={inviting.key} ledger={ledger} open={inviting.open} initial={inviting.initial} onClose={() => setInviting((old) => ({ ...old, open: false }))} onSent={refresh}
        waiting={(invitations.data ?? []).filter(({ status }) => status === 'pending').map(({ email }) => email.toLowerCase())}
      />
      <RemindSheet ledger={ledger} item={reminding} onClose={() => setReminding(null)} onSent={refresh} />
      <RenameSheet key={`rename-${renaming}`} ledger={ledger} open={renaming > 0} onClose={() => setRenaming(0)} onChange={refreshAll} />
      <MemberSheet ledgerId={ledger.id} member={opened} onClose={() => setOpened(null)} onChange={refresh} onHand={hand} onRemove={remove} />
      <ConfirmDialog item={confirmation} onClose={() => setConfirmation(null)} />
    </>
  );
}
