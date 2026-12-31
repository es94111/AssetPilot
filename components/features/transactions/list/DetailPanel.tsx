'use client';

import { ChevronDown, ChevronUp, Copy, Pencil, Trash2, X } from 'lucide-react';
import { useEffect, useRef, useState, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, IconButton } from '@/components/ui/button';
import { ErrorState } from '@/components/ui/AsyncState';
import { Loading, Skeleton } from '@/components/ui/Skeleton';
import { Presence, useLeaving } from '@/components/ui/Presence';
import { Sheet } from '@/components/ui/Sheet';
import { DATA_CHANGED_EVENT } from '@/lib/clientApi';
import DeleteDialog from './DeleteDialog';
import DetailBody from './DetailBody';
import { isTransfer, type Meta, type Names, type Tx } from './model';
import { fetchOne } from './useTransactionList';

type Props = {
  id: string;
  /** 清單裡的那一筆，不在清單裡時由面板自己讀。 */
  row?: Tx;
  meta: Meta | null; nameOf: (tx: Tx) => Names; today: string; canWrite: boolean; desktop: boolean;
  onClose: () => void;
  /** 換上一筆或下一筆。沒有了就是 null。 */
  onPrevious: (() => void) | null; onNext: (() => void) | null;
  onOpen: (id: string) => void;
  onEdit: (tx: Tx) => void; onRepeat: (tx: Tx) => void; onDeleted: (tx: Tx) => void;
  /** 從面板打開的表單。放在面板裡，手機的面板才不會把它當成外面。 */
  children?: ReactNode;
};

/** 一筆交易的明細。電腦停在右側，清單照常操作；手機與平板從旁邊或底部滑出。 */
export default function DetailPanel({ id, row, meta, nameOf, today, canWrite, desktop, onClose, onPrevious, onNext, onOpen, onEdit, onRepeat, onDeleted, children }: Props) {
  const { t } = useT();
  const { tx, failed, retry } = useTransaction(id, row);
  const leaving = useLeaving();
  const [deleting, setDeleting] = useState(false);
  const panel = useRef<HTMLElement>(null);
  useEffect(() => {
    setDeleting(false);
    panel.current?.querySelector('.tx-panel-body')?.scrollTo(0, 0);
  }, [id]);

  const editable = tx && !isTransfer(tx) && !tx.isFxFee;
  const body = (
    <>
      {tx && <DetailBody key={tx.id} tx={tx} meta={meta} nameOf={nameOf} today={today} canWrite={canWrite} onEdit={() => onEdit(tx)} onOpen={onOpen} />}
      {!tx && failed && <ErrorState className="px-0" title={t(failed === 'missing' ? 'ui.tx.detail.missing' : 'ui.tx.detail.failed')} hint={t(failed === 'missing' ? 'ui.tx.detail.missingHint' : 'ui.core.errorHint')} onRetry={failed === 'missing' ? undefined : retry} />}
      {!tx && !failed && <Loading className="space-y-4 pt-2"><Skeleton className="h-6 w-40" /><Skeleton className="h-10 w-32" /><Skeleton className="h-40 w-full" /></Loading>}
      <Presence>{tx && deleting && <DeleteDialog tx={tx} names={nameOf(tx)} today={today} onClose={() => setDeleting(false)} onDeleted={() => { setDeleting(false); onDeleted(tx); }} />}</Presence>
      {children}
    </>
  );
  const footer = tx && canWrite && (
    <>
      {editable && <Button type="button" variant="outline" onClick={() => onEdit(tx)}><Pencil strokeWidth={1.75} aria-hidden="true" />{t('ui.tx.detail.edit')}</Button>}
      {editable && <Button type="button" variant="outline" onClick={() => onRepeat(tx)}><Copy strokeWidth={1.75} aria-hidden="true" />{t('ui.tx.detail.repeat')}</Button>}
      <IconButton label={t('ui.tx.detail.delete')} icon={<Trash2 strokeWidth={1.75} />} className="tx-delete text-danger hover:bg-danger-soft hover:text-danger" onClick={() => setDeleting(true)} />
    </>
  );

  if (!desktop) {
    return <Sheet open onOpenChange={(open) => { if (!open) onClose(); }} title={t('ui.tx.detail.title')} footer={footer || undefined} className="tx-sheet">{body}</Sheet>;
  }
  return (
    <aside ref={panel} {...leaving} id="transaction-detail" className="tx-panel" aria-label={t('ui.tx.detail.title')} tabIndex={-1}>
      <header>
        <h2>{t('ui.tx.detail.title')}</h2>
        <IconButton label={t('ui.tx.detail.previous')} icon={<ChevronUp strokeWidth={1.75} />} disabled={!onPrevious} onClick={() => onPrevious?.()} />
        <IconButton label={t('ui.tx.detail.next')} icon={<ChevronDown strokeWidth={1.75} />} disabled={!onNext} onClick={() => onNext?.()} />
        <IconButton label={t('ui.tx.detail.close')} icon={<X strokeWidth={1.75} />} onClick={onClose} />
      </header>
      <div className="tx-panel-body">{body}</div>
      {footer && <footer>{footer}</footer>}
    </aside>
  );
}

/**
 * 清單有就直接用。沒有的（分享的網址、別的月份、剛改成不符合篩選）向伺服器要，
 * 而且清單重讀也帶不到它，所以資料有變時要自己再讀一次。讀的期間先顯示手上的內容。
 */
function useTransaction(id: string, row?: Tx) {
  const [found, setFound] = useState<Tx | null>(null);
  const [failed, setFailed] = useState<'' | 'missing' | 'failed'>('');
  const [attempt, setAttempt] = useState(0);
  const last = useRef(row);
  if (row) last.current = row;
  const inList = !!row;
  useEffect(() => {
    const onChange = (event: Event) => {
      if ((event as CustomEvent<{ scope?: string }>).detail?.scope?.startsWith('transactions')) setAttempt((value) => value + 1);
    };
    window.addEventListener(DATA_CHANGED_EVENT, onChange);
    return () => window.removeEventListener(DATA_CHANGED_EVENT, onChange);
  }, []);
  useEffect(() => {
    setFailed('');
    if (inList) { setFound(null); return; }
    let active = true;
    fetchOne(id).then(
      (tx) => { if (active) { setFound(tx); setFailed(tx ? '' : 'missing'); } },
      (error) => { if (active) setFailed(error?.status === 404 ? 'missing' : 'failed'); },
    );
    return () => { active = false; };
  }, [id, inList, attempt]);
  const held = [found, last.current].find((tx) => tx?.id === id) ?? null;
  return { tx: row ?? (failed === 'missing' ? null : held), failed, retry: () => setAttempt((value) => value + 1) };
}
