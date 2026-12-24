'use client';

import { useState, useEffect, useCallback, useRef } from 'react';
import { usePathname, useRouter, useSearchParams } from 'next/navigation';
import { ApiResponseError, apiGet, apiPost, apiPut, apiDelete, activeLedgerFileUrl, getActiveLedgerId, getActiveLedgerHeaders, notifyDataChanged, isNetworkError, DATA_CHANGED_EVENT } from '../../../lib/clientApi';
import { enqueueOffline } from '../../../lib/clientOfflineQueue';
import { newQueueId } from '../../../lib/offlineQueueCore';
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogDescription, DialogFooter, DialogClose } from '@/components/ui/dialog';
import { Button } from '@/components/ui/button';
import Disclosure from '@/components/ui/Disclosure';
import Modal from '@/components/ui/Modal';
import { TableScrollArea } from '@/components/ui/table';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { useT } from '@/components/i18n/I18nProvider';
import { useToast } from '@/components/ui/Toast';
import { localeTag } from '@/lib/i18n/localeTag';
import { formatLedgerAmount as fmt, formatLedgerEntry } from '@/lib/formatLedgerAmount';
import { ArrowUpRight, CalendarDays, Eye, Image, Images, Pencil, RotateCcw, SlidersHorizontal, Tags, Trash2, Undo2 } from 'lucide-react';
import {
  KawaiiCategoryIcon,
  KawaiiEmptyState,
  KawaiiExpenseBerryIcon,
  KawaiiIncomeLeafIcon,
  KawaiiLedgerBookIcon,
  KawaiiNetCrownIcon,
  KawaiiPlusHeartIcon,
  KawaiiRecurringLoopIcon,
  KawaiiSearchGlassIcon,
  KawaiiSparkleIcon,
  KawaiiTagRibbonIcon,
} from '@/components/icons/KawaiiIcons';
import { TRANSACTION_BATCH_LIMIT, TRANSACTION_NOTE_MAX_LENGTH } from '@/lib/transactionEditRules';
import { isCalendarIsoDate } from '@/lib/calendarDates';
import { applyReceiptOcrPrefill, createReceiptOcrRequestGate } from '@/lib/receiptOcrPrefill';
import type { LinkedInvoiceSummary } from '@/types/api';
import TransactionInvoiceDialog, { TransactionInvoiceButton, type TransactionInvoiceSelection } from './TransactionInvoiceDialog';
import { todayInUserTz } from '@/lib/userTime';

const EMPTY_FORM = { date: '', type: 'expense', amount: '', categoryId: '', accountId: '', note: '', excludeFromStats: false, currency: 'TWD', fxRate: '', fxFee: '' };
const EMPTY_TRANSFER_ACCOUNTS = { fromAccountId: '', toAccountId: '' };
const EMPTY_FILTERS = { type: '', accountId: '', categoryId: '', categoryMatch: '', categorySource: '', includedInStats: '', dateFrom: '', dateTo: '', keyword: '', excludeTransfer: '', tagIds: '', tagMode: '' };
const DEFAULT_CURRENCIES = ['TWD', 'USD', 'JPY', 'EUR', 'CNY', 'HKD', 'GBP', 'AUD', 'CAD', 'SGD'];
const PAGE_SIZE_OPTIONS = [10, 20, 50, 100, 200];

type PhotoStorageStatus = {
  local?: { configured: boolean; directory: string };
  s3?: { configured: boolean; missing: string[]; endpoint: string; bucket: string; prefix: string };
  maxBytes?: number;
};

type AttachmentItem = {
  id: string;
  filename: string;
  mimeType: string;
  byteSize: number;
  url: string;
};

// 收據 OCR 草稿狀態（issue #250）。辨識結果只是預填，永不直接寫入 DB。
type OcrDraft = {
  amount: number | null;
  currency: string | null;
  date: string | null;
  merchant: string | null;
};

type OcrState = {
  running: boolean;
  /** ok：成功；unavailable：站台未設定供應商；failed：辨識失敗。 */
  status: 'ok' | 'unavailable' | 'failed';
  draft: OcrDraft | null;
  message: string;
  /** 辨識來源：本次選取的檔案索引，或編輯中的既有附件 id。 */
  sourceKey: string;
};

// Client-side compression: cap the longest edge at 1600px with JPEG quality 0.8
// to reduce upload bandwidth and storage usage. Browser Canvas only; no new deps.
const PHOTO_MAX_EDGE = 1600;
const PHOTO_JPEG_QUALITY = 0.8;

/** 讀取檔案為 base64（不含 data: 前綴），供收據 OCR 上傳辨識使用。 */
async function fileToBase64(file: File): Promise<string> {
  const bytes = new Uint8Array(await file.arrayBuffer());
  let binary = '';
  const chunkSize = 0x8000;
  for (let i = 0; i < bytes.length; i += chunkSize) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunkSize));
  }
  return btoa(binary);
}

async function compressPhoto(file: File): Promise<File> {
  // Keep non-reencodable images and unsupported browsers on the original file.
  if (!file.type.startsWith('image/') || file.type === 'image/gif' || file.type === 'image/svg+xml') return file;
  if (typeof createImageBitmap !== 'function' || typeof document === 'undefined') return file;
  try {
    const bitmap = await createImageBitmap(file, { imageOrientation: 'from-image' });
    const scale = Math.min(1, PHOTO_MAX_EDGE / Math.max(bitmap.width, bitmap.height));
    const canvas = document.createElement('canvas');
    canvas.width = Math.max(1, Math.round(bitmap.width * scale));
    canvas.height = Math.max(1, Math.round(bitmap.height * scale));
    const ctx = canvas.getContext('2d');
    if (!ctx) { bitmap.close?.(); return file; }
    ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    bitmap.close?.();
    const blob = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, 'image/jpeg', PHOTO_JPEG_QUALITY));
    if (!blob || blob.size >= file.size) return file; // Use the original if compression did not help.
    const name = file.name.replace(/\.\w+$/, '') + '.jpg';
    return new File([blob], name, { type: 'image/jpeg', lastModified: file.lastModified });
  } catch {
    return file; // Fall back to the original so upload is never blocked by compression.
  }
}

type QueryParams = { get(name: string): string | null };

function readPageParam(searchParams: QueryParams) {
  return Math.max(1, Number(searchParams.get('page')) || 1);
}

function readPageSizeParam(searchParams: QueryParams) {
  const value = Number(searchParams.get('limit')) || 20;
  return PAGE_SIZE_OPTIONS.includes(value) ? value : 20;
}

function pageCount(total: number, pageSize: number) {
  return Math.max(1, Math.ceil(total / pageSize));
}

function readFilters(searchParams: QueryParams) {
  // Excluding transfers wins over a transfer type filter so the pair can never
  // contradict each other, even from a hand-written URL.
  const excludeTransfer = searchParams.get('excludeTransfer') === '1' ? '1' : '';
  const includedInStats = searchParams.get('includedInStats') === '1' ? '1' : '';
  const type = searchParams.get('type') || '';
  const categoryId = searchParams.get('categoryId') || '';
  return {
    type: (excludeTransfer || includedInStats) && type === 'transfer' ? '' : type,
    accountId: searchParams.get('accountId') || '',
    categoryId,
    categoryMatch: categoryId && searchParams.get('categoryMatch') === 'exact' ? 'exact' : '',
    categorySource: searchParams.get('categorySource') === 'report' ? 'report' : '',
    includedInStats,
    dateFrom: searchParams.get('dateFrom') || '',
    dateTo: searchParams.get('dateTo') || '',
    keyword: searchParams.get('keyword') || '',
    excludeTransfer,
    tagIds: searchParams.get('tagIds') || '',
    tagMode: searchParams.get('tagIds') && searchParams.get('tagMode') === 'all' ? 'all' : '',
  };
}

type CreateRequest = { url: string; body: Record<string, unknown> };

/**
 * 一次新增。unsure 是送出後沒有收到回應的內容，伺服器可能已經記好。
 * changed 表示那一筆後來可能又被改成別的內容，這時就算內容和 unsure 相同也要再更新一次。
 */
const newCreateAttempt = (): { ref: string; unsure: CreateRequest | null; changed: boolean } => ({ ref: newQueueId(), unsure: null, changed: false });

const sameRequest = (a: CreateRequest, b: CreateRequest) => JSON.stringify(a) === JSON.stringify(b);

/** 伺服器看過內容後拒絕，確定沒有記下來。登入過期或太頻繁不算，因為還沒看內容。 */
const isRefused = (error: unknown) => error instanceof ApiResponseError && [400, 404, 409, 413, 422].includes(error.status);

function labelForType(type: string, t: (path: string) => string) {
  if (type === 'income') return t('features.transactions.typeLabels.income');
  if (type === 'expense') return t('features.transactions.typeLabels.expense');
  if (type === 'transfer' || type === 'future') return t(`features.transactions.${type}`);
  if (type === 'transfer_in') return t('features.transactions.typeLabels.transfer_in');
  if (type === 'transfer_out') return t('features.transactions.typeLabels.transfer_out');
  return type;
}

