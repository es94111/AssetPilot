'use client';

import { ImageOff, ImagePlus, Trash2 } from 'lucide-react';
import { useCallback, useEffect, useRef, useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button } from '@/components/ui/button';
import { Dialog, DialogContent, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { Presence } from '@/components/ui/Presence';
import { useToast } from '@/components/ui/Toast';
import { activeLedgerFileUrl, apiDelete, apiGet, notifyDataChanged } from '@/lib/clientApi';
import type { Tx } from './model';
import { MAX_PHOTOS, uploadPhotos } from './photos';

type Photo = { id: string; filename: string; url: string };

/** 照片：按縮圖看大圖，在大圖裡刪除。加照片時手機會讓人選拍照或相簿。 */
export default function PhotoStrip({ tx, canWrite }: { tx: Tx; canWrite: boolean }) {
  const { t } = useT();
  const show = useToast();
  const count = tx.attachmentCount ?? 0;
  const [photos, setPhotos] = useState<Photo[] | null>(count ? null : []);
  const [failed, setFailed] = useState(false);
  /** 檔案遺失的照片，改放圖示，仍然可以打開來刪除。 */
  const [broken, setBroken] = useState<ReadonlySet<string>>(new Set());
  const [viewing, setViewing] = useState<Photo | null>(null);
  const [uploading, setUploading] = useState(false);
  const active = useRef(true);
  const url = `/api/transactions/${encodeURIComponent(tx.id)}/attachments`;

  const load = useCallback(async () => {
    setFailed(false);
    try {
      const data = await apiGet(url) as { attachments?: Photo[] };
      if (active.current) setPhotos(data.attachments ?? []);
    } catch {
      if (active.current) setFailed(true);
    }
  }, [url]);
  useEffect(() => {
    active.current = true;
    if (count > 0) void load();
    else setPhotos([]);
    return () => { active.current = false; };
  }, [count, load]);

  async function add(list: FileList | null) {
    const files = Array.from(list ?? []).filter((file) => file.type.startsWith('image/'));
    const room = MAX_PHOTOS - (photos?.length ?? count);
    if (files.length === 0 || uploading) return;
    setUploading(true);
    try {
      await uploadPhotos(tx.id, files.slice(0, room), t('features.transactions.messages.photoUploadFailed'));
      if (files.length > room) show(t('ui.tx.photo.tooMany', { max: MAX_PHOTOS, count: files.length - room }), 'info');
      await load();
      notifyDataChanged('transactions');
    } catch (error) {
      show(error instanceof TypeError ? t('ui.tx.noConnection') : (error as Error).message, 'error');
    }
    if (active.current) setUploading(false);
  }

  if (!canWrite && count === 0) return null;
  const full = (photos?.length ?? count) >= MAX_PHOTOS;
  return (
    <section className="tx-photos" aria-label={t('ui.tx.photo.title')}>
      {(photos ?? []).map((photo, index) => (
        <button key={photo.id} type="button" onClick={() => setViewing(photo)} aria-label={t('ui.tx.photo.open', { number: index + 1 })}>
          {broken.has(photo.id) ? <ImageOff strokeWidth={1.75} aria-hidden="true" className="mx-auto size-6 text-text3" />
            : <img src={activeLedgerFileUrl(photo.url)} alt="" loading="lazy" decoding="async" onError={() => setBroken((ids) => new Set(ids).add(photo.id))} />}
        </button>
      ))}
      {!photos && !failed && Array.from({ length: count }, (_, index) => <span key={index} className="ui-skeleton" />)}
      {failed && <p className="type-body text-text2">{t('ui.tx.photo.failed')} <Button type="button" variant="link" className="px-1" onClick={load}>{t('ui.core.tryAgain')}</Button></p>}
      {canWrite && !full && (
        <label className="tx-photo-add" aria-busy={uploading || undefined}>
          <ImagePlus strokeWidth={1.75} aria-hidden="true" className="size-6" />
          <span>{t(uploading ? 'ui.tx.photo.uploading' : 'ui.tx.photo.add')}</span>
          <input type="file" data-ui="" accept="image/*" multiple disabled={uploading} onChange={(event) => { void add(event.target.files); event.target.value = ''; }} />
        </label>
      )}
      <Presence>{viewing && (
        <PhotoViewer
          photo={viewing} canWrite={canWrite} onClose={() => setViewing(null)}
          onDelete={async () => {
            await apiDelete(`${url}/${encodeURIComponent(viewing.id)}`);
            setPhotos((list) => list?.filter(({ id }) => id !== viewing.id) ?? null);
            setViewing(null);
            notifyDataChanged('transactions');
          }}
        />
      )}</Presence>
    </section>
  );
}

function PhotoViewer({ photo, canWrite, onClose, onDelete }: { photo: Photo; canWrite: boolean; onClose: () => void; onDelete: () => Promise<void> }) {
  const { t } = useT();
  const [asking, setAsking] = useState(false);
  const [lost, setLost] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const src = activeLedgerFileUrl(photo.url);
  async function remove() {
    setBusy(true);
    try {
      await onDelete();
    } catch (reason) {
      setError(reason instanceof TypeError ? t('ui.tx.noConnection') : (reason as Error).message);
      setBusy(false);
    }
  }
  return (
    <Dialog open onOpenChange={(open) => { if (!open && !busy) onClose(); }}>
      <DialogContent className="tx-dialog tx-viewer">
        <DialogHeader><DialogTitle>{photo.filename || t('ui.tx.photo.title')}</DialogTitle></DialogHeader>
        {lost ? <p className="type-body rounded-control bg-surface2 px-4 py-10 text-center text-text2">{t('ui.tx.photo.lost')}</p>
          : <img src={src} alt={photo.filename || t('ui.tx.photo.title')} onError={() => setLost(true)} />}
        {error && <p role="alert" className="type-body font-medium text-danger">{error}</p>}
        <DialogFooter className="items-center">
          {asking ? (
            <>
              <p className="type-body me-auto">{t('ui.tx.photo.confirm')}</p>
              <Button type="button" variant="outline" disabled={busy} onClick={() => setAsking(false)}>{t('common.cancel')}</Button>
              <Button type="button" variant="danger" loading={busy} onClick={remove}>{t('ui.tx.photo.delete')}</Button>
            </>
          ) : (
            <>
              <a href={src} target="_blank" rel="noreferrer" className="type-body me-auto inline-flex min-h-11 items-center font-medium text-accent-text hover:underline">{t('ui.tx.photo.original')}</a>
              {canWrite && <Button type="button" variant="destructive" onClick={() => setAsking(true)}><Trash2 strokeWidth={1.75} aria-hidden="true" />{t('ui.tx.photo.delete')}</Button>}
            </>
          )}
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
