'use client';

import { Camera, Ellipsis, ImagePlus, ScanLine, Tag, Trash2 } from 'lucide-react';
import { useEffect, useMemo, useState, type ReactNode } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants, IconButton } from '@/components/ui/button';
import { Chip } from '@/components/ui/Chip';
import { SearchField } from '@/components/ui/Field';
import { Sheet } from '@/components/ui/Sheet';
import { Switch } from '@/components/ui/Switch';
import { activeLedgerFileUrl } from '@/lib/clientApi';
import { cn } from '@/lib/utils';
import type { TransactionFormModel } from './useTransactionForm';

type Panel = 'tags' | 'photos' | 'more';
const MAX_TAGS = 20;

function Tags({ form }: { form: TransactionFormModel }) {
  const { t } = useT();
  const [query, setQuery] = useState('');
  const { tagIds } = form.values;
  const tags = form.data.tags.filter((tag) => (tag.isActive || tagIds.includes(tag.id)) && tag.name.toLowerCase().includes(query.trim().toLowerCase()));
  if (form.data.tags.length === 0) return <p className="type-body text-text2">{t('features.tags.empty')}</p>;
  return (
    <div className="grid gap-3">
      {form.data.tags.length > 12 && <SearchField label={t('ui.add.tags')} value={query} onChange={setQuery} />}
      <div className="flex flex-wrap gap-2" role="group" aria-label={t('ui.add.tags')}>
        {tags.map((tag) => {
          const selected = tagIds.includes(tag.id);
          return (
            <Chip
              key={tag.id} selected={selected} disabled={!selected && tagIds.length >= MAX_TAGS}
              onClick={() => form.update({ tagIds: selected ? tagIds.filter((id) => id !== tag.id) : [...tagIds, tag.id] })}
            >
              {tag.name}
            </Chip>
          );
        })}
      </div>
      {tagIds.length >= MAX_TAGS && <p className="type-sub text-text2">{t('ui.add.tagsFull', { count: MAX_TAGS })}</p>}
    </div>
  );
}

function FileButton({ icon, label, onFiles, capture, multiple, className }: {
  icon: ReactNode; label: string; onFiles: (files: FileList | null) => void; capture?: boolean; multiple?: boolean; className: string;
}) {
  return (
    <label className={cn(className, 'cursor-pointer has-focus-visible:outline-2 has-focus-visible:outline-focus')}>
      {icon}{label}
      <input
        type="file" accept="image/*" className="sr-only" data-ui="" multiple={multiple} capture={capture ? 'environment' : undefined}
        onChange={(event) => { onFiles(event.target.files); event.currentTarget.value = ''; }}
      />
    </label>
  );
}

function Thumb({ file }: { file: File }) {
  const [url, setUrl] = useState('');
  useEffect(() => {
    const next = URL.createObjectURL(file);
    setUrl(next);
    return () => URL.revokeObjectURL(next);
  }, [file]);
  return url ? <img src={url} alt="" className="size-12 shrink-0 rounded-tag object-cover" /> : <span className="size-12 shrink-0" />;
}

