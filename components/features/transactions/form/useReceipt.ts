import { useEffect, useRef, useState, type Dispatch, type SetStateAction } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { useToast } from '@/components/ui/Toast';
import { apiGet, apiPost } from '@/lib/clientApi';
import { normalizeAmount } from '@/lib/amountExpression';
import { applyReceiptOcrPrefill, createReceiptOcrRequestGate, type ReceiptOcrPrefillDraft } from '@/lib/receiptOcrPrefill';
import { MAX_PHOTOS } from '../list/photos';
import { fileToBase64, mergePhotos } from './photos';
import type { FormValues } from './types';

export interface Attachment { id: string; filename: string; url: string }
type Source = File | string;
export type ScannedField = 'amount' | 'date' | 'note';

/** 照片與收據辨識。辨識結果只填使用者還沒動過的欄位，不會寫進帳上。 */
export function useReceipt({ transaction, setValues, touched, locked }: {
  /** 編輯中的交易，用來讀已經上傳的照片。 */
  transaction?: { id: string; attachmentCount?: number };
  setValues: Dispatch<SetStateAction<FormValues>>;
  /** 使用者改過的欄位。 */
  touched: { current: Set<ScannedField> };
  /** 正在儲存，照片不能再加減，否則加的那一張不會傳上去。 */
  locked: { current: boolean };
}) {
  const { t } = useT();
  const showToast = useToast();
  const [files, setFiles] = useState<File[]>([]);
  const [attachments, setAttachments] = useState<Attachment[]>([]);
  const [loadingAttachments, setLoadingAttachments] = useState(false);
  const [removed, setRemoved] = useState<Set<string>>(new Set());
  const [scanning, setScanning] = useState<Source | null>(null);
  const gate = useRef(createReceiptOcrRequestGate()).current;
  const id = transaction?.id;
  const hasAttachments = Number(transaction?.attachmentCount) > 0;

  // 表單關掉之後才回來的辨識結果要丟掉。
  useEffect(() => () => gate.invalidate(), [gate]);

  useEffect(() => {
    if (!id || !hasAttachments) return;
    let active = true;
    setLoadingAttachments(true);
    apiGet(`/api/transactions/${id}/attachments`)
      .then((reply) => { if (active) setAttachments(reply.attachments || []); })
      .catch(() => {})
      .finally(() => { if (active) setLoadingAttachments(false); });
    return () => { active = false; };
  }, [id, hasAttachments]);

  /** 送出、換類型、換帳戶或換幣別時，正在辨識的結果不能再填進來。 */
  const discardScan = () => {
    gate.invalidate();
    setScanning(null);
  };
  const kept = attachments.filter((item) => !removed.has(item.id));

  async function scan(source: Source) {
    const request = gate.begin();
    setScanning(source);
    try {
      const body: Record<string, string> = {};
      if (typeof source === 'string') {
        body.transactionId = id!;
        body.attachmentId = source;
      } else {
        body.imageBase64 = await fileToBase64(source);
        if (!gate.isCurrent(request)) return;
        body.mimeType = source.type || 'image/jpeg';
      }
      const result = await apiPost('/api/transactions/receipt-ocr', body);
      if (!gate.isCurrent(request)) return;
      const draft: ReceiptOcrPrefillDraft = result?.draft || { amount: null, date: null, merchant: null };
      if (result?.status === 'ok' && (draft.amount !== null || draft.date !== null || draft.merchant !== null)) {
        const eligible = { amount: !touched.current.has('amount'), date: !touched.current.has('date'), note: !touched.current.has('note') };
        setValues((now) => {
          const next = applyReceiptOcrPrefill(now, draft, eligible);
          return next.amount === now.amount ? next : { ...next, amount: normalizeAmount(next.amount) };
        });
        if (draft.date) touched.current.add('date');
        showToast(t('features.transactions.ocrApplied'), 'success');
      } else if (result?.status === 'unavailable') {
        showToast(t('features.transactions.ocrUnavailable'), 'info');
      } else if (result?.status === 'ok') {
        showToast(t('features.transactions.ocrNoFields'), 'info');
      } else {
        showToast(t('features.transactions.ocrFailed', { message: String(result?.message || '') }), 'error');
      }
    } catch (error) {
      // 辨識失敗不擋記帳，自己填就好。
      if (!gate.isCurrent(request)) return;
      showToast(t('features.transactions.ocrFailed', { message: error instanceof Error ? error.message : '' }), 'error');
    }
    setScanning(null);
  }

  /** 移除正在辨識的那一張時，結果也不要了。 */
  const drop = (source: Source) => {
    if (locked.current) return;
    if (scanning === source) discardScan();
    if (typeof source === 'string') setRemoved((now) => new Set([...now, source]));
    else setFiles((now) => now.filter((file) => file !== source));
  };

  return {
    files, kept, removed, scanning, loadingAttachments,
    count: files.length + kept.length,
    full: files.length + kept.length >= MAX_PHOTOS,
    scan: (source: Source) => void scan(source),
    drop, discardScan,
    add(incoming: FileList | null, thenScan = false) {
      if (locked.current) return;
      const next = mergePhotos(files, incoming, kept.length);
      setFiles(next);
      const added = next.find((file) => !files.includes(file));
      if (thenScan && added) void scan(added);
    },
    restore: setFiles,
    clear() {
      discardScan();
      setFiles([]);
    },
  };
}

export type Receipt = ReturnType<typeof useReceipt>;
