'use client';

import { getActiveLedgerHeaders } from '@/lib/clientApi';

import { useEffect, useMemo, useRef, useState, type FormEvent } from 'react';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { Button } from '@/components/ui/button';
import { useSessionRole } from '@/hooks/useSessionRole';
import { Input } from '@/components/ui/Input';
import Modal from '@/components/ui/Modal';
import { Select } from '@/components/ui/Select';
import { useT } from '@/components/i18n/I18nProvider';
import { BACKUP_ARCHIVE_PREFIX, isValidBackupPassphrase } from '@/lib/backupPassphrase';
import { parseCsv } from '@/lib/csvRows';
import { Archive, CloudUpload, Download, Upload } from 'lucide-react';
import ResticBackupPanel from './ResticBackupPanel';
import { Relogin, StepUpError } from '@/components/features/settings/Reauth';
import { ReauthNeeded, confirmIdentity, mustSignInAgain } from '@/lib/reauthClient';
import {
  KawaiiCoinBadge,
  KawaiiDividendCoinIcon,
  KawaiiExportTrayIcon,
  KawaiiGridBentoIcon,
  KawaiiShieldCheckIcon,
  KawaiiStockSproutIcon,
  KawaiiSunCloudIcon,
  KawaiiWalletIcon,
} from '@/components/icons/KawaiiIcons';

type BackupAction =
  | { kind: 'download' }
  | { kind: 'cloud' }
  | { kind: 'restore'; file: File; encrypted: boolean };

type BackupResult = {
  error?: string;
  code?: string;
  bucket?: string;
  key?: string;
  beforeRestorePath?: string;
};

type CsvImportResult = {
  imported?: number;
  skipped?: number;
  errors?: Array<{ row?: number; reason?: string }>;
  warnings?: Array<{ row?: number; reason?: string; type?: string }>;
  created?: { categories?: string[]; accounts?: string[] };
  message?: string;
  beforeRestorePath?: string;
};

type MegaS4Status = {
  configured: boolean;
  missing: string[];
  region: string;
  endpoint: string;
  bucket: string;
  prefix: string;
};

const CSV_MODULES = [
  {
    key: 'accounts',
    labelKey: 'features.dataTransfer.modules.accounts',
    exportUrl: '/api/accounts/export',
    importUrl: '/api/accounts/import',
    columns: ['name', 'category', 'accountType', 'initialBalance', 'currency', 'icon', 'excludeFromTotal', 'linkedBankName', 'overseasFeeRate', 'note', 'inactive', 'statementClosingDay'],
  },
  {
    key: 'transactions',
    labelKey: 'features.dataTransfer.modules.transactions',
    exportUrl: '/api/transactions/export',
    importUrl: '/api/transactions/import',
    columns: ['date', 'type', 'category', 'amount', 'currency', 'originalAmount', 'fxRate', 'twdAmount', 'fxFee', 'account', 'transferToAccount', 'excludeFromStats', 'tags', 'note', 'feeOf'],
  },
  {
    key: 'categories',
    labelKey: 'features.dataTransfer.modules.categories',
    exportUrl: '/api/categories/export',
    importUrl: '/api/categories/import',
    columns: ['type', 'name', 'parent', 'color'],
  },
  {
    key: 'stockTransactions',
    labelKey: 'features.dataTransfer.modules.stockTransactions',
    exportUrl: '/api/stock-transactions/export',
    importUrl: '/api/stock-transactions/import',
    columns: ['date', 'symbol', 'name', 'type', 'shares', 'price', 'fee', 'tax', 'accountName', 'note'],
  },
  {
    key: 'stockDividends',
    labelKey: 'features.dataTransfer.modules.stockDividends',
    exportUrl: '/api/stock-dividends/export',
    importUrl: '/api/stock-dividends/import',
    columns: ['date', 'symbol', 'name', 'cashDividend', 'stockDividend', 'accountName', 'note'],
  },
] as const;

type SaveFilePickerWindow = Window & {
  showSaveFilePicker?: (options?: { suggestedName?: string; types?: Array<{ description: string; accept: Record<string, string[]> }> }) => Promise<{
    createWritable: () => Promise<WritableStream<Uint8Array>>;
  }>;
};