function Photos({ form }: { form: TransactionFormModel }) {
  const { t } = useT();
  const { receipt } = form;
  const row = (key: string, thumb: ReactNode, name: ReactNode, source: File | string) => (
    <li key={key} className="flex items-center gap-2 py-1.5">
      {thumb}
      <span className="type-sub min-w-0 flex-1 [overflow-wrap:anywhere]">{name}</span>
      <Button type="button" variant="outline" size="sm" loading={receipt.scanning === source} disabled={receipt.scanning !== null && receipt.scanning !== source} onClick={() => receipt.scan(source)}>
        <ScanLine aria-hidden="true" />{t('ui.add.scan')}
      </Button>
      <IconButton label={t('ui.add.removePhoto')} icon={<Trash2 />} onClick={() => receipt.drop(source)} />
    </li>
  );
  return (
    <div className="grid gap-2">
      {receipt.loadingAttachments && <p className="type-sub text-text2">{t('features.transactions.loadingPhotos')}</p>}
      {receipt.count > 0 && (
        <ul className="divide-y divide-line">
          {receipt.kept.map((item) => row(item.id, null, (
            <a href={activeLedgerFileUrl(item.url)} target="_blank" rel="noreferrer" className="text-accent-text underline">{item.filename || t('ui.add.photos')}</a>
          ), item.id))}
          {receipt.files.map((file) => row(`${file.name}-${file.size}-${file.lastModified}`, <Thumb file={file} />, file.name, file))}
        </ul>
      )}
      {!receipt.full && (
        <div className="flex flex-wrap gap-2">
          <FileButton icon={<Camera aria-hidden="true" />} label={t('features.transactions.takePhoto')} capture onFiles={(files) => receipt.add(files)} className={buttonVariants({ variant: 'outline' })} />
          <FileButton icon={<ImagePlus aria-hidden="true" />} label={t('features.transactions.chooseImage')} multiple onFiles={(files) => receipt.add(files)} className={buttonVariants({ variant: 'outline' })} />
        </div>
      )}
      <p className="type-sub text-text2">{t('features.transactions.ocrHelp')}</p>
    </div>
  );
}

/** 標籤、照片、掃收據、更多。填過的會變色並寫出數量。 */
export function Extras({ form, wide }: { form: TransactionFormModel; wide: boolean }) {
  const { t } = useT();
  const [open, setOpen] = useState<Panel | null>(null);
  const { values, receipt, update } = form;
  const titles = useMemo(() => ({ tags: t('ui.add.tags'), photos: t('ui.add.photos'), more: t('ui.add.more') }), [t]);

  const toggle = (panel: Panel, icon: ReactNode, label: string, filled: boolean) => (
    <button
      type="button" className="txf-extra" data-filled={filled || undefined}
      aria-expanded={wide ? open === panel : undefined} aria-haspopup={wide ? undefined : 'dialog'}
      onClick={() => setOpen((now) => (now === panel ? null : panel))}
    >
      {icon}{label}
    </button>
  );
  const body = (panel: Panel | null) => (panel === 'tags' ? <Tags form={form} /> : panel === 'photos' ? <Photos form={form} /> : panel === 'more' ? (
    <Switch
      label={t('features.common.excludeFromStats')} hint={t('ui.add.excludeHint')}
      checked={values.excludeFromStats} onChange={(excludeFromStats) => update({ excludeFromStats })}
    />
  ) : null);
  // 面板關閉的動畫期間還要看得到內容。
  const [last, setLast] = useState<Panel>('tags');
  useEffect(() => { if (open) setLast(open); }, [open]);

  return (
    <>
      <div className="txf-extras">
        {toggle('tags', <Tag aria-hidden="true" />, values.tagIds.length ? `${t('ui.add.tags')} ${values.tagIds.length}` : t('ui.add.tags'), values.tagIds.length > 0)}
        {toggle('photos', <Camera aria-hidden="true" />, receipt.count ? t('ui.add.photoCount', { count: receipt.count }) : t('ui.add.photos'), receipt.count > 0)}
        {!receipt.full && (
          <FileButton
            icon={<ScanLine aria-hidden="true" />} className="txf-extra" onFiles={(files) => receipt.add(files, true)} capture={!wide}
            label={receipt.scanning ? t('ui.add.scanning') : t('ui.add.scan')}
          />
        )}
        {toggle('more', <Ellipsis aria-hidden="true" />, values.excludeFromStats ? t('features.common.excludeFromStats') : t('ui.add.more'), values.excludeFromStats)}
      </div>
      {wide
        ? open && <div className="rounded-control border border-line p-3">{body(open)}</div>
        : <Sheet open={open !== null} onOpenChange={(next) => { if (!next) setOpen(null); }} title={titles[open ?? last]}>{body(open ?? last)}</Sheet>}
    </>
  );
}