export default function TransactionsClient() {
  const { t, locale } = useT();
  const showToast = useToast();
  const { activeId, canWrite, timezone } = useActiveLedger();
  const today = () => todayInUserTz(timezone);
  const router = useRouter();
  const pathname = usePathname();
  const searchParams = useSearchParams();
  const currentQuery = searchParams.toString();
  const [txs, setTxs] = useState<any[]>([]);
  const [detailTransaction, setDetailTransaction] = useState<any | null>(null);
  const detailHistoryEntry = useRef(false);
  const [invoiceSelection, setInvoiceSelection] = useState<TransactionInvoiceSelection | null>(null);
  const [total, setTotal] = useState(0);
  const [page, setPage] = useState(() => readPageParam(searchParams));
  const [pageSize, setPageSize] = useState(() => readPageSizeParam(searchParams));
  const [loading, setLoading] = useState(true);
  const [metaLoaded, setMetaLoaded] = useState(false);
  const [quickCreateHandled, setQuickCreateHandled] = useState(false);
  const [accounts, setAccounts] = useState<any[]>([]);
  const [categories, setCategories] = useState<any[]>([]);
  const [currencyOptions, setCurrencyOptions] = useState<string[]>(DEFAULT_CURRENCIES);
  const [defaultCurrency, setDefaultCurrency] = useState('TWD');
  const [filters, setFilters] = useState(() => readFilters(searchParams));
  const [searchDraft, setSearchDraft] = useState(() => searchParams.get('keyword') || '');
  const [filtersOpen, setFiltersOpen] = useState(false);
  const [filterDraft, setFilterDraft] = useState(EMPTY_FILTERS);
  const [modal, setModal] = useState(false);
  // 內容沒改時，重按儲存沿用同一個識別碼，伺服器才認得是同一筆。每次開啟表單換新的。
  const createAttempt = useRef(newCreateAttempt());
  const formOrigin = useRef<HTMLElement | null>(null);
  const pageHeading = useRef<HTMLHeadingElement>(null);
  const [advancedOpen, setAdvancedOpen] = useState(false);
  const [detailsOpen, setDetailsOpen] = useState(false);
  const [batchModal, setBatchModal] = useState<'category' | 'date' | 'tags' | null>(null);
  const [allTags, setAllTags] = useState<Array<{ id: string; name: string; color: string; isActive: boolean }>>([]);
  const [formTagIds, setFormTagIds] = useState<string[]>([]);
  const [batchTagIds, setBatchTagIds] = useState<string[]>([]);
  const [batchTagAction, setBatchTagAction] = useState<'add' | 'remove'>('add');
  const [form, setForm] = useState({ ...EMPTY_FORM, date: today() });
  const [transferAccounts, setTransferAccounts] = useState(EMPTY_TRANSFER_ACCOUNTS);
  const [batchCategoryId, setBatchCategoryId] = useState('');
  const [batchDate, setBatchDate] = useState(today());
  const [editId, setEditId] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [fxFeeEdited, setFxFeeEdited] = useState(false);
  const [formError, setFormError] = useState('');
  const [photoFiles, setPhotoFiles] = useState<File[]>([]);
  const [photoStorageStatus, setPhotoStorageStatus] = useState<PhotoStorageStatus | null>(null);

  const openTransactionDetails = (transaction: any) => {
    if (!detailHistoryEntry.current) {
      window.history.pushState(
        { ...(window.history.state || {}), assetPilotTransactionDetail: true },
        '',
        window.location.href,
      );
      detailHistoryEntry.current = true;
    }
    setDetailTransaction(transaction);
  };

  const closeTransactionDetails = () => {
    setDetailTransaction(null);
    if (!detailHistoryEntry.current) return;
    detailHistoryEntry.current = false;
    window.history.back();
  };

  useEffect(() => {
    const closeDetailsOnBack = () => {
      if (!detailHistoryEntry.current) return;
      detailHistoryEntry.current = false;
      setDetailTransaction(null);
    };
    window.addEventListener('popstate', closeDetailsOnBack);
    return () => window.removeEventListener('popstate', closeDetailsOnBack);
  }, []);
  const [photoUploadWarning, setPhotoUploadWarning] = useState('');
  const [ocrState, setOcrState] = useState<OcrState | null>(null);
  const ocrRunning = !!ocrState?.running;
  const [deleteId, setDeleteId] = useState<string | null>(null);
  const [restoreCreatedId, setRestoreCreatedId] = useState<string | null>(null);
  const [restoreNoteId, setRestoreNoteId] = useState<string | null>(null);
  const [restoreNotePreview, setRestoreNotePreview] = useState<{ restorable: boolean; preAiNote: string | null; currentNote: string; updatedAt: number } | null>(null);
  const [repaymentSummaryId, setRepaymentSummaryId] = useState<string | null>(null);
  const [repaymentSummary, setRepaymentSummary] = useState<any | null>(null);
  const [repaymentSummaryLoading, setRepaymentSummaryLoading] = useState(false);
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [fxLoading, setFxLoading] = useState(false);
  const [attachmentPickerTxId, setAttachmentPickerTxId] = useState<string | null>(null);
  const [attachmentPickerItems, setAttachmentPickerItems] = useState<AttachmentItem[]>([]);
  const [attachmentPickerLoading, setAttachmentPickerLoading] = useState(false);
  const [editAttachments, setEditAttachments] = useState<AttachmentItem[]>([]);
  const [editAttachmentsLoading, setEditAttachmentsLoading] = useState(false);
  const [pendingDeleteIds, setPendingDeleteIds] = useState<Set<string>>(new Set());
  const [loadFailed, setLoadFailed] = useState(false);
  const [offline, setOffline] = useState(false);
  const canApplyBatch = canWrite && !loading && !loadFailed && txs.length > 0 && selected.size > 0;
  // 分類建議（issue #252）：僅為提示，使用者點選 chip 才會寫入 form.categoryId。
  const [categorySuggestions, setCategorySuggestions] = useState<Array<{ categoryId: string; categoryName: string; parentName: string | null; confidence: number; matchedCount: number }>>([]);
  const [suggestionsLoading, setSuggestionsLoading] = useState(false);
  const [suggestionsHidden, setSuggestionsHidden] = useState(false);
  const latestSuggestionsLoadId = useRef(0);
  const latestLoadId = useRef(0);
  const [reloadKey, setReloadKey] = useState(0);
  const ocrRequestGate = useRef(createReceiptOcrRequestGate()).current;
  const manuallyEditedOcrFields = useRef(new Set<'amount' | 'date' | 'note'>());

  const load = useCallback(async (p = page, { keepList = false } = {}) => {
    const loadId = ++latestLoadId.current;
    if (!keepList) {
      setLoading(true);
      setBatchModal(null);
    }
    try {
      const params = new URLSearchParams({
        page: String(p),
        limit: String(pageSize),
        includeLinkedInvoice: '1',
        ...(filters.type ? { type: filters.type } : {}),
        ...(filters.accountId ? { accountId: filters.accountId } : {}),
        ...(filters.categoryId ? { categoryId: filters.categoryId } : {}),
        ...(filters.categoryMatch ? { categoryMatch: filters.categoryMatch } : {}),
        ...(filters.categorySource ? { categorySource: filters.categorySource } : {}),
        ...(filters.includedInStats ? { includedInStats: filters.includedInStats } : {}),
        ...(filters.dateFrom ? { dateFrom: filters.dateFrom } : {}),
        ...(filters.dateTo ? { dateTo: filters.dateTo } : {}),
        ...(filters.keyword ? { keyword: filters.keyword } : {}),
        ...(filters.excludeTransfer ? { excludeTransfer: '1' } : {}),
        ...(filters.tagIds ? { tagIds: filters.tagIds, tagMode: filters.tagMode || 'any' } : {}),
      });
      const data = await apiGet(`/api/transactions?${params}`);
      if (loadId !== latestLoadId.current) return false;
      const nextTotal = Number(data.total) || 0;
      const lastPage = pageCount(nextTotal, pageSize);
      if (p > lastPage) {
        // 頁碼超出範圍時，改載入新的最後一頁。reloadKey 確保頁碼相同時仍會重新載入。
        setTotal(nextTotal);
        setPage(lastPage);
        setReloadKey((key) => key + 1);
        return true;
      }
      setTxs(data.items || data.data || []);
      setTotal(nextTotal);
      setLoadFailed(false);
      setLoading(false);
      return true;
    } catch (_) {
      if (loadId === latestLoadId.current) {
        if (!keepList) setLoadFailed(true);
        setLoading(false);
      }
      return false;
    }
  }, [page, pageSize, filters]);

  const refreshInvoiceLinks = useCallback((transactionId: string, invoiceId: string) => {
    setTxs((current) => current.map((transaction) =>
      transaction.id === transactionId && transaction.linkedInvoice?.id === invoiceId
        ? { ...transaction, linkedInvoice: null }
        : transaction));
    return load(page, { keepList: true });
  }, [load, page]);

  function openTransactionInvoice(transactionId: string, invoice: LinkedInvoiceSummary, trigger: HTMLButtonElement) {
    const row = trigger.closest<HTMLElement>('li, tr');
    setInvoiceSelection({ transactionId, invoice, ledgerId: getActiveLedgerId(), trigger, row });
  }

  useEffect(() => { setInvoiceSelection(null); }, [activeId]);

  const loadMeta = useCallback(async () => {
    const [accts, cats, pinned, tagList] = await Promise.all([
      apiGet('/api/accounts').catch(() => []),
      apiGet('/api/categories').catch(() => []),
      apiGet('/api/user/settings/pinned-currencies').catch(() => ({ pinnedCurrencies: ['TWD'] })),
      apiGet('/api/tags').catch(() => []),
    ]);
    setAllTags(Array.isArray(tagList) ? tagList : []);
    setAccounts(accts);
    setCategories(cats);
    const pinnedCurrencies = Array.isArray(pinned?.pinnedCurrencies) ? pinned.pinnedCurrencies : ['TWD'];
    const nextDefaultCurrency = String(pinned?.defaultCurrency || 'TWD').toUpperCase();
    setDefaultCurrency(nextDefaultCurrency);
    const accountCurrencies = (Array.isArray(accts) ? accts : []).map((account: any) => String(account.currency || 'TWD').toUpperCase());
    const mergedCurrencies = Array.from(new Set([nextDefaultCurrency, 'TWD', ...pinnedCurrencies, ...accountCurrencies, ...DEFAULT_CURRENCIES]));
    setCurrencyOptions(mergedCurrencies);
    setMetaLoaded(true);
  }, []);

  const updateFilters = useCallback((patch: Partial<typeof EMPTY_FILTERS>) => {
    setPage(1);
    setFilters((current) => ({ ...current, ...patch }));
  }, []);

  const clearFilters = useCallback(() => {
    setPage(1);
    setFilters(EMPTY_FILTERS);
    setSearchDraft('');
  }, []);

  useEffect(() => {
    if (searchDraft === filters.keyword) return;
    const timer = window.setTimeout(() => updateFilters({ keyword: searchDraft }), 300);
    return () => window.clearTimeout(timer);
  }, [filters.keyword, searchDraft, updateFilters]);

  // Keep multi-page selections within the same filters. Changing the search starts a new selection.
  useEffect(() => { setSelected(new Set()); }, [filters]);

  useEffect(() => { loadMeta(); }, [loadMeta]);
  useEffect(() => {
    apiGet('/api/transactions/attachments/storage')
      .then((data) => setPhotoStorageStatus(data))
      .catch(() => setPhotoStorageStatus(null));
  }, []);
  useEffect(() => { load(page); }, [page, load, reloadKey]);

  // 追蹤瀏覽器離線狀態，供清單載入失敗時顯示正確說明（不再誤顯示「尚無資料」）；
  // 並訂閱資料變更事件，讓離線佇列同步成功後（flushOfflineQueue 會 notifyDataChanged）
  // 清單立即重載，使用者才看得到剛同步進來的交易。
  useEffect(() => {
    const goOffline = () => setOffline(true);
    const goOnline = () => setOffline(false);
    const onDataChanged = (event: Event) => {
      const scope = (event as CustomEvent<{ scope?: string }>).detail?.scope;
      if (scope === 'transactions:offline-sync') void load();
    };
    window.addEventListener('offline', goOffline);
    window.addEventListener('online', goOnline);
    window.addEventListener(DATA_CHANGED_EVENT, onDataChanged);
    setOffline(typeof navigator !== 'undefined' && navigator.onLine === false);
    return () => {
      window.removeEventListener('offline', goOffline);
      window.removeEventListener('online', goOnline);
      window.removeEventListener(DATA_CHANGED_EVENT, onDataChanged);
    };
  }, [load]);

  useEffect(() => {
    const nextPage = readPageParam(searchParams);
    const nextPageSize = readPageSizeParam(searchParams);
    const nextFilters = readFilters(searchParams);
    if (nextPage !== page) setPage(nextPage);
    if (nextPageSize !== pageSize) setPageSize(nextPageSize);
    if (JSON.stringify(nextFilters) !== JSON.stringify(filters)) setFilters(nextFilters);
    if (nextFilters.keyword !== filters.keyword && searchDraft === filters.keyword) setSearchDraft(nextFilters.keyword);
  }, [currentQuery]);

  useEffect(() => {
    const params = new URLSearchParams();
    params.set('page', String(page));
    params.set('limit', String(pageSize));
    Object.entries(filters).forEach(([key, value]) => {
      if (value) params.set(key, value);
    });
    const requestedAction = searchParams.get('action');
    if (requestedAction && (requestedAction !== 'add' || !quickCreateHandled)) {
      params.set('action', requestedAction);
      if (requestedAction === 'add') {
        const requestedDate = searchParams.get('date');
        if (requestedDate) params.set('date', requestedDate);
      }
    }
    const nextQuery = params.toString();
    if (nextQuery !== currentQuery) {
      router.replace(`${pathname}?${nextQuery}`, { scroll: false });
    }
  }, [currentQuery, filters, page, pageSize, pathname, quickCreateHandled, router, searchParams]);

  function openAdd(dateOverride?: string, trigger?: HTMLElement) {
    if (!canWrite) return;
    formOrigin.current = trigger ?? null;
    ocrRequestGate.invalidate();
    createAttempt.current = newCreateAttempt();
    const preferredAccount = accounts.find((account: any) => String(account.currency || 'TWD').toUpperCase() === defaultCurrency) || accounts[0];
    const defaultAccountId = preferredAccount?.id || '';
    const nextCurrency = String(preferredAccount?.currency || defaultCurrency || 'TWD').toUpperCase();
    const selectedDate = dateOverride && isCalendarIsoDate(dateOverride) ? dateOverride : today();
    manuallyEditedOcrFields.current = new Set(dateOverride && isCalendarIsoDate(dateOverride) ? ['date'] : []);
    setForm({ ...EMPTY_FORM, date: selectedDate, accountId: defaultAccountId, currency: nextCurrency, fxRate: '' });
    setTransferAccounts({ fromAccountId: defaultAccountId, toAccountId: accounts.find(account => account.id !== defaultAccountId)?.id || '' });
    setFormTagIds([]);
    setEditId(null);
    setFxFeeEdited(false);
    setFormError('');
    setPhotoUploadWarning('');
    setPhotoFiles([]);
    setOcrState(null);
    setEditAttachments([]);
    setEditAttachmentsLoading(false);
    setPendingDeleteIds(new Set());
    setAdvancedOpen(false);
    setDetailsOpen(false);
    setCategorySuggestions([]);
    setSuggestionsHidden(false);
    setModal(true);
  }

  useEffect(() => {
    if (searchParams.get('action') !== 'add') {
      if (quickCreateHandled) setQuickCreateHandled(false);
      return;
    }
    if (!canWrite || !metaLoaded || quickCreateHandled) return;
    setQuickCreateHandled(true);
    openAdd(searchParams.get('date') || undefined);
  }, [canWrite, currentQuery, metaLoaded, pathname, quickCreateHandled, searchParams]);

  // 分類建議：僅在「新增」且摘要與分類皆尚未填寫時查詢，避免覆蓋使用者已做的選擇。
  // 以遞增序號認領回應，避免快速輸入時舊回應覆蓋新結果。
  useEffect(() => {
    const loadId = ++latestSuggestionsLoadId.current;
    if (!modal || editId || suggestionsHidden || form.type === 'transfer') {
      setCategorySuggestions([]);
      setSuggestionsLoading(false);
      return;
    }
    const note = form.note.trim();
    if (note.length < 2) {
      setCategorySuggestions([]);
      setSuggestionsLoading(false);
      return;
    }
    setSuggestionsLoading(true);
    const timer = window.setTimeout(() => {
      const params = new URLSearchParams({ type: form.type, note });
      apiGet(`/api/transactions/suggestions?${params}`)
        .then((data) => {
          if (loadId !== latestSuggestionsLoadId.current) return;
          setCategorySuggestions(Array.isArray(data?.suggestions) ? data.suggestions : []);
        })
        .catch(() => {
          if (loadId === latestSuggestionsLoadId.current) setCategorySuggestions([]);
        })
        .finally(() => {
          if (loadId === latestSuggestionsLoadId.current) setSuggestionsLoading(false);
        });
    }, 350);
    return () => {
      window.clearTimeout(timer);
      if (loadId === latestSuggestionsLoadId.current) latestSuggestionsLoadId.current += 1;
    };
  }, [modal, editId, form.type, form.note, suggestionsHidden]);

  const fetchFxRate = useCallback(async (currency: string) => {
    const normalizedCurrency = String(currency || '').toUpperCase();
    if (!/^[A-Z]{3}$/.test(normalizedCurrency) || normalizedCurrency === 'TWD') {
      setFxLoading(false);
      setForm((current) => current.currency === 'TWD' ? { ...current, fxRate: '' } : current);
      return;
    }

    setFxLoading(true);
    try {
      const refresh = await apiPost('/api/exchange-rates/refresh', { currencies: [normalizedCurrency] });
      const matched = Array.isArray(refresh?.rates)
        ? refresh.rates.find((rate: any) => rate.currency === normalizedCurrency)
        : null;
      if (matched?.rateToTwd) {
        setForm((current) => current.currency === normalizedCurrency ? { ...current, fxRate: String(matched.rateToTwd) } : current);
      }
    } catch (_) {
      try {
        const existing = await apiGet('/api/exchange-rates');
        const matched = Array.isArray(existing?.rates)
          ? existing.rates.find((rate: any) => rate.currency === normalizedCurrency)
          : null;
        if (matched?.rateToTwd) {
          setForm((current) => current.currency === normalizedCurrency ? { ...current, fxRate: String(matched.rateToTwd) } : current);
        }
      } catch (_) {
        // Keep manual entry available when auto fetch fails.
      }
    } finally {
      setFxLoading(false);
    }
  }, []);

  useEffect(() => {
    if (!modal) return;
    if (editId) return;
    if (!form.currency || form.currency === 'TWD') {
      setFxLoading(false);
      return;
    }
    void fetchFxRate(form.currency);
  }, [modal, editId, form.currency, fetchFxRate]);

  function openEdit(tx: any, trigger: HTMLElement) {
    formOrigin.current = trigger;
    if (!canWrite) return;
    ocrRequestGate.invalidate();
    const touchedFields: Array<'amount' | 'date' | 'note'> = ['date'];
    if (tx.originalAmount ?? tx.amount) touchedFields.push('amount');
    if (tx.note) touchedFields.push('note');
    manuallyEditedOcrFields.current = new Set(touchedFields);
    if (tx.type === 'transfer_in' || tx.type === 'transfer_out') {
      setFormError(t('features.transactions.messages.editTransferBlocked'));
      return;
    }
    if (tx.isFxFee) {
      setFormError(t('features.transactions.messages.editFxFeeBlocked'));
      return;
    }
    setForm({
      date: tx.date || today(),
      type: tx.type || 'expense',
      amount: tx.originalAmount ?? tx.amount ?? '',
      categoryId: tx.category_id || tx.categoryId || '',
      accountId: tx.account_id || tx.accountId || '',
      note: tx.note || '',
      excludeFromStats: !!(tx.excludeFromStats ?? tx.exclude_from_stats),
      currency: tx.currency || 'TWD',
      fxRate: tx.fxRate ? String(tx.fxRate) : '',
      fxFee: Number(tx.fxFee) > 0 ? String(Math.round(Number(tx.fxFee))) : '',
    });
    setFormTagIds(Array.isArray(tx.tags) ? tx.tags.map((tag: any) => tag.id) : []);
    setEditId(tx.id);
    setFxFeeEdited(Number(tx.fxFee) > 0);
    setFormError('');
    setPhotoUploadWarning('');
    setPhotoFiles([]);
    setOcrState(null);
    setEditAttachments([]);
    setPendingDeleteIds(new Set());
    setAdvancedOpen(false);
    setDetailsOpen(true);
    setEditAttachmentsLoading(tx.attachmentCount > 0);
    setModal(true);
    if (tx.attachmentCount > 0) {
      apiGet(`/api/transactions/${tx.id}/attachments`)
        .then((data: any) => setEditAttachments(data.attachments || []))
        .catch(() => {})
        .finally(() => setEditAttachmentsLoading(false));
    }
  }

  async function uploadPhotos(transactionId: string) {
    if (photoFiles.length === 0) return;
    const compressed = await Promise.all(photoFiles.map(compressPhoto));
    const data = new FormData();
    compressed.forEach((file) => data.append('photos', file));
    const res = await fetch(`/api/transactions/${transactionId}/attachments`, {
      method: 'POST',
      credentials: 'include',
      headers: getActiveLedgerHeaders(),
      body: data,
    });
    const payload = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(payload.error || `${t('features.transactions.messages.photoUploadFailed')} (HTTP ${res.status})`);
  }

  async function openAttachmentPicker(txId: string) {
    setAttachmentPickerTxId(txId);
    setAttachmentPickerItems([]);
    setAttachmentPickerLoading(true);
    try {
      const data = await apiGet(`/api/transactions/${txId}/attachments`);
      setAttachmentPickerItems(data.attachments || []);
    } catch (_) {}
    setAttachmentPickerLoading(false);
  }

  function invalidateOcrForSource(sourceKey: string) {
    if (ocrState?.running && ocrState.sourceKey === sourceKey) {
      ocrRequestGate.invalidate();
      setOcrState(null);
    }
  }

  function invalidateOcrForTransactionContextChange() {
    ocrRequestGate.invalidate();
    if (ocrState?.running) setOcrState(null);
  }

  function addPhotoFiles(files: FileList | null) {
    const incoming = Array.from(files || []).filter((file) => file.type.startsWith('image/'));
    if (incoming.length === 0) return;
    const keptExisting = editAttachments.filter(a => !pendingDeleteIds.has(a.id)).length;
    setPhotoFiles((current) => {
      const merged = [...current];
      incoming.forEach((file) => {
        const exists = merged.some((item) => item.name === file.name && item.size === file.size && item.lastModified === file.lastModified);
        if (!exists) merged.push(file);
      });
      return merged.slice(0, 5 - keptExisting);
    });
  }

  /**
   * 收據 OCR：辨識影像後「預填」表單（issue #250）。
   * 只更新草稿欄位，不呼叫任何寫入 API；使用者確認後才由 handleSave 儲存。
   * 供應商未設定或辨識失敗時僅顯示訊息，表單維持可手動輸入。
   */
  async function runReceiptOcr(target: { kind: 'file'; index: number } | { kind: 'attachment'; id: string }) {
    const requestId = ocrRequestGate.begin();
    const sourceKey = target.kind === 'file' ? `file:${target.index}` : `attachment:${target.id}`;
    setOcrState({ running: true, status: 'ok', draft: null, message: '', sourceKey });
    try {
      const body: Record<string, string> = {};
      if (target.kind === 'file') {
        const file = photoFiles[target.index];
        if (!file) throw new Error(t('features.transactions.ocrNoFields'));
        body.imageBase64 = await fileToBase64(file);
        if (!ocrRequestGate.isCurrent(requestId)) return;
        body.mimeType = file.type || 'image/jpeg';
      } else {
        if (!editId) throw new Error(t('features.transactions.ocrNoFields'));
        body.transactionId = editId;
        body.attachmentId = target.id;
      }
      const result = await apiPost('/api/transactions/receipt-ocr', body);
      if (!ocrRequestGate.isCurrent(requestId)) return;
      const status = result?.status === 'ok' ? 'ok' : result?.status === 'unavailable' ? 'unavailable' : 'failed';
      const draft: OcrDraft = result?.draft || { amount: null, currency: null, date: null, merchant: null };
      const hasAny = draft.amount !== null || draft.date !== null || draft.merchant !== null;

      if (status === 'ok' && hasAny) {
        setForm((current) => applyReceiptOcrPrefill(current, draft, {
          amount: !manuallyEditedOcrFields.current.has('amount'),
          date: !manuallyEditedOcrFields.current.has('date'),
          note: !manuallyEditedOcrFields.current.has('note'),
        }));
        if (draft.date) manuallyEditedOcrFields.current.add('date');
        setAdvancedOpen(true);
        showToast(t('features.transactions.ocrApplied'), 'success');
      } else if (status === 'unavailable') {
        showToast(t('features.transactions.ocrUnavailable'), 'info');
      } else if (status === 'ok') {
        showToast(t('features.transactions.ocrNoFields'), 'info');
      } else {
        showToast(t('features.transactions.ocrFailed', { message: String(result?.message || '') }), 'error');
      }
      setOcrState({ running: false, status, draft, message: String(result?.message || ''), sourceKey });
    } catch (e: any) {
      if (!ocrRequestGate.isCurrent(requestId)) return;
      // 連線或伺服器錯誤一律降級回手動輸入，不阻擋新增交易。
      showToast(t('features.transactions.ocrFailed', { message: e?.message || '' }), 'error');
      setOcrState({ running: false, status: 'failed', draft: null, message: e?.message || '', sourceKey });
    }
  }

  function closeTransactionModal() {
    ocrRequestGate.invalidate();
    setModal(false);
    if (searchParams.get('action') === 'add') {
      const params = new URLSearchParams(searchParams.toString());
      params.delete('action');
      params.delete('date');
      const nextQuery = params.toString();
      router.replace(nextQuery ? `${pathname}?${nextQuery}` : pathname, { scroll: false });
    }
  }

  async function handleSave(e: React.FormEvent) {
    e.preventDefault();
    if (!canWrite || saving) return;
    if (!isCalendarIsoDate(form.date)) { setDetailsOpen(true); setFormError(t('features.transactions.messages.dateRequired')); return; }
    if (!Number.isFinite(Number(form.amount)) || Number(form.amount) <= 0) { setFormError(t('features.transactions.messages.amountRequired')); return; }
    if (form.type === 'transfer') {
      await handleTransferSave();
      return;
    }
    if (!/^[A-Z]{3}$/.test(form.currency)) { setAdvancedOpen(true); setFormError(t('features.accounts.messages.currencyInvalid')); return; }
    // Freeze the reviewed form snapshot before building the payload; a pending OCR response
    // must not mutate the form after the request has been submitted.
    ocrRequestGate.invalidate();
    setOcrState(null);
    setSaving(true);
    setFormError('');
    const isForex = form.currency && form.currency !== 'TWD';
    const body = {
      date: form.date,
      type: form.type,
      amount: Number(form.amount),
      categoryId: form.categoryId || null,
      accountId: form.accountId || null,
      note: form.note,
      excludeFromStats: form.excludeFromStats,
      ...(form.type === 'income' || form.type === 'expense' ? { tagIds: formTagIds } : {}),
      currency: form.currency || 'TWD',
      ...(isForex && { originalAmount: Number(form.amount) }),
      ...(isForex && form.fxRate ? { fxRate: Number(form.fxRate) } : {}),
      // Foreign-currency credit cards: only send a manually overridden fee.
      ...(overseasApplies && form.fxFee !== '' ? { fxFee: Math.max(0, Number(form.fxFee) || 0) } : {}),
    };
    try {
      let saved: any = null;
      if (editId) {
        saved = await apiPut(`/api/transactions/${editId}`, body);
        for (const id of pendingDeleteIds) {
          await apiDelete(`/api/transactions/${editId}/attachments/${id}`).catch(() => {});
        }
        if (photoFiles.length > 0) {
          try {
            await uploadPhotos(editId);
          } catch (uploadError: any) {
            const message = uploadError.message || t('features.transactions.messages.photoUploadFailed');
            setPhotoUploadWarning(message);
            setFormError(t('features.transactions.updatedWithWarning', { message }));
          }
        }
      } else {
        try {
          saved = await create({ url: '/api/transactions', body });
        } catch (networkError: any) {
          if (!isNetworkError(networkError)) throw networkError;
          // 離線（或連線中斷）：改存本機佇列，恢復連線後由 OfflineSyncStatus 自動送出。
          const { persisted } = enqueueOffline('transaction', body, createAttempt.current.ref);
          if (!persisted) {
            // 本機儲存不可用（隱私模式／配額用盡）：不可謊稱已儲存，必須讓使用者知道。
            setFormError(t('features.offline.saveFailed'));
            setSaving(false);
            return;
          }
          closeTransactionModal();
          // 離線路徑不送出照片；若使用者有選照片必須明確告知會被捨棄（與線上路的警告一致）。
          if (photoFiles.length > 0) {
            showToast(t('features.offline.queuedPhotosSkipped', { count: photoFiles.length }), 'info');
          } else {
            showToast(t('features.offline.queued'), 'info');
          }
          setSaving(false);
          return;
        }
        try {
          await uploadPhotos(saved.id);
        } catch (uploadError: any) {
          const message = uploadError.message || t('features.transactions.messages.photoUploadFailed');
          setPhotoUploadWarning(message);
          setFormError(t('features.transactions.createdWithWarning', { message }));
        }
      }
      // 新增／編輯後留在目前頁碼與篩選（URL 的 page／limit 不變），只重新載入當頁。
      if (editId) formOrigin.current = null;
      closeTransactionModal();
      await load(page);
      notifyDataChanged('transactions');
    } catch (e: any) {
      setFormError(e.message);
    }
    setSaving(false);
  }

  /**
   * 送出新增。上次沒有收到回應時，伺服器可能已經記好：
   * 內容沒改就用同一個識別碼重送，伺服器不會再新增。內容改過就先處理上次那一筆。
   */
  async function create(request: CreateRequest): Promise<any> {
    const { unsure, changed } = createAttempt.current;
    if (unsure && (changed || !sameRequest(unsure, request))) {
      const updated = await settleUnsure(unsure, request);
      if (updated) return updated;
    }
    try {
      return await apiPost(request.url, { ...request.body, clientRef: createAttempt.current.ref });
    } catch (error) {
      if (isRefused(error)) {
        createAttempt.current.unsure = null;
      } else if (isNetworkError(error)) {
        createAttempt.current.unsure = request; // 送出後才斷線時，伺服器也可能已經記好
      } else if (error instanceof ApiResponseError && error.status >= 500) {
        createAttempt.current.unsure = request;
        void load(page); // 其實已經記好時，後面的清單看得到
      }
      throw error;
    }
  }

  /** 弄清楚上次那一筆有沒有記好。直接更新成新內容時回傳那一筆，否則回傳 null，由呼叫端重新新增。 */
  async function settleUnsure(unsure: CreateRequest, request: CreateRequest): Promise<any> {
    try {
      let earlier: any;
      try {
        earlier = await apiPost(unsure.url, { ...unsure.body, clientRef: createAttempt.current.ref });
      } catch (error) {
        if (!isRefused(error)) throw error;
        createAttempt.current.unsure = null; // 舊的內容不合規定，表示沒有記下來
        return null;
      }
      if (unsure.url === request.url && !earlier.transferOut) {
        createAttempt.current.changed = true;
        try {
          await apiPut(`/api/transactions/${earlier.id}`, request.body); // 發票與照片留在同一筆
        } catch (error) {
          void load(page); // 沒收到回應時可能已經改好
          throw error;
        }
        return earlier;
      }
      // 轉帳不能改幣別與對方帳戶，收支也不能改成轉帳，所以刪掉重記。
      await apiDelete(`/api/transactions/${earlier.id ?? earlier.transferOut.id}`);
    } catch (error) {
      // 離線佇列不知道要先處理上次那一筆，所以留在表單，請使用者連線後再存。
      throw isNetworkError(error) ? new Error(t('features.offline.unsureRetry')) : error;
    }
    createAttempt.current = newCreateAttempt();
    void load(page);
    return null;
  }

  async function handleTransferSave() {
    if (!transferAccounts.fromAccountId || !transferAccounts.toAccountId) {
      setFormError(t('features.transactions.messages.transferAccountsRequired'));
      return;
    }
    if (transferAccounts.fromAccountId === transferAccounts.toAccountId) {
      setFormError(t('features.transactions.messages.transferSameAccount'));
      return;
    }
    setSaving(true);
    setFormError('');
    const transferPayload = {
      date: form.date,
      amount: Number(form.amount),
      fromAccountId: transferAccounts.fromAccountId,
      toAccountId: transferAccounts.toAccountId,
      note: form.note,
    };
    try {
      await create({ url: '/api/transactions/transfer', body: transferPayload });
      closeTransactionModal();
      await load(page);
      notifyDataChanged('transactions');
    } catch (e: any) {
      if (isNetworkError(e)) {
        // 離線：整筆轉帳（含配對兩腳）排入佇列，恢復連線後一次送出。
        const { persisted } = enqueueOffline('transfer', transferPayload, createAttempt.current.ref);
        if (!persisted) {
          setFormError(t('features.offline.saveFailed'));
        } else {
          closeTransactionModal();
          showToast(t('features.offline.queued'), 'info');
        }
      } else {
        setFormError(e.message);
      }
    }
    setSaving(false);
  }

  async function handleDelete() {
    if (!deleteId) return;
    try {
      await apiDelete(`/api/transactions/${deleteId}`);
      setDeleteId(null);
      await load(page);
      notifyDataChanged('transactions');
    } catch (e: any) {
      alert(e.message);
    }
  }

  async function handleRestoreCreated() {
    if (!restoreCreatedId) return;
    try {
      await apiPost(`/api/transactions/${restoreCreatedId}/restore-ai-created`);
      setRestoreCreatedId(null);
      await load(page);
      notifyDataChanged('transactions');
    } catch (e: any) {
      alert(e.message);
    }
  }

  async function openRestoreNote(tx: any) {
    setRestoreNoteId(tx.id);
    try {
      const preview = await apiGet(`/api/transactions/${tx.id}/restore-ai-note`);
      setRestoreNotePreview(preview);
    } catch (e: any) {
      alert(e.message);
      setRestoreNoteId(null);
    }
  }

  async function openRepaymentSummary(summaryId: string) {
    setRepaymentSummaryId(summaryId);
    setRepaymentSummary(null);
    setRepaymentSummaryLoading(true);
    try {
      const data = await apiGet(`/api/credit-card-repayment-summaries/${summaryId}`);
      setRepaymentSummary(data);
    } catch (e: any) {
      alert(e.message);
      setRepaymentSummaryId(null);
    }
    setRepaymentSummaryLoading(false);
  }

  async function handleRestoreNote() {
    if (!restoreNoteId) return;
    try {
      await apiPost(`/api/transactions/${restoreNoteId}/restore-ai-note`, { expectedUpdatedAt: restoreNotePreview?.updatedAt });
      setRestoreNoteId(null);
      setRestoreNotePreview(null);
      await load(page);
      notifyDataChanged('transactions');
    } catch (e: any) {
      alert(e.message);
    }
  }

  function selectTransactions(ids: string[], checked: boolean) {
    setSelected(current => {
      const next = new Set(current);
      for (const id of ids) {
        if (!checked) next.delete(id);
        else if (next.size < TRANSACTION_BATCH_LIMIT) next.add(id);
      }
      return next;
    });
  }

  async function handleBatchDelete() {
    if (!canApplyBatch) return;
    if (!confirm(t('features.transactions.batchDeleteConfirm', { count: selected.size }))) return;
    try {
      await apiPost('/api/transactions/batch-delete', { ids: [...selected] });
      setSelected(new Set());
      await load(page);
      notifyDataChanged('transactions');
    } catch (e: any) {
      alert(e.message);
    }
  }

  async function handleBatchUpdate() {
    const ids = [...selected];
    if (!canApplyBatch || !batchModal) return;
    const patch = batchModal === 'category'
      ? { categoryId: batchCategoryId || null }
      : { date: batchDate };
    try {
      const result = await apiPost('/api/transactions/batch-update', { ids, patch });
      setBatchModal(null);
      setSelected(new Set());
      if (result?.skippedIds?.length) showToast(t('features.tags.batchResult', { changed: result.updated, skipped: result.skippedIds.length }));
      await load(page);
      notifyDataChanged('transactions');
    } catch (e: any) {
      alert(e.message);
    }
  }

  async function handleBatchTags() {
    const ids = [...selected];
    if (!canApplyBatch || batchTagIds.length === 0) return;
    try {
      const result = await apiPost('/api/transactions/batch-tags', { ids, tagIds: batchTagIds, action: batchTagAction });
      setBatchModal(null);
      setSelected(new Set());
      showToast(t('features.tags.batchResult', { changed: result?.changed ?? 0, skipped: result?.skippedIds?.length ?? 0 }));
      await load(page);
      notifyDataChanged('transactions');
    } catch (e: any) {
      alert(e.message);
    }
  }

  const toggleId = (list: string[], id: string) => (list.includes(id) ? list.filter((x) => x !== id) : [...list, id]);
  const filterTagIds = filters.tagIds ? filters.tagIds.split(',').filter(Boolean) : [];
  const renderTagChips = (ids: string[], onToggle: (id: string) => void, includeInactive: boolean) => {
    const visible = allTags.filter((tag) => includeInactive || tag.isActive || ids.includes(tag.id));
    if (visible.length === 0) return <p className="text-xs text-slate-500">{t('features.tags.pickerEmpty')}</p>;
    return (
      <div className="flex flex-wrap gap-2">
        {visible.map((tag) => {
          const on = ids.includes(tag.id);
          return (
            <button
              key={tag.id}
              type="button"
              aria-pressed={on}
              onClick={() => onToggle(tag.id)}
              className="min-h-8 rounded-full border px-3 text-xs"
              style={{ borderColor: tag.color, background: on ? tag.color : 'transparent', color: on ? '#fff' : undefined }}
            >
              {tag.name}
            </button>
          );
        })}
      </div>
    );
  };

  const parentIds = new Set(categories.filter((c: any) => c.parentId).map((c: any) => c.parentId));
  const filteredCats = categories.filter((c: any) => !form.type || c.type === form.type);
  const filteredStandalone = filteredCats.filter((c: any) => !c.parentId && !parentIds.has(c.id));
  const filteredParents = filteredCats.filter((c: any) => !c.parentId && parentIds.has(c.id));
  const filteredChildren = filteredCats.filter((c: any) => !!c.parentId);

  const allStandalone = categories.filter((c: any) => !c.parentId && !parentIds.has(c.id));
  const allParents = categories.filter((c: any) => !c.parentId && parentIds.has(c.id));
  const allChildren = categories.filter((c: any) => !!c.parentId);

  const totalPages = pageCount(total, pageSize);
  const atBatchLimit = selected.size >= TRANSACTION_BATCH_LIMIT;
  const anySelectedOnPage = txs.some(tx => selected.has(tx.id));
  const allSelectedOnPage = txs.length > 0 && txs.every(tx => selected.has(tx.id));
  const hasReportAmounts = txs.some(tx => tx.reportCategoryAmount != null);
  const pageTotals = txs.reduce(
    (acc, tx) => {
      const amount = Math.abs(Number(tx.reportCategoryAmount ?? tx.amount) || 0);
      if (tx.type === 'income') acc.income += amount;
      if (tx.type === 'expense') acc.expense += amount;
      return acc;
    },
    { income: 0, expense: 0 }
  );
  const pageNet = pageTotals.income - pageTotals.expense;

  const getCatName = (tx: any) => {
    const cat = categories.find((c: any) => c.id === (tx.category_id || tx.categoryId));
    if (!cat) return tx.cat_name || t('features.common.notRecorded');
    const parent = cat.parentId ? categories.find((c: any) => c.id === cat.parentId) : null;
    return parent ? `${parent.name} › ${cat.name}` : cat.name;
  };

  const getAcctName = (tx: any) => {
    const account = accounts.find((item: any) => item.id === (tx.account_id || tx.accountId));
    return account ? account.name : (tx.account_name || t('features.common.notRecorded'));
  };

  // Overseas card fee applies only to foreign-currency credit-card expenses.
  const selectedAccount = accounts.find((account: any) => account.id === form.accountId) || null;
  const overseasFeeRate = selectedAccount && selectedAccount.category === 'credit_card'
    ? Number(selectedAccount.overseasFeeRate) || 0
    : 0;
  const overseasApplies = form.type === 'expense' && form.currency !== 'TWD' && overseasFeeRate > 0;
  const autoFxFee = (() => {
    if (!overseasApplies) return 0;
    const amt = Number(form.amount);
    const rate = Number(form.fxRate);
    if (!(amt > 0) || !(rate > 0)) return 0;
    return Math.max(0, Math.round(amt * rate * overseasFeeRate / 100));
  })();

  // Auto-fill the fee until the user edits it manually; clear it when not applicable.
  useEffect(() => {
    if (!modal) return;
    if (!overseasApplies) {
      setForm((current) => current.fxFee === '' ? current : { ...current, fxFee: '' });
      return;
    }
    if (fxFeeEdited) return;
    const next = autoFxFee > 0 ? String(autoFxFee) : '';
    setForm((current) => current.fxFee === next ? current : { ...current, fxFee: next });
  }, [modal, overseasApplies, autoFxFee, fxFeeEdited]);

  const activeFilterCount = Object.entries(filters)
    .filter(([key, value]) => !['keyword', 'tagMode', 'categoryMatch', 'categorySource'].includes(key) && Boolean(value)).length;
  const filterControlClass = 'min-h-11 w-full rounded-xl border border-slate-300 bg-white px-3 text-sm text-slate-700 shadow-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary dark:border-slate-700 dark:bg-slate-900 dark:text-slate-100';
  const draftTagIds = filterDraft.tagIds.split(',').filter(Boolean);
  const updateFilterDraft = (patch: Partial<typeof EMPTY_FILTERS>) =>
    setFilterDraft(current => ({ ...current, ...patch }));
  const appliedFilters = [
    filters.type && labelForType(filters.type, t),
    accounts.find(account => account.id === filters.accountId)?.name,
    filters.categoryId === '__uncategorized__' ? t('features.common.uncategorized') : categories.find(category => category.id === filters.categoryId)?.name,
    [filters.dateFrom, filters.dateTo].filter(Boolean).join(' – '),
    filters.excludeTransfer && t('features.transactions.excludeTransfer'),
    filters.includedInStats && t('ux.includedInStats'),
  ].filter(Boolean);
  const exactParentId = filterDraft.categoryMatch === 'exact'
    && allParents.some(parent => parent.id === filterDraft.categoryId)
    ? filterDraft.categoryId
    : '';
  const filterFields = (
    <>
      <label className="flex min-w-0 flex-1 flex-col gap-1 text-xs font-medium text-slate-500" htmlFor="transaction-filter-type">
        {t('features.common.type')}
        <select id="transaction-filter-type" className={filterControlClass} value={filterDraft.type} onChange={(e) => updateFilterDraft({ type: e.target.value })}>
          <option value="">{t('features.transactions.allTypes')}</option>
          <option value="income">{t('features.common.income')}</option>
          <option value="expense">{t('features.common.expense')}</option>
          <option value="transfer" disabled={!!(filterDraft.excludeTransfer || filterDraft.includedInStats)}>{t('features.transactions.transfer')}</option>
          <option value="future">{t('features.transactions.future')}</option>
        </select>
      </label>
      <label className="flex min-w-0 flex-1 flex-col gap-1 text-xs font-medium text-slate-500" htmlFor="transaction-filter-account">
        {t('features.common.account')}
        <select id="transaction-filter-account" className={filterControlClass} value={filterDraft.accountId} onChange={(e) => updateFilterDraft({ accountId: e.target.value })}>
          <option value="">{t('features.transactions.allAccounts')}</option>
          {accounts.map((account: any) => <option key={account.id} value={account.id}>{account.name}</option>)}
        </select>
      </label>
      <label className="flex min-w-0 flex-1 flex-col gap-1 text-xs font-medium text-slate-500" htmlFor="transaction-filter-category">
        {t('features.recurring.category')}
        <select id="transaction-filter-category" className={filterControlClass}
          value={exactParentId ? `exact:${exactParentId}` : filterDraft.categoryId}
          onChange={(e) => {
            const value = e.target.value;
            updateFilterDraft(value.startsWith('exact:')
              ? { categoryId: value.slice(6), categoryMatch: 'exact' }
              : { categoryId: value, categoryMatch: '' });
          }}>
          <option value="">{t('features.transactions.allCategories')}</option>
          <option value="__uncategorized__">{t('features.common.uncategorized')}</option>
          {allStandalone.map((c: any) => <option key={c.id} value={c.id}>{c.name}</option>)}
          {allParents.map((parent: any) => (
            <optgroup key={parent.id} label={parent.name}>
              <option value={parent.id}>{t('features.transactions.parentAll', { name: parent.name })}</option>
              {parent.id === exactParentId && (
                <option value={`exact:${parent.id}`}>{parent.name}</option>
              )}
              {allChildren.filter((c: any) => c.parentId === parent.id).map((c: any) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </optgroup>
          ))}
        </select>
      </label>
      <label className="flex min-w-0 flex-1 flex-col gap-1 text-xs font-medium text-slate-500" htmlFor="transaction-filter-date-from">
        {t('features.transactions.startDateTitle')}
        <input id="transaction-filter-date-from" type="date" className={filterControlClass} max={filterDraft.dateTo || undefined} value={filterDraft.dateFrom} onChange={(e) => updateFilterDraft({ dateFrom: e.target.value })} />
      </label>
      <label className="flex min-w-0 flex-1 flex-col gap-1 text-xs font-medium text-slate-500" htmlFor="transaction-filter-date-to">
        {t('features.transactions.endDateTitle')}
        <input id="transaction-filter-date-to" type="date" className={filterControlClass} min={filterDraft.dateFrom || undefined} value={filterDraft.dateTo} onChange={(e) => updateFilterDraft({ dateTo: e.target.value })} />
      </label>
      {allTags.length > 0 && (
        <div className="flex min-w-0 basis-full flex-col gap-1 text-xs font-medium text-slate-500">
          <span>{t('features.tags.filterLabel')}</span>
          <div className="flex flex-wrap items-center gap-2">
            {renderTagChips(draftTagIds, (id) => { const next = toggleId(draftTagIds, id); updateFilterDraft({ tagIds: next.join(','), tagMode: next.length ? filterDraft.tagMode : '' }); }, true)}
            <select
              aria-label={t('features.tags.filterLabel')}
              className="min-h-8 rounded-lg border border-slate-300 bg-white px-2 text-xs dark:border-slate-700 dark:bg-slate-900"
              value={filterDraft.tagMode || 'any'}
              disabled={draftTagIds.length < 2}
              onChange={(e) => updateFilterDraft({ tagMode: e.target.value === 'all' ? 'all' : '' })}
            >
              <option value="any">{t('features.tags.modeAny')}</option>
              <option value="all">{t('features.tags.modeAll')}</option>
            </select>
          </div>
        </div>
      )}
      <label className="flex min-h-11 shrink-0 items-center gap-2 text-sm font-medium text-slate-600 dark:text-slate-300" htmlFor="transaction-filter-exclude-transfer">
        <input
          id="transaction-filter-exclude-transfer"
          type="checkbox"
          className="h-4 w-4 rounded border-slate-300 text-primary focus:ring-2 focus:ring-primary dark:border-slate-700 dark:bg-slate-900"
          checked={filterDraft.excludeTransfer === '1'}
          onChange={(e) => updateFilterDraft({
            excludeTransfer: e.target.checked ? '1' : '',
            type: e.target.checked && filterDraft.type === 'transfer' ? '' : filterDraft.type,
          })}
        />
        {t('features.transactions.excludeTransfer')}
      </label>
      <label className="flex min-h-11 shrink-0 items-center gap-2 text-sm font-medium text-slate-600 dark:text-slate-300">
        <input
          type="checkbox"
          className="h-4 w-4 rounded border-slate-300 text-primary focus:ring-2 focus:ring-primary dark:border-slate-700 dark:bg-slate-900"
          checked={filterDraft.includedInStats === '1'}
          onChange={e => updateFilterDraft({
            includedInStats: e.target.checked ? '1' : '',
            type: e.target.checked && filterDraft.type === 'transfer' ? '' : filterDraft.type,
          })}
        />
        {t('ux.includedInStats')}
      </label>
    </>
  );

  return (
    <div className="page active space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-3">
          <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--primary-light-bg)' }} aria-hidden="true">
            <KawaiiLedgerBookIcon size={22} />
          </span>
          <h2 ref={pageHeading} tabIndex={-1} className="page-title">{t('features.transactions.title')}</h2>
        </div>
        {canWrite && (
          <Button type="button" className="min-h-11 gap-2" disabled={!metaLoaded} onClick={event => openAdd(undefined, event.currentTarget)}>
            <KawaiiPlusHeartIcon size={18} aria-hidden="true" /> {t('mobileLegacy.addTransaction')}
          </Button>
        )}
      </div>

      {!modal && formError && <p role="alert" className="text-sm text-destructive">{formError}</p>}
      <div className="flex items-center gap-2">
        <label className="relative min-w-0 flex-1" htmlFor="transaction-search">
          <span className="sr-only">{t('features.transactions.searchPlaceholder')}</span>
          <KawaiiSearchGlassIcon size={18} className="pointer-events-none absolute start-3 top-1/2 -translate-y-1/2 text-[var(--text-muted)]" aria-hidden="true" />
          <input id="transaction-search" type="search" className="min-h-11 w-full rounded-2xl border border-[var(--border)] bg-[var(--surface)] pe-3 ps-10 text-sm text-[var(--text)] shadow-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary" placeholder={t('features.transactions.searchPlaceholder')} value={searchDraft} onChange={(e) => setSearchDraft(e.target.value)} />
        </label>
        <Button type="button" variant="outline" className="min-h-11 gap-2 rounded-2xl"
          aria-expanded={filtersOpen} aria-controls="transaction-filters"
          onClick={() => { if (!filtersOpen) setFilterDraft(filters); setFiltersOpen(!filtersOpen); }}>
          <SlidersHorizontal size={17} aria-hidden="true" />
          {t('mobileLegacy.filter')}{activeFilterCount > 0 ? ` (${activeFilterCount})` : ''}
        </Button>
      </div>

      {appliedFilters.length > 0 && (
        <ul className="flex flex-wrap gap-2 text-sm text-[var(--text-secondary)]">
          {appliedFilters.map((label, index) => (
            <li key={index} className="inline-flex items-center gap-1.5 rounded-full border px-3 py-1 text-xs font-medium" style={{ background: 'var(--primary-light-bg)', borderColor: 'var(--border)', color: 'var(--text)' }}>
              <KawaiiTagRibbonIcon size={13} aria-hidden="true" />
              <span>{label}</span>
            </li>
          ))}
        </ul>
      )}

      <div id="transaction-filters" hidden={!filtersOpen}>
        {filtersOpen && (
          <form className="grid gap-3 rounded-xl border border-[var(--border)] bg-[var(--surface)] p-4 sm:grid-cols-2 lg:grid-cols-3"
            onSubmit={(event) => {
              event.preventDefault();
              updateFilters({ ...filterDraft, keyword: searchDraft });
              setFiltersOpen(false);
            }}>
            {filterFields}
            <div className="col-span-full flex flex-wrap justify-end gap-2">
              <Button type="button" variant="outline" className="min-h-11" onClick={() => { clearFilters(); setFilterDraft(EMPTY_FILTERS); }}>{t('common.clear')}</Button>
              <Button type="submit" className="min-h-11">{t('mobileLegacy.apply')}</Button>
            </div>
          </form>
        )}
      </div>

      <div className="tx-actions flex flex-wrap gap-2 items-center">
        {canApplyBatch && (
          <>
            <Button type="button" variant="outline" className="min-h-11 gap-2" onClick={() => setBatchModal('category')}><Tags size={17} aria-hidden="true" /> {t('features.transactions.batchCategory')}</Button>
            <Button type="button" variant="outline" className="min-h-11 gap-2" onClick={() => { setBatchTagIds([]); setBatchTagAction('add'); setBatchModal('tags'); }}><Tags size={17} aria-hidden="true" /> {t('features.tags.batchTitle')}</Button>
            <Button type="button" variant="outline" className="min-h-11 gap-2" onClick={() => { setBatchDate(today()); setBatchModal('date'); }}><CalendarDays size={17} aria-hidden="true" /> {t('features.transactions.batchDate')}</Button>
            <Button type="button" variant="destructive" className="min-h-11 gap-2" onClick={handleBatchDelete}><Trash2 size={17} aria-hidden="true" /> {t('features.transactions.deleteSelected', { count: selected.size })}</Button>
            {atBatchLimit && <span role="status">{t('features.transactions.batchLimit', { count: TRANSACTION_BATCH_LIMIT })}</span>}
          </>
        )}
        {!loading && !loadFailed && <span className="tx-count" aria-live="polite">
          {filterTagIds.length > 0
            ? t('features.tags.filterSummary', {
                tags: filterTagIds.map((id) => allTags.find((tag) => tag.id === id)?.name || id).join(', '),
                mode: filters.tagMode === 'all' ? t('features.tags.modeAll') : t('features.tags.modeAny'),
                count: total,
              })
            : t('common.totalRecords', { count: total })}
        </span>}
        <label className="ms-auto flex items-center gap-2 text-sm text-slate-500">
          {t('common.perPage')}
          <select
            value={pageSize}
            onChange={(e) => {
              setPageSize(Number(e.target.value));
              setPage(1);
            }}
            className="min-h-11 rounded-xl border border-slate-300 bg-white px-2 text-sm text-slate-700 shadow-sm dark:border-slate-700 dark:bg-slate-900 dark:text-slate-100"
          >
            {PAGE_SIZE_OPTIONS.map((size) => <option key={size} value={size}>{t('common.recordsUnit', { count: size })}</option>)}
          </select>
        </label>
      </div>

      {!loading && !loadFailed && txs.length > 0 && <div className="tx-page-summary" aria-label={t('features.transactions.pageSummaryAria')}>
        <div className="tx-page-summary-item flex items-center gap-3 rounded-2xl">
          <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--income-bg)' }} aria-hidden="true">
            <KawaiiIncomeLeafIcon size={20} />
          </span>
          <div className="min-w-0">
            <span className="tx-page-summary-label">{t('features.transactions.pageIncome')}</span>
            <strong className="tx-page-summary-value amount-income tabular-nums">{fmt(pageTotals.income, locale)}</strong>
          </div>
        </div>
        <div className="tx-page-summary-item flex items-center gap-3 rounded-2xl">
          <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--expense-bg)' }} aria-hidden="true">
            <KawaiiExpenseBerryIcon size={20} />
          </span>
          <div className="min-w-0">
            <span className="tx-page-summary-label">{hasReportAmounts ? t('features.transactions.pageReportExpense') : t('features.transactions.pageExpense')}</span>
            <strong className="tx-page-summary-value amount-expense tabular-nums">{fmt(pageTotals.expense, locale)}</strong>
          </div>
        </div>
        <div className="tx-page-summary-item flex items-center gap-3 rounded-2xl">
          <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--net-bg)' }} aria-hidden="true">
            <KawaiiNetCrownIcon size={20} />
          </span>
          <div className="min-w-0">
            <span className="tx-page-summary-label">{t('features.transactions.pageTotal')}</span>
            <strong className={`tx-page-summary-value tabular-nums ${pageNet >= 0 ? 'amount-income' : 'amount-expense'}`}>
              {pageNet >= 0 ? '+' : '-'}{fmt(Math.abs(pageNet), locale)}
            </strong>
          </div>
        </div>
      </div>}

      {loading && <p className="empty-hint" role="status">{t('common.loading')}</p>}
      {!loading && loadFailed && (
        <div className="empty-state" role="status">
          <p className="empty-state-title">{t(offline ? 'features.offline.listUnavailable' : 'ux.transactionLoadFailed')}</p>
          <Button type="button" variant="outline" onClick={() => void load()}>{t('mobileLegacy.retry')}</Button>
        </div>
      )}
      {!loading && !loadFailed && txs.length === 0 && (
        <div className="empty-state rounded-2xl border border-dashed border-[var(--border-strong)] bg-[var(--surface)]">
          <KawaiiEmptyState variant="cat" size={84} aria-hidden="true" />
          {activeFilterCount || filters.keyword ? (
            <>
              <p className="empty-state-title">{t('mobileLegacy.noTransactionsMatchTheseFilters')}</p>
              <Button type="button" variant="outline" onClick={() => { clearFilters(); setFilterDraft(EMPTY_FILTERS); }}>{t('mobileLegacy.clearFilters')}</Button>
            </>
          ) : (
            <>
              <p className="empty-state-title">{t('features.transactions.empty')}</p>
              {canWrite && <p className="empty-state-hint">{t('ux.emptyLedgerHint')}</p>}
            </>
          )}
        </div>
      )}

      {!loading && !loadFailed && txs.length > 0 && (
        <>
        <ul className="space-y-3 md:hidden" aria-busy={loading}>
          {txs.map((tx) => {
            const isTransfer = tx.type === 'transfer_in' || tx.type === 'transfer_out';
            const isFuture = tx.date > today();
            const isIncome = tx.type === 'income' || tx.type === 'transfer_in';
                const entry = formatLedgerEntry({
                  amount: tx.amount, originalAmount: tx.original_amount, currency: tx.currency, incoming: isIncome, locale,
                });
            const catLabel = isTransfer ? t('features.common.notRecorded') : getCatName(tx);
            const transactionLabel = `${labelForType(tx.type, t)} · ${catLabel} · ${tx.date} · ${fmt(tx.amount, locale)}`;
            return (
              <li key={tx.id} tabIndex={-1} className={`rounded-2xl border p-4 shadow-sm ${selected.has(tx.id) ? 'border-primary bg-primary/5' : 'border-[var(--border)] bg-[var(--surface)]'}`}>
                <div className="flex items-start gap-3">
                  {canWrite && (
                  <label className="-m-2 flex h-11 w-11 shrink-0 cursor-pointer items-start justify-center p-2" aria-label={`${t('features.common.actions')}: ${transactionLabel}`}>
                    <input
                      type="checkbox"
                      className="h-5 w-5 accent-primary"
                      checked={selected.has(tx.id)}
                      disabled={atBatchLimit && !selected.has(tx.id)}
                      onChange={(e) => selectTransactions([tx.id], e.target.checked)}
                    />
                  </label>
                  )}
                  <div className="min-w-0 flex-1">
                    <div className="flex items-start justify-between gap-3">
                      <div className="flex min-w-0 items-center gap-2.5">
                        <span
                          className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl"
                          style={{ background: isTransfer ? 'var(--net-bg)' : isIncome ? 'var(--income-bg)' : 'var(--expense-bg)' }}
                          aria-hidden="true"
                        >
                          <KawaiiCategoryIcon category={isTransfer ? 'transfer' : catLabel} type={isTransfer ? 'transfer' : tx.type} size={20} />
                        </span>
                        <div className="min-w-0">
                          <span className={`badge badge-${tx.type}`}>{labelForType(tx.type, t)}</span>
                          <h3 className="mt-1 truncate text-base font-semibold text-[var(--text)]">
                            {catLabel}
                          </h3>
                        </div>
                      </div>
                      <div className={`max-w-[54%] shrink-0 break-words text-end text-sm font-bold tabular-nums ${isIncome ? 'amount-income' : 'amount-expense'}`}>
                        {entry.amount}
                        {entry.original && <div className="mt-1 text-xs font-normal text-[var(--text-secondary)]">{entry.original}</div>}
                        {tx.reportCategoryAmount != null && tx.reportCategoryAmount !== Number(tx.amount) && (
                          <div className="mt-1 text-xs font-normal text-[var(--text-secondary)]">
                            {t('features.transactions.reportCategoryAmount', { amount: fmt(tx.reportCategoryAmount, locale) })}
                          </div>
                        )}
                      </div>
                    </div>
                    <dl className="mt-3 grid grid-cols-2 gap-x-3 gap-y-2 text-xs text-[var(--text-muted)]">
                      <div><dt className="sr-only">{t('features.common.date')}</dt><dd className="tabular-nums">{tx.date}{isFuture ? ` · ${t('features.transactions.future')}` : ''}</dd></div>
                      <div className="text-right"><dt className="sr-only">{t('features.common.account')}</dt><dd className="truncate">{getAcctName(tx)}{tx.toAccountId ? ` → ${accounts.find((account: any) => account.id === tx.toAccountId)?.name || t('features.common.notRecorded')}` : ''}</dd></div>
                    </dl>
                    {(tx.note || tx.isFxFee || tx.sourceRecurringName || tx.excludeFromStats || tx.aiCreated || tx.noteAiModified || tx.repaymentSummaryId) && (
                      <div className="mt-3 space-y-1 border-t border-[var(--border)] pt-3 text-xs text-[var(--text-muted)]">
                        {tx.note && <p className="break-words text-[var(--text-secondary)]">{tx.note}</p>}
                        {tx.isFxFee && <p className="text-amber-600">{t('features.transactions.fxFee')}</p>}
                        {tx.aiCreated && <p className="inline-flex items-center gap-1 text-[var(--income)]"><KawaiiSparkleIcon size={12} aria-hidden="true" />{t('features.transactions.aiCreated')}</p>}
                        {tx.noteAiModified && <p className="text-sky-600">{t('features.transactions.noteAiModified')}</p>}
                        {tx.repaymentSummaryId && <button type="button" className="text-sky-600 hover:underline" onClick={() => openRepaymentSummary(tx.repaymentSummaryId)}>{t('features.transactions.viewRepaymentAllocation')}</button>}
                        {tx.sourceRecurringName && <p className="inline-flex items-center gap-1"><KawaiiRecurringLoopIcon size={12} aria-hidden="true" />{t('features.transactions.source', { name: tx.sourceRecurringName })}</p>}
                        {tx.excludeFromStats && <p>{t('features.common.excludeFromStats')}</p>}
                      </div>
                    )}
                    {tx.linkedInvoice && (
                      <TransactionInvoiceButton invoice={tx.linkedInvoice}
                        onOpen={(trigger) => openTransactionInvoice(tx.id, tx.linkedInvoice, trigger)} />
                    )}
                    <div className="mt-3 flex items-center justify-between gap-2 border-t border-slate-100 pt-2 dark:border-slate-800">
                      <div className="min-w-0 flex-1">
                        {tx.attachmentCount > 0 && tx.firstAttachmentId && (
                          tx.attachmentCount === 1 ? (
                            <a className="inline-flex min-h-11 items-center gap-2 px-2 text-xs font-medium text-sky-600" href={activeLedgerFileUrl(`/api/transactions/${tx.id}/attachments/${tx.firstAttachmentId}/file`)} target="_blank" rel="noreferrer">
                              <Image size={17} aria-hidden="true" /> {t('features.transactions.photoOne')}
                            </a>
                          ) : (
                            <button type="button" className="inline-flex min-h-11 items-center gap-2 px-2 text-xs font-medium text-sky-600" onClick={() => openAttachmentPicker(tx.id)}>
                              <Images size={17} aria-hidden="true" /> {t('features.transactions.photoCount', { count: tx.attachmentCount })}
                            </button>
                          )
                        )}
                      </div>
                      <div className="flex shrink-0 items-center gap-1">
                        <Button type="button" variant="ghost" className="min-h-11 px-2 text-xs" aria-label={t('ux.viewTransactionDetails')} onClick={() => openTransactionDetails(tx)}><Eye size={16} aria-hidden="true" />{t('ux.viewTransactionDetails')}</Button>
                        {canWrite && <>
                        {!isTransfer && !tx.isFxFee && (
                          <Button type="button" variant="ghost" size="icon" aria-label={`${t('common.edit')}: ${transactionLabel}`} onClick={event => openEdit(tx, event.currentTarget)}><Pencil size={18} aria-hidden="true" /></Button>
                        )}
                        {tx.aiCreated && (
                          <Button type="button" variant="ghost" size="icon" aria-label={`${t('features.transactions.restoreCreated')}: ${transactionLabel}`} title={t('features.transactions.restoreCreated')} onClick={() => setRestoreCreatedId(tx.id)}><Undo2 size={18} aria-hidden="true" /></Button>
                        )}
                        {tx.noteAiModified && (
                          <Button type="button" variant="ghost" size="icon" aria-label={`${t('features.transactions.restoreNote')}: ${transactionLabel}`} title={t('features.transactions.restoreNote')} onClick={() => openRestoreNote(tx)}><RotateCcw size={18} aria-hidden="true" /></Button>
                        )}
                        <Button type="button" variant="ghost" size="icon" className="text-destructive" aria-label={`${t('common.delete')}: ${transactionLabel}`} onClick={() => setDeleteId(tx.id)}><Trash2 size={18} aria-hidden="true" /></Button>
                        </>}
                      </div>
                    </div>
                  </div>
                </div>
              </li>
            );
          })}
        </ul>
        <TableScrollArea className="table-wrap hidden md:block" label={t('features.transactions.title')}>
          <table className="data-table tx-data-table">
            <thead>
              <tr>
                {canWrite && <th><input
                  type="checkbox"
                  aria-label={t('features.transactions.title')}
                  checked={allSelectedOnPage}
                  ref={input => { if (input) input.indeterminate = anySelectedOnPage && !allSelectedOnPage; }}
                  disabled={atBatchLimit && !anySelectedOnPage}
                  onChange={e => selectTransactions(txs.map(tx => tx.id), e.target.checked && !atBatchLimit)}
                /></th>}
                <th>{t('features.common.date')}</th>
                <th>{t('features.common.type')}</th>
                <th>{t('features.recurring.category')}</th>
                <th>{t('features.common.account')}</th>
                <th>{t('features.common.note')}</th>
                <th className="!text-end">{t('features.common.amount')}</th>
                <th>{t('features.common.actions')}</th>
              </tr>
            </thead>
            <tbody>
              {txs.map((tx) => {
                const isTransfer = tx.type === 'transfer_in' || tx.type === 'transfer_out';
                const isIncome = tx.type === 'income' || tx.type === 'transfer_in';
                const entry = formatLedgerEntry({
                  amount: tx.amount, originalAmount: tx.original_amount, currency: tx.currency, incoming: isIncome, locale,
                });
                const isFuture = tx.date > today();
                return (
                  <tr key={tx.id} tabIndex={-1} className={selected.has(tx.id) ? 'row-selected' : ''}>
                    {canWrite && (
                    <td>
                      <input
                          type="checkbox"
                          aria-label={`${t('features.common.actions')}: ${labelForType(tx.type, t)} · ${getCatName(tx)} · ${tx.date}`}
                        checked={selected.has(tx.id)}
                        disabled={atBatchLimit && !selected.has(tx.id)}
                        onChange={(e) => selectTransactions([tx.id], e.target.checked)}
                      />
                    </td>
                    )}
                    <td>
                      <div className="whitespace-nowrap tabular-nums">{tx.date}</div>
                      {isFuture && <div className="text-xs text-amber-600">{t('features.transactions.future')}</div>}
                    </td>
                    <td className="whitespace-nowrap"><span className={`badge badge-${tx.type}`}>{labelForType(tx.type, t)}</span></td>
                    <td><span className="inline-flex items-center gap-2"><span aria-hidden="true" className="inline-flex h-7 w-7 shrink-0 items-center justify-center rounded-xl" style={{ background: isTransfer ? 'var(--net-bg)' : tx.type === 'income' ? 'var(--income-bg)' : 'var(--expense-bg)' }}><KawaiiCategoryIcon category={isTransfer ? 'transfer' : getCatName(tx)} type={isTransfer ? 'transfer' : tx.type} size={16} aria-hidden="true" /></span><span>{isTransfer ? t('features.common.notRecorded') : getCatName(tx)}</span></span></td>
                    <td className="break-words">{getAcctName(tx)}{tx.toAccountId ? ` -> ${accounts.find((account: any) => account.id === tx.toAccountId)?.name || t('features.common.notRecorded')}` : ''}</td>
                    <td>
                      <div className="break-words">{tx.note || t('features.common.notRecorded')}</div>
                      {tx.linkedInvoice && (
                        <TransactionInvoiceButton invoice={tx.linkedInvoice}
                          onOpen={(trigger) => openTransactionInvoice(tx.id, tx.linkedInvoice, trigger)} />
                      )}
                      {Array.isArray(tx.tags) && tx.tags.length > 0 && (
                        <div className="mt-1 flex flex-wrap gap-1">
                          {tx.tags.map((tag: any) => (
                            <span key={tag.id} className="inline-flex items-center gap-1 rounded-full border px-2 text-xs" style={{ borderColor: tag.color }}>
                              <KawaiiTagRibbonIcon size={11} aria-hidden="true" />
                              {tag.name}
                            </span>
                          ))}
                        </div>
                      )}
                      {tx.isFxFee && <div className="text-xs text-amber-600">{t('features.transactions.fxFee')}</div>}
                      {tx.aiCreated && <div className="inline-flex items-center gap-1 text-xs text-[var(--income)]"><KawaiiSparkleIcon size={11} aria-hidden="true" />{t('features.transactions.aiCreated')}</div>}
                      {tx.noteAiModified && <div className="text-xs text-sky-600">{t('features.transactions.noteAiModified')}</div>}
                      {tx.repaymentSummaryId && <button type="button" className="text-xs text-sky-600 hover:underline" onClick={() => openRepaymentSummary(tx.repaymentSummaryId)}>{t('features.transactions.viewRepaymentAllocation')}</button>}
                      {tx.sourceRecurringName && <div className="inline-flex items-center gap-1 text-xs text-[var(--text-muted)]"><KawaiiRecurringLoopIcon size={11} aria-hidden="true" />{t('features.transactions.source', { name: tx.sourceRecurringName })}</div>}
                      {tx.excludeFromStats && <div className="text-xs text-[var(--text-muted)]">{t('features.common.excludeFromStats')}</div>}
                      {tx.attachmentCount > 0 && tx.firstAttachmentId && (
                        tx.attachmentCount === 1 ? (
                          <a
                            className="mt-1 inline-flex items-center gap-1 text-xs font-medium text-sky-600 hover:text-sky-700"
                            href={activeLedgerFileUrl(`/api/transactions/${tx.id}/attachments/${tx.firstAttachmentId}/file`)}
                            target="_blank"
                            rel="noreferrer"
                          >
                            <Image size={13} strokeWidth={1.8} aria-hidden="true" />
                            {t('features.transactions.photoOne')}
                          </a>
                        ) : (
                          <button
                            type="button"
                            className="mt-1 inline-flex items-center gap-1 text-xs font-medium text-sky-600 hover:text-sky-700"
                            onClick={() => openAttachmentPicker(tx.id)}
                          >
                            <Images size={13} strokeWidth={1.8} aria-hidden="true" />
                            {t('features.transactions.photoCount', { count: tx.attachmentCount })}
                          </button>
                        )
                      )}
                    </td>
                    <td className={`whitespace-nowrap text-end tabular-nums ${isIncome ? 'amount-income' : 'amount-expense'}`}>
                      {entry.amount}
                      {entry.original && <div className="text-xs text-[var(--text-secondary)]">{entry.original}</div>}
                      {tx.reportCategoryAmount != null && tx.reportCategoryAmount !== Number(tx.amount) && (
                        <div className="text-xs text-[var(--text-secondary)]">
                          {t('features.transactions.reportCategoryAmount', { amount: fmt(tx.reportCategoryAmount, locale) })}
                        </div>
                      )}
                    </td>
                    <td>
                      <button type="button" className="btn-icon" title={t('ux.viewTransactionDetails')} aria-label={t('ux.viewTransactionDetails')} onClick={() => openTransactionDetails(tx)}><Eye size={15} strokeWidth={1.8} aria-hidden="true" /></button>
                      {canWrite && <>
                      {!isTransfer && !tx.isFxFee && <button className="btn-icon" title={t('common.edit')} aria-label={`${t('common.edit')}: ${getCatName(tx)} · ${tx.date}`} onClick={event => openEdit(tx, event.currentTarget)}><Pencil size={15} strokeWidth={1.8} aria-hidden="true" /></button>}
                      {tx.aiCreated && <button className="btn-icon" title={t('features.transactions.restoreCreated')} aria-label={`${t('features.transactions.restoreCreated')}: ${getCatName(tx)} · ${tx.date}`} onClick={() => setRestoreCreatedId(tx.id)}><RotateCcw size={15} strokeWidth={1.8} aria-hidden="true" /></button>}
                      {tx.noteAiModified && <button className="btn-icon" title={t('features.transactions.restoreNote')} aria-label={`${t('features.transactions.restoreNote')}: ${getCatName(tx)} · ${tx.date}`} onClick={() => openRestoreNote(tx)}><Undo2 size={15} strokeWidth={1.8} aria-hidden="true" /></button>}
                      <button className="btn-icon danger" title={t('common.delete')} aria-label={`${t('common.delete')}: ${getCatName(tx)} · ${tx.date}`} onClick={() => setDeleteId(tx.id)}><Trash2 size={15} strokeWidth={1.8} aria-hidden="true" /></button>
                      </>}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </TableScrollArea>
        </>
      )}

      {!loading && !loadFailed && totalPages > 1 && (
        <div className="pagination">
          <Button type="button" variant="outline" className="min-h-11" disabled={page <= 1} onClick={() => setPage((current) => current - 1)}>‹ {t('common.previousPage')}</Button>
          <span className="page-info">{page} / {totalPages}</span>
          <Button type="button" variant="outline" className="min-h-11" disabled={page >= totalPages} onClick={() => setPage((current) => current + 1)}>{t('common.nextPage')} ›</Button>
        </div>
      )}

      {invoiceSelection && getActiveLedgerId() === invoiceSelection.ledgerId && (
        <TransactionInvoiceDialog selection={invoiceSelection} categories={categories} canWrite={canWrite}
          onClose={() => setInvoiceSelection(null)} onBindingChanged={refreshInvoiceLinks}
          onItemCategoriesChanged={() => { void load(page, { keepList: true }); }} />
      )}
      <Dialog open={modal && canWrite} onOpenChange={(open) => {
        if (saving) return;
        if (!open) {
          closeTransactionModal();
        } else {
          setModal(true);
        }
      }}>
        <DialogContent
          className="max-h-[calc(100dvh-1rem)] overflow-y-auto sm:max-w-lg"
          finalFocus={() => {
            const origin = formOrigin.current;
            return origin?.isConnected && origin.getClientRects().length ? origin : pageHeading.current;
          }}
        >
          <DialogHeader>
            <DialogTitle className="flex items-center gap-2">
              <KawaiiPlusHeartIcon size={20} aria-hidden="true" />
              <span>{editId ? t('features.transactions.edit') : t('mobileLegacy.addTransaction')}</span>
            </DialogTitle>
          </DialogHeader>
          <form onSubmit={handleSave} className="space-y-3">
            <div className="flex flex-col gap-1">
              <span className="text-sm font-medium text-gray-700 dark:text-slate-200">{t('features.common.type')}</span>
              <div className={editId ? 'grid grid-cols-2 gap-2' : 'grid grid-cols-3 gap-2'} role="group" aria-label={t('features.common.type')}>
                {(editId ? ['expense', 'income'] : ['expense', 'income', 'transfer']).map((type) => (
                  <button
                    key={type}
                    type="button"
                    aria-pressed={form.type === type}
                    style={form.type === type ? { background: 'var(--primary-solid)', borderColor: 'var(--primary-solid)' } : undefined}
                    className={`min-h-11 rounded-xl border px-3 text-sm font-semibold transition-colors ${form.type === type ? 'text-white' : 'border-slate-300 bg-white text-slate-700 hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-100'}`}
                    onClick={() => {
                      if (form.type === type) return;
                      invalidateOcrForTransactionContextChange();
                      setFormError('');
                      setForm((current) => ({ ...current, type, categoryId: '' }));
                    }}
                  >
                    {labelForType(type, t)}
                  </button>
                ))}
              </div>
            </div>
            <div className="flex flex-col gap-1">
              <label htmlFor="transaction-amount" className="text-sm font-medium text-gray-700 dark:text-slate-200">
                {t('features.transactions.amountRequiredLabel')}
                {' · '}{form.type === 'transfer' ? accounts.find(account => account.id === transferAccounts.fromAccountId)?.currency || 'TWD' : form.currency}
              </label>
              <input id="transaction-amount" type="number" required min="0.01" step="any" inputMode="decimal" autoFocus={!editId} placeholder="0" className="min-h-12 w-full rounded-xl border border-gray-300 px-3 text-lg font-semibold shadow-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary dark:border-slate-700 dark:bg-slate-900" value={form.amount} onChange={(e) => { manuallyEditedOcrFields.current.add('amount'); setForm((current) => ({ ...current, amount: e.target.value })); }} />
            </div>
            {form.type === 'transfer' ? (
              <div className="grid gap-3 sm:grid-cols-2">
                {([['fromAccountId', 'transferOut'], ['toAccountId', 'transferIn']] as const).map(([key, label]) => (
                  <label key={key} className="flex min-w-0 flex-col gap-1 text-sm font-medium">
                    {t(`features.transactions.${label}`)}
                    <select required className={filterControlClass} value={transferAccounts[key]}
                      onChange={(event) => setTransferAccounts(current => ({ ...current, [key]: event.target.value }))}>
                      <option value="">{t('features.transactions.selectPlaceholder')}</option>
                      {accounts.map(account => (
                        <option key={account.id} value={account.id}>{account.name} ({account.currency || 'TWD'})</option>
                      ))}
                    </select>
                  </label>
                ))}
              </div>
            ) : (
              <>
            <div className="flex flex-col gap-1">
              <label htmlFor="transaction-category" className="text-sm font-medium text-gray-700 dark:text-slate-200">{t('features.recurring.category')}</label>
              <select id="transaction-category" className="min-h-11 w-full rounded-xl border border-gray-300 px-3 shadow-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary dark:border-slate-700 dark:bg-slate-900" value={form.categoryId} onChange={(e) => setForm((current) => ({ ...current, categoryId: e.target.value }))}>
                <option value="">{t('features.common.uncategorized')}</option>
                {filteredStandalone.map((c: any) => <option key={c.id} value={c.id}>{c.name}</option>)}
                {filteredParents.map((parent: any) => (
                  <optgroup key={parent.id} label={parent.name}>
                    {filteredChildren.filter((c: any) => c.parentId === parent.id).map((c: any) => (
                      <option key={c.id} value={c.id}>{c.name}</option>
                    ))}
                  </optgroup>
                ))}
              </select>
              {!editId && suggestionsLoading && (
                <p className="text-xs text-slate-500">{t('features.smartAssist.loading')}</p>
              )}
              {!editId && !suggestionsHidden && !suggestionsLoading && categorySuggestions.length > 0 && (
                <div className="mt-1 rounded-xl border border-sky-200 bg-sky-50 p-2 dark:border-sky-900 dark:bg-sky-950/40">
                  <div className="flex items-center justify-between gap-2">
                    <span className="inline-flex items-center gap-1.5 text-xs font-semibold text-sky-800 dark:text-sky-200"><KawaiiSparkleIcon size={13} aria-hidden="true" />{t('features.smartAssist.suggestionTitle')}</span>
                    <button
                      type="button"
                      className="text-xs font-medium text-slate-500 hover:text-slate-700 dark:hover:text-slate-300"
                      onClick={() => { setSuggestionsHidden(true); setCategorySuggestions([]); }}
                    >
                      {t('features.smartAssist.hideSuggestions')}
                    </button>
                  </div>
                  <div className="mt-1.5 flex flex-wrap gap-1.5">
                    {categorySuggestions.map((suggestion) => (
                      <button
                        key={suggestion.categoryId}
                        type="button"
                        aria-pressed={form.categoryId === suggestion.categoryId}
                        title={t('features.smartAssist.confidenceHint', {
                          percent: Math.round(suggestion.confidence * 100),
                          count: suggestion.matchedCount,
                        })}
                        className={`min-h-9 rounded-full border px-3 text-xs font-medium transition-colors ${form.categoryId === suggestion.categoryId ? 'border-[var(--primary-solid)] bg-[var(--primary-solid)] text-white' : 'border-sky-300 bg-white text-sky-900 hover:bg-sky-100 dark:border-sky-800 dark:bg-slate-900 dark:text-sky-100 dark:hover:bg-slate-800'}`}
                        onClick={() => setForm((current) => ({ ...current, categoryId: suggestion.categoryId }))}
                      >
                        {suggestion.parentName ? `${suggestion.parentName} › ` : ''}{suggestion.categoryName}
                        <span className="ms-1 tabular-nums opacity-80">{Math.round(suggestion.confidence * 100)}%</span>
                      </button>
                    ))}
                  </div>
                  <p className="mt-1 text-[11px] leading-snug text-slate-500 dark:text-slate-400">{t('features.smartAssist.suggestionNote')}</p>
                </div>
              )}
            </div>
            <div className="flex flex-col gap-1">
              <label htmlFor="transaction-account" className="text-sm font-medium text-gray-700 dark:text-slate-200">{t('features.common.account')}</label>
              <select id="transaction-account" className="min-h-11 w-full rounded-xl border border-gray-300 px-3 shadow-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary dark:border-slate-700 dark:bg-slate-900" value={form.accountId} onChange={(e) => {
                if (form.accountId !== e.target.value) invalidateOcrForTransactionContextChange();
                const acct = accounts.find((a: any) => a.id === e.target.value);
                const nextCurrency = String(acct?.currency || 'TWD').toUpperCase();
                setForm((current) => ({ ...current, accountId: e.target.value, currency: nextCurrency, fxRate: '' }));
              }}>
                <option value="">{t('features.common.unspecified')}</option>
                {accounts.map((account: any) => <option key={account.id} value={account.id}>{account.name}{account.currency && account.currency !== 'TWD' ? ` (${account.currency})` : ''}</option>)}
              </select>
            </div>

              </>
            )}
            <Disclosure title={t('ux.transactionDetails')} hint={form.date} open={detailsOpen}
              onToggle={(event) => setDetailsOpen(event.currentTarget.open)}
              onInvalidCapture={(event) => { event.currentTarget.open = true; setDetailsOpen(true); }}>
              <div className="space-y-3">
            <div className="flex flex-col gap-1">
              <label htmlFor="transaction-date" className="text-sm font-medium text-gray-700 dark:text-slate-200">{t('features.transactions.dateRequiredLabel')}</label>
              <input id="transaction-date" type="date" required className="min-h-11 w-full rounded-xl border border-gray-300 px-3 shadow-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary dark:border-slate-700 dark:bg-slate-900" value={form.date} onChange={(e) => { manuallyEditedOcrFields.current.add('date'); setForm((current) => ({ ...current, date: e.target.value })); }} />
            </div>
            <div className="flex flex-col gap-1">
              <label htmlFor="transaction-note" className="text-sm font-medium text-gray-700 dark:text-slate-200">{t('features.common.note')}</label>
              <input id="transaction-note" type="text" maxLength={TRANSACTION_NOTE_MAX_LENGTH} className="min-h-11 w-full rounded-xl border border-gray-300 px-3 shadow-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary dark:border-slate-700 dark:bg-slate-900" value={form.note} onChange={(e) => { manuallyEditedOcrFields.current.add('note'); setForm((current) => ({ ...current, note: e.target.value })); }} />
            </div>

                {form.type !== 'transfer' && (
            <div className="space-y-3">
              <div className="flex flex-col gap-1">
                <span className="text-sm font-medium">{t('features.transactions.photos')}</span>
                {editId && editAttachmentsLoading && (
                  <p className="text-xs text-slate-500">{t('features.transactions.loadingPhotos')}</p>
                )}
                {editId && !editAttachmentsLoading && editAttachments.filter(a => !pendingDeleteIds.has(a.id)).length > 0 && (
                  <ul className="space-y-1 rounded-md border border-slate-200 bg-white px-3 py-2">
                    {editAttachments.filter(a => !pendingDeleteIds.has(a.id)).map(a => (
                      <li key={a.id} className="flex items-center justify-between gap-2 text-xs text-slate-600">
                        <a href={activeLedgerFileUrl(a.url)} target="_blank" rel="noreferrer" className="min-w-0 truncate text-sky-600 hover:text-sky-700">{a.filename || t('features.transactions.photos')}</a>
                        <span className="flex shrink-0 items-center gap-2">
                          <button
                            type="button"
                            className="font-medium text-slate-500 hover:text-sky-600"
                            disabled={ocrRunning}
                            onClick={() => void runReceiptOcr({ kind: 'attachment', id: a.id })}
                          >
                            {t('features.transactions.scanReceipt')}
                          </button>
                          <button
                            type="button"
                            className="font-medium text-slate-500 hover:text-red-600"
                            disabled={ocrRunning}
                            onClick={() => {
                              invalidateOcrForSource(`attachment:${a.id}`);
                              setPendingDeleteIds(prev => new Set([...prev, a.id]));
                            }}
                          >
                            {t('common.delete')}
                          </button>
                        </span>
                      </li>
                    ))}
                  </ul>
                )}
                {editAttachments.filter(a => !pendingDeleteIds.has(a.id)).length + photoFiles.length < 5 && (
                  <div className="grid grid-cols-2 gap-2">
                    <label className="inline-flex min-h-11 cursor-pointer items-center justify-center gap-2 rounded-lg border border-slate-300 bg-white px-3 text-sm font-medium text-slate-700 shadow-sm transition hover:bg-slate-100 focus-within:outline-2 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-100">
                      <Images size={15} strokeWidth={1.8} aria-hidden="true" />
                      {t('features.transactions.takePhoto')}
                      <input
                        type="file"
                        accept="image/*"
                        capture="environment"
                        className="sr-only"
                        onChange={(e) => {
                          addPhotoFiles(e.target.files);
                          e.currentTarget.value = '';
                        }}
                      />
                    </label>
                    <label className="inline-flex min-h-11 cursor-pointer items-center justify-center gap-2 rounded-lg border border-slate-300 bg-white px-3 text-sm font-medium text-slate-700 shadow-sm transition hover:bg-slate-100 focus-within:outline-2 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-100">
                      <Image size={13} strokeWidth={1.8} aria-hidden="true" />
                      {t('features.transactions.chooseImage')}
                      <input
                        type="file"
                        accept="image/*"
                        multiple
                        className="sr-only"
                        onChange={(e) => {
                          addPhotoFiles(e.target.files);
                          e.currentTarget.value = '';
                        }}
                      />
                    </label>
                  </div>
                )}
                <p className="text-xs text-slate-500">{t('features.transactions.photoHelp', { maxMb: Math.round((photoStorageStatus?.maxBytes || 10 * 1024 * 1024) / 1024 / 1024) })}</p>
                <p className="text-xs text-slate-500">{t('features.transactions.ocrHelp')}</p>
              </div>
              {photoFiles.length > 0 && (
                <div className="space-y-3">
                  <div className="rounded-md border border-slate-200 bg-white px-3 py-2">
                    <div className="mb-2 flex items-center justify-between gap-2">
                      <p className="text-xs font-medium text-slate-600">{t('features.transactions.newPhotos', { count: photoFiles.length })}</p>
                      <button
                        type="button"
                        className="text-xs font-medium text-slate-500 hover:text-slate-700"
                        disabled={ocrRunning}
                        onClick={() => {
                          if (ocrState?.running && ocrState.sourceKey.startsWith('file:')) {
                            ocrRequestGate.invalidate();
                            setOcrState(null);
                          }
                          setPhotoFiles([]);
                        }}
                      >{t('common.clear')}</button>
                    </div>
                    <ul className="space-y-1">
                      {photoFiles.map((file, index) => (
                        <li key={`${file.name}-${file.size}-${file.lastModified}`} className="flex items-center justify-between gap-2 text-xs text-slate-600">
                          <span className="min-w-0 truncate">{file.name || t('features.transactions.photoCount', { count: index + 1 })}</span>
                          <span className="flex shrink-0 items-center gap-2">
                            <button
                              type="button"
                              className="font-medium text-slate-500 hover:text-sky-600"
                              disabled={ocrRunning}
                              onClick={() => void runReceiptOcr({ kind: 'file', index })}
                            >
                              {ocrRunning && ocrState?.sourceKey === `file:${index}` ? t('features.transactions.scanningReceipt') : t('features.transactions.scanReceipt')}
                            </button>
                            <button
                              type="button"
                              className="font-medium text-slate-500 hover:text-red-600"
                              disabled={ocrRunning}
                              onClick={() => {
                                invalidateOcrForSource(`file:${index}`);
                                setPhotoFiles((current) => current.filter((_, itemIndex) => itemIndex !== index));
                              }}
                            >
                              {t('features.transactions.remove')}
                            </button>
                          </span>
                        </li>
                      ))}
                    </ul>
                  </div>
                </div>
              )}
            </div>

                )}
              </div>
            </Disclosure>
            {form.type !== 'transfer' && (
              <Disclosure title={t('ux.advancedOptions')} hint={form.currency} open={advancedOpen}
                onToggle={(event) => setAdvancedOpen(event.currentTarget.open)}
                onInvalidCapture={(event) => { event.currentTarget.open = true; setAdvancedOpen(true); }}>
                <div className="space-y-3">
            <div className="flex flex-col gap-1">
              <label htmlFor="transaction-currency" className="text-sm font-medium text-gray-700 dark:text-slate-200">{t('features.common.currency')}</label>
              <input
                id="transaction-currency"
                type="text"
                list="transaction-currency-options"
                maxLength={3}
                className="w-full px-3 py-2 border border-gray-300 rounded-md shadow-sm focus:outline-none focus:ring-2 focus:ring-primary focus:border-primary"
                value={form.currency}
                onChange={(e) => {
                  const currency = e.target.value.toUpperCase();
                  if (form.currency !== currency) invalidateOcrForTransactionContextChange();
                  setForm((current) => ({ ...current, currency, fxRate: '' }));
                }}
              />
              <datalist id="transaction-currency-options">
                {currencyOptions.map((currency) => <option key={currency} value={currency} />)}
              </datalist>
            </div>
            {form.currency && form.currency !== 'TWD' && (
              <div className="flex flex-col gap-1">
                <label htmlFor="transaction-fx-rate" className="text-sm font-medium text-gray-700 dark:text-slate-200">{t('features.transactions.fxRateLabel', { currency: form.currency })}</label>
                <input id="transaction-fx-rate" type="number" min="0.0001" step="any" placeholder={t('features.transactions.fxRatePlaceholder')} className="min-h-11 w-full rounded-xl border border-gray-300 px-3 shadow-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary dark:border-slate-700 dark:bg-slate-900" value={form.fxRate} onChange={(e) => setForm((current) => ({ ...current, fxRate: e.target.value }))} />
                {fxLoading && <p className="text-xs text-slate-500">{t('features.transactions.latestRateLoading')}</p>}
              </div>
            )}
            {overseasApplies && (
              <div className="flex flex-col gap-1">
                <label htmlFor="transaction-fx-fee" className="text-sm font-medium text-gray-700 dark:text-slate-200">{t('features.recurring.fxFeeLabel')}</label>
                <div className="grid gap-2 sm:grid-cols-[minmax(0,1fr)_auto]">
                  <input
                    id="transaction-fx-fee" type="number" min="0" step="1" placeholder={t('features.transactions.fxFeePlaceholder')}
                    className="min-h-11 min-w-0 w-full rounded-xl border border-gray-300 px-3 shadow-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary dark:border-slate-700 dark:bg-slate-900"
                    value={form.fxFee}
                    onChange={(e) => { setFxFeeEdited(true); setForm((current) => ({ ...current, fxFee: e.target.value })); }}
                  />
                  <button
                    type="button"
                    className="min-h-11 rounded-xl border border-slate-300 px-3 text-sm font-medium text-slate-600 hover:bg-slate-100 dark:border-slate-700 dark:text-slate-200 dark:hover:bg-slate-800"
                    onClick={() => { setFxFeeEdited(false); setForm((current) => ({ ...current, fxFee: autoFxFee > 0 ? String(autoFxFee) : '' })); }}
                  >
                    {t('features.common.autoCalculate')}
                  </button>
                </div>
                <p className="text-xs text-slate-500">{t('features.transactions.fxFeeHint', {
                  rate: overseasFeeRate,
                  suggestion: autoFxFee > 0 ? t('features.transactions.fxFeeSuggestion', { amount: autoFxFee.toLocaleString(localeTag(locale)) }) : '',
                })}</p>
              </div>
            )}
            {(form.type === 'income' || form.type === 'expense') && (
              <div className="flex flex-col gap-1">
                <span className="text-sm font-medium text-gray-700 dark:text-slate-200">{t('features.tags.picker')}</span>
                {renderTagChips(formTagIds, (id) => setFormTagIds((list) => toggleId(list, id)), false)}
              </div>
            )}
            <label className="flex items-center gap-2 text-sm text-gray-700 cursor-pointer">
              <input type="checkbox" checked={form.excludeFromStats} onChange={(e) => setForm((current) => ({ ...current, excludeFromStats: e.target.checked }))} /> {t('features.common.excludeFromStats')}
            </label>

                </div>
              </Disclosure>
            )}
            {photoUploadWarning && <p className="text-sm text-amber-600">{photoUploadWarning}</p>}
            {ocrState && !ocrState.running && ocrState.status === 'ok' && (ocrState.draft?.amount !== null || ocrState.draft?.date || ocrState.draft?.merchant) && (
              <p className="text-xs text-slate-500" role="status">{t('features.transactions.ocrApplied')}</p>
            )}
            {formError && <p className="text-sm text-destructive" role="alert" aria-live="assertive">{formError}</p>}
            <DialogFooter className="sticky bottom-0 z-10 -mx-1 flex-row justify-end border-t border-[var(--border)] bg-[var(--surface)] px-1 pb-[max(0.25rem,env(safe-area-inset-bottom))] pt-3">
              <DialogClose asChild>
                <Button type="button" variant="outline" className="min-h-11" disabled={saving}>{t('common.cancel')}</Button>
              </DialogClose>
              <Button type="submit" disabled={saving} className="min-h-11">{saving ? t('common.saving') : form.type === 'transfer' ? t('features.transactions.confirmTransfer') : t('common.save')}</Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>

      <Dialog open={!!attachmentPickerTxId} onOpenChange={(open) => { if (!open) setAttachmentPickerTxId(null); }}>
        <DialogContent className="sm:max-w-sm">
          <DialogHeader>
            <DialogTitle>{t('features.transactions.choosePhoto')}</DialogTitle>
          </DialogHeader>
          {attachmentPickerLoading ? (
            <p className="py-6 text-center text-sm text-slate-500">{t('common.loading')}</p>
          ) : (
            <ul className="space-y-2">
              {attachmentPickerItems.map((item, index) => (
                <li key={item.id}>
                  <a
                    href={activeLedgerFileUrl(item.url)}
                    target="_blank"
                    rel="noreferrer"
                    className="flex items-center gap-3 rounded-md border border-slate-200 p-2 text-sm hover:bg-slate-50"
                    onClick={() => setAttachmentPickerTxId(null)}
                  >
                    <img
                      src={activeLedgerFileUrl(item.url)}
                      alt={item.filename || t('features.transactions.photoCount', { count: index + 1 })}
                      className="h-12 w-12 flex-none rounded object-cover"
                      onError={(e) => { (e.currentTarget as HTMLImageElement).style.display = 'none'; }}
                    />
                    <span className="min-w-0 flex-1 truncate text-slate-700">{item.filename || t('features.transactions.photoCount', { count: index + 1 })}</span>
                    <ArrowUpRight size={12} strokeWidth={1.8} aria-hidden="true" className="flex-none text-slate-400" />
                  </a>
                </li>
              ))}
            </ul>
          )}
        </DialogContent>
      </Dialog>

      <Modal
        open={canApplyBatch && batchModal !== null}
        onClose={() => setBatchModal(null)}
        title={batchModal === 'category'
          ? t('features.transactions.batchCategoryTitle')
          : batchModal === 'tags'
            ? t('features.tags.batchTitle')
            : t('features.transactions.batchDateTitle')}
      >
        {batchModal && (
          <>
            {batchModal === 'category' ? (
              <div className="form-row">
                <label htmlFor="batch-category">{t('features.transactions.newCategory')}</label>
                <select id="batch-category" value={batchCategoryId} onChange={(e) => setBatchCategoryId(e.target.value)}>
                  <option value="">{t('features.common.uncategorized')}</option>
                  {allStandalone.map((c: any) => <option key={c.id} value={c.id}>{c.name}</option>)}
                  {allParents.map((parent: any) => (
                    <optgroup key={parent.id} label={parent.name}>
                      {allChildren.filter((c: any) => c.parentId === parent.id).map((c: any) => (
                        <option key={c.id} value={c.id}>{c.name}</option>
                      ))}
                    </optgroup>
                  ))}
                </select>
              </div>
            ) : batchModal === 'tags' ? (
              <div className="form-row space-y-3">
                <div className="flex gap-2">
                  <button type="button" aria-pressed={batchTagAction === 'add'} className={`btn ${batchTagAction === 'add' ? 'btn-primary' : 'btn-ghost'}`} onClick={() => setBatchTagAction('add')}>{t('features.tags.batchAdd')}</button>
                  <button type="button" aria-pressed={batchTagAction === 'remove'} className={`btn ${batchTagAction === 'remove' ? 'btn-primary' : 'btn-ghost'}`} onClick={() => setBatchTagAction('remove')}>{t('features.tags.batchRemove')}</button>
                </div>
                {renderTagChips(batchTagIds, (id) => setBatchTagIds((list) => toggleId(list, id)), batchTagAction === 'remove')}
              </div>
            ) : (
              <div className="form-row">
                <label htmlFor="batch-date">{t('features.transactions.newDate')}</label>
                <input id="batch-date" type="date" value={batchDate} onChange={(e) => setBatchDate(e.target.value)} />
              </div>
            )}
          </>
        )}
        <DialogFooter className="mt-4 gap-2">
          <DialogClose asChild><Button variant="outline">{t('common.cancel')}</Button></DialogClose>
          <Button
            onClick={batchModal === 'tags' ? handleBatchTags : handleBatchUpdate}
            disabled={batchModal === 'tags' && batchTagIds.length === 0}
          >{t('features.transactions.applyTo', { count: selected.size })}</Button>
        </DialogFooter>
      </Modal>

      <Modal open={!!deleteId} onClose={() => setDeleteId(null)} title={t('common.confirmDelete')}>
        <DialogDescription>{t('features.transactions.deleteMessage')}</DialogDescription>
        <DialogFooter className="mt-4 gap-2">
          <DialogClose asChild><Button variant="outline">{t('common.cancel')}</Button></DialogClose>
          <Button variant="destructive" onClick={handleDelete}>{t('common.confirm')}</Button>
        </DialogFooter>
      </Modal>

      <Modal open={!!restoreCreatedId} onClose={() => setRestoreCreatedId(null)} title={t('features.transactions.restoreCreatedTitle')}>
        <DialogDescription>{t('features.transactions.restoreCreatedMessage')}</DialogDescription>
        <DialogFooter className="mt-4 gap-2">
          <DialogClose asChild><Button variant="outline">{t('common.cancel')}</Button></DialogClose>
          <Button variant="destructive" onClick={handleRestoreCreated}>{t('common.confirm')}</Button>
        </DialogFooter>
      </Modal>

      <Modal open={!!restoreNoteId} onClose={() => { setRestoreNoteId(null); setRestoreNotePreview(null); }} title={t('features.transactions.restoreNoteTitle')}>
        <DialogDescription>{t('features.transactions.restoreNoteConfirmMessage')}</DialogDescription>
        {restoreNotePreview && (
          <div className="mt-3 space-y-2 rounded border border-slate-200 p-3 text-sm dark:border-slate-700">
            <div>
              <div className="text-xs font-medium text-slate-500">{t('features.transactions.restoreNoteCurrentLabel')}</div>
              <div className="break-words text-slate-700 dark:text-slate-300">{restoreNotePreview.currentNote || '—'}</div>
            </div>
            <div>
              <div className="text-xs font-medium text-slate-500">{t('features.transactions.restoreNotePreviewLabel')}</div>
              <div className="break-words text-slate-700 dark:text-slate-300">{restoreNotePreview.preAiNote || '—'}</div>
            </div>
          </div>
        )}
        <DialogFooter className="mt-4 gap-2">
          <DialogClose asChild><Button variant="outline">{t('common.cancel')}</Button></DialogClose>
          <Button variant="destructive" onClick={handleRestoreNote}>{t('common.confirm')}</Button>
        </DialogFooter>
      </Modal>

      <Dialog open={!!detailTransaction} onOpenChange={(open) => { if (!open) closeTransactionDetails(); }}>
        <DialogContent className="max-w-lg">
          <DialogHeader>
            <DialogTitle>{t('ux.transactionDetailTitle')}</DialogTitle>
            <DialogDescription>{detailTransaction ? `${labelForType(detailTransaction.type, t)} · ${detailTransaction.date}` : ''}</DialogDescription>
          </DialogHeader>
          {detailTransaction && (() => {
            const incoming = detailTransaction.type === 'income' || detailTransaction.type === 'transfer_in';
            const entry = formatLedgerEntry({ amount: detailTransaction.amount, originalAmount: detailTransaction.original_amount, currency: detailTransaction.currency, incoming, locale });
            return <dl className="grid grid-cols-[minmax(5rem,auto)_minmax(0,1fr)] gap-x-4 gap-y-3 text-sm">
              <dt className="text-[var(--text-muted)]">{t('features.recurring.category')}</dt><dd className="break-words">{getCatName(detailTransaction)}</dd>
              <dt className="text-[var(--text-muted)]">{t('features.common.amount')}</dt><dd className="font-semibold tabular-nums">{entry.amount}{entry.original && <span className="mt-1 block text-xs font-normal text-[var(--text-secondary)]">{entry.original}</span>}</dd>
              <dt className="text-[var(--text-muted)]">{t('features.common.account')}</dt><dd className="break-words">{getAcctName(detailTransaction)}{detailTransaction.toAccountId ? ` → ${accounts.find((account: any) => account.id === detailTransaction.toAccountId)?.name || t('features.common.notRecorded')}` : ''}</dd>
              <dt className="text-[var(--text-muted)]">{t('features.common.note')}</dt><dd className="break-words">{detailTransaction.note || t('features.common.notRecorded')}</dd>
              {detailTransaction.excludeFromStats && <><dt className="text-[var(--text-muted)]">{t('features.common.excludeFromStats')}</dt><dd>✓</dd></>}
            </dl>;
          })()}
          <DialogFooter><DialogClose asChild><Button variant="outline">{t('ux.closeTransactionDetails')}</Button></DialogClose></DialogFooter>
        </DialogContent>
      </Dialog>

      <Dialog open={!!repaymentSummaryId} onOpenChange={(o) => { if (!o) { setRepaymentSummaryId(null); setRepaymentSummary(null); } }}>
        <DialogContent className="max-w-2xl">
          <DialogHeader>
            <DialogTitle>{t('features.transactions.repaymentSummaryTitle')}</DialogTitle>
          </DialogHeader>
          {repaymentSummaryLoading && <p className="text-sm text-slate-500">…</p>}
          {repaymentSummary && (
            <div className="space-y-4">
              {repaymentSummary.stale && (
                <p className="text-amber-600 text-sm">{t('features.transactions.repaymentSummaryStale')}</p>
              )}
              <dl className="grid grid-cols-2 gap-x-3 gap-y-2 text-sm">
                <div><dt className="text-slate-500">{t('features.common.date')}</dt><dd>{repaymentSummary.date}</dd></div>
                <div><dt className="text-slate-500">{t('features.accounts.repayment.paymentAccount')}</dt><dd>{repaymentSummary.fromAccount?.name}</dd></div>
                <div><dt className="text-slate-500">{t('features.transactions.repaymentSummaryTotal')}</dt><dd>{repaymentSummary.totalAmount} {repaymentSummary.fromAccount?.currency}</dd></div>
              </dl>
              <table className="w-full text-sm">
                <thead>
                  <tr className="text-left border-b border-slate-200 dark:border-slate-800">
                    <th className="py-1">{t('features.accounts.repayment.colCard')}</th>
                    <th className="py-1 text-right">{t('features.accounts.repayment.colAllocated')}</th>
                    <th className="py-1 text-right">{t('features.accounts.repayment.colBalanceAfter')}</th>
                  </tr>
                </thead>
                <tbody>
                  {repaymentSummary.allocations.map((a: any) => (
                    <tr key={a.cardId} className="border-b border-slate-100 dark:border-slate-800">
                      <td className="py-1">
                        <div className="font-medium">{a.cardName}</div>
                        <span className="text-xs text-slate-500">
                          {a.status === 'intact' && t('features.transactions.repaymentSummaryStatusIntact')}
                          {a.status === 'modified' && t('features.transactions.repaymentSummaryStatusModified')}
                          {a.status === 'deleted' && t('features.transactions.repaymentSummaryStatusDeleted')}
                        </span>
                      </td>
                      <td className="py-1 text-right">{a.amount}</td>
                      <td className="py-1 text-right">{a.amountInCardCurrency}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
          <DialogFooter>
            <DialogClose asChild>
              <Button variant="outline">{t('common.close')}</Button>
            </DialogClose>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
}