async function downloadFromUrl(url: string, options: {
  streamToFile?: boolean;
  suggestedName?: string;
  request?: RequestInit;
  errorMessage?: (status: number, data: BackupResult) => string;
} = {}) {
  let writable: WritableStream<Uint8Array> | undefined;
  if (options.streamToFile) {
    const picker = (window as SaveFilePickerWindow).showSaveFilePicker;
    if (picker) {
      try {
        const file = await picker.call(window, {
          suggestedName: options.suggestedName,
          types: [{
            description: 'Excel workbook',
            accept: { 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': ['.xlsx'] },
          }],
        });
        writable = await file.createWritable();
      } catch (error) {
        if (error instanceof DOMException && error.name === 'AbortError') return false;
        throw error;
      }
    }
  }

  const headers = new Headers(getActiveLedgerHeaders());
  new Headers(options.request?.headers).forEach((value, key) => headers.set(key, value));
  const res = await fetch(url, { credentials: 'include', ...options.request, headers });
  if (!res.ok) {
    await writable?.abort().catch(() => undefined);
    const data = await res.json().catch(() => ({}));
    throw new Error(options.errorMessage?.(res.status, data) || data.error || `HTTP ${res.status}`);
  }
  if (writable && res.body) {
    await res.body.pipeTo(writable);
    return true;
  }
  await writable?.abort().catch(() => undefined);
  const blob = await res.blob();
  const href = URL.createObjectURL(blob);
  const a = document.createElement('a');
  const disposition = res.headers.get('Content-Disposition') || '';
  const filenameMatch = disposition.match(/filename="([^"]+)"/);
  a.href = href;
  a.download = filenameMatch?.[1] || 'download.bin';
  document.body.appendChild(a);
  a.click();
  a.remove();
  URL.revokeObjectURL(href);
  return true;
}

export default function DataTransferClient() {
  const { t } = useT();
  const { data: user, error: roleError, reload: reloadRole } = useSessionRole();
  const [dateFrom, setDateFrom] = useState('');
  const [dateTo, setDateTo] = useState('');
  const [exportFormat, setExportFormat] = useState<'csv' | 'xlsx'>('csv');
  const [busyKey, setBusyKey] = useState('');
  const [importResults, setImportResults] = useState<Record<string, CsvImportResult | null>>({});
  const [status, setStatus] = useState('');
  const [dbStatus, setDbStatus] = useState('');
  const backupFileInput = useRef<HTMLInputElement>(null);
  const [backupAction, setBackupAction] = useState<BackupAction | null>(null);
  const [backupPassphrase, setBackupPassphrase] = useState('');
  const [backupConfirmation, setBackupConfirmation] = useState('');
  const [backupError, setBackupError] = useState<string | ReauthNeeded>('');
  const [backupSubmitting, setBackupSubmitting] = useState(false);
  const [bundleStatus, setBundleStatus] = useState('');
  const [bundleError, setBundleError] = useState(false);
  const [megaS4Status, setMegaS4Status] = useState<MegaS4Status | null>(null);
  const [megaS4Message, setMegaS4Message] = useState('');
  // 要先重新登入才能繼續的地方。離開頁面會失去選好的檔案和填好的欄位，所以在開始以前就說明。
  const [signInAgain, setSignInAgain] = useState(false);
  const [stepUp, setStepUp] = useState<{ place: 'database' | 'mega'; error: ReauthNeeded } | null>(null);
  const [showMegaS4Form, setShowMegaS4Form] = useState(false);
  const [megaS4Saving, setMegaS4Saving] = useState(false);
  const [megaS4FormData, setMegaS4FormData] = useState({
    bucket: '', region: 'eu-central-1', endpoint: '',
    prefix: 'assetpilot', accessKeyId: '', secretAccessKey: '',
  });

  const exportQuery = useMemo(() => {
    const params = new URLSearchParams();
    if (dateFrom) params.set('dateFrom', dateFrom);
    if (dateTo) params.set('dateTo', dateTo);
    if (exportFormat === 'xlsx') params.set('format', 'xlsx');
    return params.toString() ? `?${params.toString()}` : '';
  }, [dateFrom, dateTo, exportFormat]);

  useEffect(() => {
    if (!user?.isAdmin) return;
    let cancelled = false;
    fetch('/api/database/mega-s4', { credentials: 'include', cache: 'no-store' })
      .then((res) => res.json())
      .then((data) => {
        if (!cancelled) setMegaS4Status(data);
      })
      .catch(() => {
        if (!cancelled) setMegaS4Status(null);
      });
    return () => {
      cancelled = true;
    };
  }, [user?.isAdmin]);

  useEffect(() => {
    if (user?.isSuperAdmin) mustSignInAgain().then(setSignInAgain, () => {});
  }, [user?.isSuperAdmin]);

  /** 開始填寫或選檔以前先確認不必離開頁面重新登入。讀不到時照常繼續，送出時還會再檢查。 */
  async function mayStart(place: 'database' | 'mega') {
    setStepUp(null);
    if (!(await mustSignInAgain().catch(() => false))) return true;
    setStepUp({ place, error: new ReauthNeeded('login') });
    return false;
  }

  async function handleCsvExport(url: string, key: string) {
    setBusyKey(key);
    setStatus('');
    try {
      const extension = exportFormat === 'xlsx' ? 'xlsx' : 'csv';
      const moduleKey = key.replace(/-export$/, '');
      const suggestedName = `${moduleKey}-${new Date().toISOString().slice(0, 10).replace(/-/g, '')}.${extension}`;
      const downloaded = await downloadFromUrl(url + exportQuery, {
        streamToFile: exportFormat === 'xlsx',
        suggestedName,
      });
      if (downloaded) setStatus(t('features.dataTransfer.messages.exportSuccess'));
    } catch (e: any) {
      setStatus(e.message || t('features.dataTransfer.messages.exportFailed'));
    }
    setBusyKey('');
  }

  async function handleCsvImport(moduleKey: string, importUrl: string, file: File | null) {
    if (!file) return;
    setBusyKey(moduleKey);
    setStatus('');
    try {
      const text = await file.text();
      const rows = parseCsv(text);
      if (rows.length === 0) throw new Error(t('features.dataTransfer.messages.emptyCsv'));
      const res = await fetch(importUrl, {
        method: 'POST',
        credentials: 'include',
        headers: { 'Content-Type': 'application/json', ...getActiveLedgerHeaders() },
        body: JSON.stringify({ rows, autoCreate: true }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`);
      setImportResults((prev) => ({ ...prev, [moduleKey]: data }));
      setStatus(t('features.dataTransfer.messages.importComplete', { name: file.name }));
    } catch (e: any) {
      setImportResults((prev) => ({ ...prev, [moduleKey]: { message: e.message || t('features.dataTransfer.messages.importFailed') } }));
      setStatus(e.message || t('features.dataTransfer.messages.importFailed'));
    }
    setBusyKey('');
  }

  async function handleBundleExport() {
    setBusyKey('bundle-export');
    setBundleStatus('');
    setBundleError(false);
    try {
      await downloadFromUrl('/api/account/data-bundle');
      setBundleStatus(t('features.dataTransfer.messages.bundleExportDone'));
    } catch (e: any) {
      setBundleStatus(e.message || t('features.dataTransfer.messages.bundleExportFailed'));
      setBundleError(true);
    }
    setBusyKey('');
  }

  async function handleBundleRestore(file: File | null) {
    if (!file) return;
    setBusyKey('bundle-restore');
    setBundleStatus('');
    setBundleError(false);
    try {
      const buffer = await file.arrayBuffer();
      const res = await fetch('/api/account/data-bundle', {
        method: 'POST',
        credentials: 'include',
        headers: {
          'Content-Type': 'application/octet-stream',
          ...getActiveLedgerHeaders(),
        },
        body: buffer,
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) throw new Error(data.message || data.error || `HTTP ${res.status}`);
      setBundleStatus(data.message || t('features.dataTransfer.messages.restoreDone'));
    } catch (e: any) {
      setBundleStatus(e.message || t('features.dataTransfer.messages.bundleRestoreFailed'));
      setBundleError(true);
    }
    setBusyKey('');
  }

  function openBackupDialog(action: BackupAction) {
    setBackupPassphrase('');
    setBackupConfirmation('');
    setBackupError('');
    if (action.kind === 'cloud') setMegaS4Message('');
    else setDbStatus('');
    setBackupAction(action);
  }

  function closeBackupDialog() {
    if (backupSubmitting) return;
    setBackupPassphrase('');
    setBackupConfirmation('');
    setBackupError('');
    setBackupAction(null);
  }

  async function selectRestoreFile(file: File) {
    try {
      if (!(await mayStart('database'))) return;
      const prefix = await file.slice(0, BACKUP_ARCHIVE_PREFIX.length).text();
      openBackupDialog({ kind: 'restore', file, encrypted: prefix === BACKUP_ARCHIVE_PREFIX });
    } catch {
      setDbStatus(t('features.dataTransfer.database.invalidBackup'));
    }
  }

  function backupErrorMessage(status: number, data: BackupResult, fallback: string): string {
    if (status === 413) return t('features.dataTransfer.database.uploadTooLarge');
    switch (data.code || data.error) {
      case 'invalid_passphrase':
        return t('features.dataTransfer.database.passphraseHelp');
      case 'invalid_request':
      case 'invalid_file':
      case 'invalid_sql':
      case 'unsupported_version':
        return t('features.dataTransfer.database.invalidBackup');
      case 'decryption_failed':
        return t('features.dataTransfer.database.decryptFailed');
      case 'incomplete_upload':
        return t('features.dataTransfer.database.uploadIncomplete');
      case 'restore_in_progress':
        return t('features.dataTransfer.database.restoreInProgress');
      case 'snapshot_failed':
        return t('features.dataTransfer.database.snapshotFailed');
      case 'database_too_large':
        return t('features.dataTransfer.database.databaseTooLarge');
      case 'database_result_too_large':
        return t('features.dataTransfer.database.databaseResultTooLarge');
      case 'too_many_statements':
        return t('features.dataTransfer.database.tooManyStatements');
      case 'RESTORE_FAILED_ROLLED_BACK':
        return t('features.dataTransfer.database.rolledBack');
      case 'RESTORE_FAILED_DB_UNKNOWN':
        return t('features.dataTransfer.database.rollbackFailed');
      default:
        return fallback;
    }
  }

  function restoreStatus(message: string, result: BackupResult) {
    return result.beforeRestorePath
      ? `${message} ${t('features.dataTransfer.database.snapshotLocation', { path: result.beforeRestorePath })}`
      : message;
  }

  const confirmBackupPassphrase = backupAction?.kind !== 'restore' || !backupAction.encrypted;
  const backupActionTitle = {
    download: t('features.dataTransfer.database.download'),
    cloud: t('features.dataTransfer.mega.upload'),
    restore: t('features.dataTransfer.database.restore'),
  };
  const backupProgressLabel = {
    download: t('features.dataTransfer.database.downloading'),
    cloud: t('features.dataTransfer.mega.uploading'),
    restore: t('features.dataTransfer.database.restoring'),
  };

  async function submitBackupAction(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!backupAction || backupSubmitting) return;
    if (!isValidBackupPassphrase(backupPassphrase)) {
      setBackupError(t('features.dataTransfer.database.passphraseHelp'));
      return;
    }
    if (confirmBackupPassphrase && backupPassphrase !== backupConfirmation) {
      setBackupError(t('features.dataTransfer.database.passphraseMismatch'));
      return;
    }

    const action = backupAction;
    const passphrase = backupPassphrase;
    setBackupSubmitting(true);
    setBackupError('');
    if (action.kind !== 'cloud') {
      try {
        await confirmIdentity();
      } catch (error) {
        setBackupError(error instanceof ReauthNeeded ? error : (error as Error).message);
        setBackupSubmitting(false);
        return;
      }
    }
    setBackupPassphrase('');
    setBackupConfirmation('');
    const jsonRequest: RequestInit = {
      method: 'POST',
      credentials: 'include',
      cache: 'no-store',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ passphrase }),
    };
    const fallback = action.kind === 'download'
      ? t('features.dataTransfer.messages.dbExportFailed')
      : action.kind === 'cloud'
        ? t('features.dataTransfer.messages.megaBackupFailed')
        : t('features.dataTransfer.messages.dbRestoreFailed');
    try {
      if (action.kind === 'download') {
        await downloadFromUrl('/api/database/export', {
          request: jsonRequest,
          errorMessage: (status, data) => backupErrorMessage(status, data, fallback),
        });
        setDbStatus(t('features.dataTransfer.messages.dbExportDone'));
      } else if (action.kind === 'cloud') {
        const res = await fetch('/api/database/mega-s4', jsonRequest);
        const data: BackupResult = await res.json().catch(() => ({}));
        if (!res.ok) throw new Error(backupErrorMessage(res.status, data, fallback));
        setMegaS4Message(t('features.dataTransfer.messages.uploadedTo', { bucket: data.bucket || '', key: data.key || '' }));
      } else {
        const form = new FormData();
        form.append('file', action.file);
        form.append('passphrase', passphrase);
        const res = await fetch('/api/database/import', {
          method: 'POST',
          credentials: 'include',
          cache: 'no-store',
          body: form,
        });
        const data: BackupResult = await res.json().catch(() => ({}));
        if (!res.ok) {
          const message = restoreStatus(backupErrorMessage(res.status, data, fallback), data);
          if (data.beforeRestorePath) {
            setDbStatus(message);
            setBackupAction(null);
            return;
          }
          throw new Error(message);
        }
        setDbStatus(restoreStatus(t('features.dataTransfer.messages.dbRestoreDone'), data));
      }
      setBackupAction(null);
    } catch (error) {
      setBackupError(error instanceof Error ? error.message : fallback);
    } finally {
      setBackupSubmitting(false);
    }
  }

  async function handleMegaS4Configure(e: React.FormEvent) {
    e.preventDefault();
    setMegaS4Saving(true);
    setMegaS4Message('');
    setStepUp(null);
    try {
      const payload: Record<string, string> = {};
      if (megaS4FormData.bucket)          payload.bucket          = megaS4FormData.bucket;
      if (megaS4FormData.region)          payload.region          = megaS4FormData.region;
      if (megaS4FormData.endpoint)        payload.endpoint        = megaS4FormData.endpoint;
      if (megaS4FormData.prefix)          payload.prefix          = megaS4FormData.prefix;
      if (megaS4FormData.accessKeyId)     payload.accessKeyId     = megaS4FormData.accessKeyId;
      if (megaS4FormData.secretAccessKey) payload.secretAccessKey = megaS4FormData.secretAccessKey;
      if (Object.keys(payload).length === 0) { setMegaS4Message(t('features.dataTransfer.messages.requireOneField')); setMegaS4Saving(false); return; }
      // 備份會送到別的地方時要先確認身分，只改前綴不用。伺服器用相同的規則檢查。
      const moved = (['bucket', 'region', 'endpoint'] as const).some((field) => payload[field] && payload[field].trim() !== megaS4Status?.[field]);
      if (moved || payload.accessKeyId || payload.secretAccessKey) await confirmIdentity();
      const res = await fetch('/api/database/mega-s4', {
        method: 'PUT', credentials: 'include',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`);
      setMegaS4Status(data);
      setShowMegaS4Form(false);
      setMegaS4FormData(prev => ({ ...prev, accessKeyId: '', secretAccessKey: '' }));
      setMegaS4Message(t('features.dataTransfer.messages.saved'));
    } catch (e: any) {
      if (e instanceof ReauthNeeded) setStepUp({ place: 'mega', error: e });
      else setMegaS4Message(e.message || t('features.dataTransfer.messages.saveFailed'));
    }
    setMegaS4Saving(false);
  }

  const moduleIcons = {
    accounts: KawaiiWalletIcon,
    transactions: KawaiiCoinBadge,
    categories: KawaiiGridBentoIcon,
    stockTransactions: KawaiiStockSproutIcon,
    stockDividends: KawaiiDividendCoinIcon,
  } as const;

  return (
    <div className="space-y-6">
      <div className="flex items-center gap-3">
        <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl bg-[var(--primary-light-bg)] text-[var(--primary)] shadow-sm">
          <KawaiiExportTrayIcon size={24} aria-hidden="true" />
        </span>
        <h1 className="text-2xl font-bold tracking-tight text-[var(--text)]">{t('features.dataTransfer.title')}</h1>
      </div>

      <div className="kawaii-sticker grid grid-cols-1 md:grid-cols-3 gap-4 p-4">
        <Input label={t('features.dataTransfer.exportStartDate')} type="date" value={dateFrom} onChange={(e) => setDateFrom(e.target.value)} />
        <Input label={t('features.dataTransfer.exportEndDate')} type="date" value={dateTo} onChange={(e) => setDateTo(e.target.value)} />
        <Select
          label={t('features.dataTransfer.exportFormat')}
          value={exportFormat}
          onChange={(e) => setExportFormat(e.target.value === 'xlsx' ? 'xlsx' : 'csv')}
          options={[
            { label: t('features.dataTransfer.exportFormatCsv'), value: 'csv' },
            { label: t('features.dataTransfer.exportFormatXlsx'), value: 'xlsx' },
          ]}
        />
      </div>

      {status && <div className="rounded-xl border border-[var(--border)] bg-[var(--surface-subtle)] px-4 py-3 text-sm text-[var(--text)]">{status}</div>}

      <div className="grid grid-cols-1 xl:grid-cols-2 gap-4">
        {CSV_MODULES.map((module) => {
          const result = importResults[module.key];
          const ModIcon = moduleIcons[module.key];
          return (
            <section key={module.key} className="kawaii-sticker p-5 space-y-4">
              <div>
                <h2 className="flex items-center gap-2 text-lg font-semibold text-[var(--text)]">
                  <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-xl bg-[var(--primary-light-bg)] text-[var(--primary)]">
                    <ModIcon size={17} aria-hidden="true" />
                  </span>
                  {t(module.labelKey)}
                </h2>
                <p className="text-sm text-[var(--text-secondary)] mt-1">{t('features.dataTransfer.csvColumns', { columns: module.columns.join(', ') })}</p>
              </div>

              <div className="flex flex-wrap gap-3">
                <Button onClick={() => handleCsvExport(module.exportUrl, `${module.key}-export`)} disabled={busyKey === `${module.key}-export`} className="gap-1.5">
                  <Download size={15} aria-hidden="true" />
                  {busyKey === `${module.key}-export`
                    ? t('features.dataTransfer.exporting')
                    : (exportFormat === 'xlsx' ? t('features.dataTransfer.exportXlsx') : t('features.dataTransfer.exportCsv'))}
                </Button>
                <label className="inline-flex items-center gap-2 rounded-xl border border-[var(--border)] bg-[var(--surface)] px-3.5 py-2 text-sm font-medium text-[var(--text)] cursor-pointer hover:bg-[var(--surface-hover)]">
                  <Upload size={15} aria-hidden="true" />
                  <span>{busyKey === module.key ? t('features.dataTransfer.importing') : t('features.dataTransfer.chooseCsv')}</span>
                  <input
                    type="file"
                    accept=".csv,text/csv"
                    className="hidden"
                    onChange={(e) => handleCsvImport(module.key, module.importUrl, e.target.files?.[0] || null)}
                  />
                </label>
              </div>

              {result && (
                <div className="rounded-xl border border-[var(--border)] bg-[var(--surface-subtle)] p-4 text-sm space-y-2 text-[var(--text)]">
                  {result.message && <p>{result.message}</p>}
                  {result.imported != null && <p className="tabular-nums">{t('features.dataTransfer.imported', { count: result.imported })}</p>}
                  {result.skipped != null && <p className="tabular-nums">{t('features.dataTransfer.skipped', { count: result.skipped })}</p>}
                  {!!result.created?.categories?.length && <p>{t('features.dataTransfer.createdCategories', { items: result.created.categories.join(', ') })}</p>}
                  {!!result.created?.accounts?.length && <p>{t('features.dataTransfer.createdAccounts', { items: result.created.accounts.join(', ') })}</p>}
                  {!!result.warnings?.length && (
                    <div>
                      <p className="font-medium">{t('features.dataTransfer.warning')}</p>
                      <ul className="list-disc pl-5 space-y-1">
                        {result.warnings.slice(0, 5).map((warning, index) => (
                          <li key={`${warning.row}-${index}`}>{t('features.dataTransfer.rowIssue', { row: warning.row || '?', reason: warning.reason || warning.type || t('features.dataTransfer.warning') })}</li>
                        ))}
                      </ul>
                    </div>
                  )}
                  {!!result.errors?.length && (
                    <div>
                      <p className="font-medium text-[var(--danger)]">{t('features.dataTransfer.error')}</p>
                      <ul className="list-disc pl-5 space-y-1 text-[var(--danger)]">
                        {result.errors.slice(0, 5).map((error, index) => (
                          <li key={`${error.row}-${index}`}>{t('features.dataTransfer.rowIssue', { row: error.row || '?', reason: error.reason || t('features.dataTransfer.messages.importFailed') })}</li>
                        ))}
                      </ul>
                    </div>
                  )}
                </div>
              )}
            </section>
          );
        })}
      </div>

      <section className="kawaii-sticker p-5 space-y-4">
        <div>
          <h2 className="flex items-center gap-2 text-lg font-semibold text-[var(--text)]">
            <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-xl bg-[var(--today-bg)] text-[var(--today)]">
              <Archive size={17} aria-hidden="true" />
            </span>
            {t('features.dataTransfer.bundle.title')}
          </h2>
          <p className="text-sm text-[var(--text-secondary)] mt-1">
            {t('features.dataTransfer.bundle.description1')}
            {t('features.dataTransfer.bundle.description2')}
          </p>
          <p className="text-sm text-[var(--text-secondary)] mt-1">
            {t('features.dataTransfer.bundle.restorePrefix')}<span className="font-medium text-[var(--text)]">{t('features.dataTransfer.bundle.mergeMode')}</span>{t('features.dataTransfer.bundle.restoreMiddle')}
            <span className="font-medium text-[var(--text)]">{t('features.dataTransfer.bundle.noOverwrite')}</span>.
          </p>
        </div>

        <div className="flex flex-wrap gap-3">
          <Button onClick={handleBundleExport} disabled={busyKey === 'bundle-export'} className="gap-1.5">
            <Download size={15} aria-hidden="true" />
            {busyKey === 'bundle-export' ? t('features.dataTransfer.bundle.downloading') : t('features.dataTransfer.bundle.download')}
          </Button>
          <label className="inline-flex items-center gap-2 rounded-xl border border-[var(--border)] bg-[var(--surface)] px-3.5 py-2 text-sm font-medium text-[var(--text)] cursor-pointer hover:bg-[var(--surface-hover)]">
            <Upload size={15} aria-hidden="true" />
            <span>{busyKey === 'bundle-restore' ? t('features.dataTransfer.bundle.restoring') : t('features.dataTransfer.bundle.restore')}</span>
            <input
              type="file"
              accept=".zip,application/zip,application/octet-stream"
              className="hidden"
              disabled={busyKey === 'bundle-restore'}
              onChange={(e) => { handleBundleRestore(e.target.files?.[0] || null); e.target.value = ''; }}
            />
          </label>
        </div>

        {bundleStatus && (
          <div className={`rounded-xl border px-4 py-3 text-sm ${bundleError ? 'border-[var(--danger)]/30 bg-[var(--danger-bg)] text-[var(--danger)]' : 'border-[var(--border)] bg-[var(--surface-subtle)] text-[var(--text)]'}`}>
            {bundleStatus}
          </div>
        )}
      </section>

      {/* 個人的匯入匯出不受影響，只有管理員區塊要等權限確認。 */}
      {!!roleError && <LoadErrorState error={roleError} onRetry={reloadRole} />}
      {user?.isSuperAdmin && (
        <section className="kawaii-sticker p-5 space-y-4">
          <div>
            <h2 className="flex items-center gap-2 text-lg font-semibold text-[var(--text)]">
              <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-xl bg-[var(--income-bg)] text-[var(--income)]">
                <KawaiiShieldCheckIcon size={17} aria-hidden="true" />
              </span>
              {t('features.dataTransfer.database.title')}
            </h2>
            <p className="text-sm text-[var(--text-secondary)] mt-1">{t('features.dataTransfer.database.description')}</p>
          </div>

          {signInAgain && !stepUp && (
            <div className="space-y-3">
              <p role="status" className="text-sm text-[var(--text-secondary)]">{t('features.dataTransfer.database.signInAgain')}</p>
              <Relogin variant="outline" returnTo="/settings/export" />
            </div>
          )}
          {stepUp?.place === 'database' && <StepUpError error={stepUp.error} returnTo="/settings/export" />}

          <div className="flex flex-wrap gap-3">
            <Button onClick={async () => { if (await mayStart('database')) openBackupDialog({ kind: 'download' }); }} className="gap-1.5">
              <Download size={15} aria-hidden="true" />
              {t('features.dataTransfer.database.download')}
            </Button>
            <Button variant="outline" onClick={() => backupFileInput.current?.click()} className="gap-1.5">
              <Upload size={15} aria-hidden="true" />
              {t('features.dataTransfer.database.restore')}
            </Button>
            <input
              ref={backupFileInput}
              type="file"
              accept=".apb,.sql"
              hidden
              onChange={(event) => {
                const file = event.currentTarget.files?.[0];
                event.currentTarget.value = '';
                if (file) void selectRestoreFile(file);
              }}
            />
          </div>

          {dbStatus && <div role="status" className="break-all rounded-xl border border-[var(--border)] bg-[var(--surface-subtle)] px-4 py-3 text-sm text-[var(--text)]">{dbStatus}</div>}
        </section>
      )}

      {user?.isSuperAdmin && <ResticBackupPanel />}

      {user?.isAdmin && (
        <section className="kawaii-sticker p-5 space-y-4">
          <div>
            <h2 className="flex items-center gap-2 text-lg font-semibold text-[var(--text)]">
              <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-xl bg-[var(--primary-light-bg)] text-[var(--primary)]">
                <KawaiiSunCloudIcon size={17} aria-hidden="true" />
              </span>
              {t('features.dataTransfer.mega.title')}
            </h2>
            <p className="text-sm text-[var(--text-secondary)] mt-1">
              {t('features.dataTransfer.mega.description')}
            </p>
          </div>

          <div className="grid gap-3 rounded-xl border border-[var(--border)] bg-[var(--surface-subtle)] p-4 text-sm text-[var(--text)] sm:grid-cols-2">
            <p><span className="font-medium">{t('features.dataTransfer.mega.state')}</span>{megaS4Status?.configured ? t('features.dataTransfer.mega.configured') : t('features.dataTransfer.mega.notConfigured')}</p>
            <p><span className="font-medium">Region：</span>{megaS4Status?.region || 'eu-central-1'}</p>
            <p><span className="font-medium">{t('features.dataTransfer.mega.bucket')}</span>{megaS4Status?.bucket || t('features.dataTransfer.mega.notConfigured')}</p>
            <p><span className="font-medium">Prefix：</span>{megaS4Status?.prefix || 'assetpilot'}</p>
            <p className="sm:col-span-2"><span className="font-medium">Endpoint：</span>{megaS4Status?.endpoint || 'https://s3.eu-central-1.s4.mega.io'}</p>
            {!!megaS4Status?.missing?.length && (
              <p className="sm:col-span-2 text-[var(--today-text)]">
                {t('features.dataTransfer.mega.missing', { items: megaS4Status.missing.join(', ') })}
              </p>
            )}
          </div>

          <div className="flex flex-wrap gap-3">
            <Button onClick={() => openBackupDialog({ kind: 'cloud' })} disabled={!user.isSuperAdmin || !megaS4Status?.configured} className="gap-1.5">
              <CloudUpload size={15} aria-hidden="true" />
              {t('features.dataTransfer.mega.upload')}
            </Button>
            <Button
              variant="outline"
              onClick={() => {
                // 只改前綴不用確認，所以說明之後仍然打開表單。
                if (!showMegaS4Form) void mayStart('mega');
                if (!showMegaS4Form && megaS4Status) {
                  setMegaS4FormData(prev => ({
                    ...prev,
                    bucket: megaS4Status.bucket || '',
                    region: megaS4Status.region || 'eu-central-1',
                    endpoint: megaS4Status.endpoint?.match(/^https:\/\/s3\.\w[\w-]*\.s4\.mega\.io$/) ? '' : (megaS4Status.endpoint || ''),
                    prefix: megaS4Status.prefix || 'assetpilot',
                    accessKeyId: '',
                    secretAccessKey: '',
                  }));
                }
                setShowMegaS4Form(prev => !prev);
                setMegaS4Message('');
              }}
            >
              {showMegaS4Form ? t('features.dataTransfer.mega.cancelConfigure') : t('features.dataTransfer.mega.configure')}
            </Button>
          </div>

          {showMegaS4Form && (
            <form
              onSubmit={handleMegaS4Configure}
              className="rounded-lg border border-slate-200 bg-slate-50 dark:border-slate-800 dark:bg-slate-950/50 p-4 space-y-1"
            >
              <p className="text-xs text-slate-500 dark:text-slate-400 pb-2">
                {t('features.dataTransfer.mega.formHelp')}
              </p>
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-x-4">
                <Input label={t('features.dataTransfer.mega.bucketName')} value={megaS4FormData.bucket}
                  onChange={e => setMegaS4FormData(p => ({ ...p, bucket: e.target.value }))}
                  placeholder="my-bucket" autoComplete="off" />
                <Select label="Region" value={megaS4FormData.region}
                  onChange={e => setMegaS4FormData(p => ({ ...p, region: e.target.value }))}
                  options={['eu-central-1', 'eu-central-2', 'ca-central-1', 'ca-west-1']} />
                <Input label="Access Key ID" value={megaS4FormData.accessKeyId}
                  onChange={e => setMegaS4FormData(p => ({ ...p, accessKeyId: e.target.value }))}
                  placeholder="Access Key ID" autoComplete="off" spellCheck={false} />
                <Input label="Secret Access Key" type="password" value={megaS4FormData.secretAccessKey}
                  onChange={e => setMegaS4FormData(p => ({ ...p, secretAccessKey: e.target.value }))}
                  placeholder="Secret Access Key" autoComplete="new-password" />
                <Input label={t('features.dataTransfer.mega.prefix')} value={megaS4FormData.prefix}
                  onChange={e => setMegaS4FormData(p => ({ ...p, prefix: e.target.value }))}
                  placeholder="assetpilot" />
                <Input label={t('features.dataTransfer.mega.endpoint')} value={megaS4FormData.endpoint}
                  onChange={e => setMegaS4FormData(p => ({ ...p, endpoint: e.target.value }))}
                  placeholder={`https://s3.${megaS4FormData.region}.s4.mega.io`} />
              </div>
              <div className="flex gap-3 pt-1">
                <Button type="submit" disabled={megaS4Saving}>{megaS4Saving ? t('common.saving') : t('features.dataTransfer.mega.saveSettings')}</Button>
                <Button type="button" variant="outline" onClick={() => setShowMegaS4Form(false)} disabled={megaS4Saving}>{t('common.cancel')}</Button>
              </div>
            </form>
          )}

          {stepUp?.place === 'mega' && <StepUpError error={stepUp.error} returnTo="/settings/export" />}
          {megaS4Message && <div role="status" className="break-all rounded-lg border border-slate-200 bg-slate-50 px-4 py-3 text-sm text-slate-700 dark:border-slate-800 dark:bg-slate-950/50 dark:text-slate-300">{megaS4Message}</div>}
        </section>
      )}
      {backupAction && (
        <Modal open onClose={closeBackupDialog} title={backupActionTitle[backupAction.kind]}>
          <form onSubmit={submitBackupAction} className="space-y-3 pt-4" aria-busy={backupSubmitting}>
            {backupAction.kind === 'restore' && (
              <div className="space-y-1 text-sm">
                <p className="break-all font-medium">{backupAction.file.name}</p>
                <p>{t('features.dataTransfer.database.restoreHelp')}</p>
                {!backupAction.encrypted && <p>{t('features.dataTransfer.database.legacyPassphraseHelp')}</p>}
              </div>
            )}
            <p id="backup-passphrase-help" className="text-sm text-muted-foreground">
              {t('features.dataTransfer.database.passphraseHelp')}
            </p>
            <Input
              label={t('features.dataTransfer.database.passphraseLabel')}
              type="password"
              autoComplete={confirmBackupPassphrase ? 'new-password' : 'off'}
              spellCheck={false}
              required
              aria-describedby="backup-passphrase-help"
              value={backupPassphrase}
              onChange={(event) => setBackupPassphrase(event.target.value)}
              disabled={backupSubmitting}
            />
            {confirmBackupPassphrase && (
              <Input
                label={t('features.dataTransfer.database.passphraseConfirmation')}
                type="password"
                autoComplete="new-password"
                spellCheck={false}
                required
                value={backupConfirmation}
                onChange={(event) => setBackupConfirmation(event.target.value)}
                disabled={backupSubmitting}
              />
            )}
            <StepUpError error={backupError} returnTo="/settings/export" />
            <div className="flex justify-end gap-3 pt-1">
              <Button type="button" variant="outline" onClick={closeBackupDialog} disabled={backupSubmitting}>
                {t('common.cancel')}
              </Button>
              <Button type="submit" disabled={backupSubmitting}>
                {backupSubmitting ? backupProgressLabel[backupAction.kind] : t('common.confirm')}
              </Button>
            </div>
          </form>
        </Modal>
      )}
    </div>
  );
}
