'use client';

import { useState, useEffect, useCallback, useMemo } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { apiGet, apiPost, apiPut, apiPatch, apiDelete } from '@/lib/clientApi';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/Input';
import { Select } from '@/components/ui/Select';
import { Dialog, DialogContent, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { useT } from '@/components/i18n/I18nProvider';
import { localeTag } from '@/lib/i18n/localeTag';
import { Plus, Trash2, Edit3, Power } from 'lucide-react';
import {
  KawaiiBankBuildingIcon,
  KawaiiCalendarSakuraIcon,
  KawaiiCashBillIcon,
  KawaiiCoinBadge,
  KawaiiCreditCardIcon,
  KawaiiEmptyState,
  KawaiiPiggyBankIcon,
  KawaiiPlusHeartIcon,
  KawaiiSparkleIcon,
  KawaiiStockSproutIcon,
  KawaiiWalletIcon,
} from '@/components/icons/KawaiiIcons';
import CreditCardRepaymentDialog from './CreditCardRepaymentDialog';

const ACCOUNT_TYPES = [
  { value: 'securities', labelKey: 'features.accounts.typeLabels.securities', icon: KawaiiStockSproutIcon, surface: 'var(--net-bg)' },
  { value: 'bank', labelKey: 'features.accounts.typeLabels.bank', icon: KawaiiBankBuildingIcon, surface: 'var(--primary-light-bg)' },
  { value: 'credit_card', labelKey: 'features.accounts.typeLabels.credit_card', icon: KawaiiCreditCardIcon, surface: 'var(--expense-bg)' },
  { value: 'cash', labelKey: 'features.accounts.typeLabels.cash', icon: KawaiiCashBillIcon, surface: 'var(--income-bg)' },
  { value: 'virtual_wallet', labelKey: 'features.accounts.typeLabels.virtual_wallet', icon: KawaiiWalletIcon, surface: 'var(--primary-light-bg)' },
  { value: 'other', labelKey: 'features.accounts.typeLabels.other', icon: KawaiiCoinBadge, surface: 'var(--surface-subtle)' },
];

const EMPTY_FORM = {
  name: '',
  category: 'bank',
  currency: 'TWD',
  initialBalance: '',
  icon: 'fa-wallet',
  excludeFromTotal: false,
  linkedBankId: '',
  overseasFeeRate: '',
  statementClosingDay: '',
  isActive: true,
};

function fmt(n: number | string, currency = 'TWD', locale = 'zh-TW') {
  const num = Math.round(Number(n) || 0);
  return (currency === 'TWD' ? 'NT$ ' : '') + num.toLocaleString(localeTag(locale)) + (currency !== 'TWD' ? ` ${currency}` : '');
}

// 'YYYY-MM-DD' -> 'M/D' for statement-cycle ranges.
function mdLabel(dateStr: string) {
  const m = /^\d{4}-(\d{2})-(\d{2})$/.exec(String(dateStr || ''));
  return m ? `${Number(m[1])}/${Number(m[2])}` : '';
}

function categoryLabel(category: string, t: (path: string) => string) {
  const item = ACCOUNT_TYPES.find((entry) => entry.value === category);
  return item ? t(item.labelKey) : category || t('features.accounts.typeLabels.other');
}

export default function AccountsClient() {
  const { t, locale } = useT();
  const { canWrite } = useActiveLedger();
  const [accounts, setAccounts] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [form, setForm] = useState(EMPTY_FORM);
  const [editId, setEditId] = useState<string | null>(null);
  const [accountDialogOpen, setAccountDialogOpen] = useState(false);
  const [saving, setSaving] = useState(false);
  const [formError, setFormError] = useState('');
  const [deleteId, setDeleteId] = useState<string | null>(null);
  const [repaymentOpen, setRepaymentOpen] = useState(false);
  const [fxRates, setFxRates] = useState<{ currency: string; rateToTwd: number }[]>([]);
  const [fxSettings, setFxSettings] = useState<{ autoUpdate: boolean; lastSyncedAt?: number; sharedLedger?: boolean }>({ autoUpdate: false });
  const [newFxCurrency, setNewFxCurrency] = useState('');
  const [newFxRate, setNewFxRate] = useState('');
  const [fxSaving, setFxSaving] = useState(false);
  const [fxMsg, setFxMsg] = useState('');
  const [fxSyncing, setFxSyncing] = useState(false);
  const [defaultCurrency, setDefaultCurrency] = useState('TWD');
  const [cyclesOpen, setCyclesOpen] = useState(false);
  const [cyclesAccount, setCyclesAccount] = useState<any>(null);
  const [cyclesData, setCyclesData] = useState<any>(null);
  const [cyclesLoading, setCyclesLoading] = useState(false);
  const [cyclesError, setCyclesError] = useState('');

  const loadFxRates = useCallback(async () => {
    try {
      const data = await apiGet('/api/exchange-rates');
      setFxRates(data.rates || []);
      setFxSettings(data.settings || { autoUpdate: false });
    } catch (_) {}
  }, []);

  const load = useCallback(async () => {
    try {
      const [data, settings] = await Promise.all([
        apiGet('/api/accounts'),
        apiGet('/api/user/settings/default-currency').catch(() => ({ defaultCurrency: 'TWD' })),
      ]);
      setAccounts(data || []);
      setDefaultCurrency(String(settings?.defaultCurrency || 'TWD').toUpperCase());
    } catch (e: any) {
      setError(e.message);
    }
    setLoading(false);
  }, []);

  useEffect(() => { load(); loadFxRates(); }, [load, loadFxRates]);

  const bankAccounts = useMemo(() => accounts.filter((account) => account.category === 'bank'), [accounts]);
  const creditAccounts = useMemo(() => accounts.filter((account) => account.category === 'credit_card'), [accounts]);
  const groupedBanks = useMemo(() => {
    const map = new Map<string, { bank: any; cards: any[] }>();
    bankAccounts.forEach((bank) => map.set(bank.id, { bank, cards: [] }));
    creditAccounts.forEach((card) => {
      if (card.linkedBankId && map.has(card.linkedBankId)) map.get(card.linkedBankId)?.cards.push(card);
    });
    return Array.from(map.values());
  }, [bankAccounts, creditAccounts]);

  const ungroupedAccounts = useMemo(() => {
    const linkedCreditIds = new Set(creditAccounts.filter((card) => card.linkedBankId).map((card) => card.id));
    return accounts.filter((account) => {
      if (account.category === 'bank') return false;
      if (linkedCreditIds.has(account.id)) return false;
      return true;
    });
  }, [accounts, creditAccounts]);

  async function handleSave(e: React.FormEvent) {
    e.preventDefault();
    if (!form.name.trim()) { setFormError(t('features.accounts.messages.nameRequired')); return; }
    setSaving(true);
    setFormError('');
    const body = {
      name: form.name,
      category: form.category,
      currency: form.currency,
      initialBalance: Number(form.initialBalance || 0),
      icon: form.icon,
      excludeFromTotal: form.excludeFromTotal,
      linkedBankId: form.category === 'credit_card' ? (form.linkedBankId || null) : null,
      overseasFeeRate: form.category === 'credit_card' && form.overseasFeeRate !== '' ? Number(form.overseasFeeRate) : null,
      statementClosingDay: form.category === 'credit_card' && form.statementClosingDay !== '' ? Number(form.statementClosingDay) : null,
      isActive: form.category === 'credit_card' ? form.isActive : true,
    };
    try {
      if (editId) await apiPut(`/api/accounts/${editId}`, body);
      else await apiPost('/api/accounts', body);
      await load();
      setAccountDialogOpen(false);
      setEditId(null);
    } catch (e: any) {
      setFormError(e.message);
    }
    setSaving(false);
  }

  async function handleDelete() {
    if (!deleteId) return;
    try {
      await apiDelete(`/api/accounts/${deleteId}`);
      setDeleteId(null);
      await load();
    } catch (e: any) {
      alert(e.message);
    }
  }

  async function handleFxAdd(e: React.FormEvent) {
    e.preventDefault();
    const currency = newFxCurrency.trim().toUpperCase();
    const rate = Number(newFxRate);
    if (!currency || !/^[A-Z]{3}$/.test(currency)) { setFxMsg(t('features.accounts.messages.currencyInvalid')); return; }
    if (!(rate > 0)) { setFxMsg(t('features.accounts.messages.rateInvalid')); return; }
    setFxSaving(true);
    setFxMsg('');
    try {
      const existing = fxRates.filter((r) => r.currency !== currency && r.currency !== 'TWD');
      const data = await apiPut('/api/exchange-rates', { rates: [...existing, { currency, rateToTwd: rate }] });
      setFxRates(data.rates || []);
      setFxSettings(data.settings || fxSettings);
      setNewFxCurrency('');
      setNewFxRate('');
      setFxMsg(t('features.accounts.messages.saved'));
    } catch (e: any) { setFxMsg(e.message || t('features.accounts.messages.saveFailed')); }
    setFxSaving(false);
  }

  async function handleFxDelete(currency: string) {
    setFxSaving(true);
    setFxMsg('');
    try {
      await apiDelete(`/api/exchange-rates/${currency}`);
      setFxRates((prev) => prev.filter((r) => r.currency !== currency));
    } catch (e: any) { setFxMsg(e.message || t('features.accounts.messages.deleteFailed')); }
    setFxSaving(false);
  }

  async function handleFxAutoUpdate(enabled: boolean) {
    try {
      await apiPut('/api/exchange-rates/settings', { autoUpdate: enabled });
      setFxSettings((s) => ({ ...s, autoUpdate: enabled }));
    } catch (_) {}
  }

  async function handleFxSync() {
    setFxSyncing(true);
    setFxMsg('');
    try {
      const data = await apiPost('/api/exchange-rates/refresh', { currencies: fxRates.filter((r) => r.currency !== 'TWD').map((r) => r.currency) });
      setFxRates(data.rates || []);
      setFxSettings(data.settings || fxSettings);
      setFxMsg(data.message || t('features.accounts.messages.ratesUpdated'));
    } catch (e: any) { setFxMsg(e.message || t('features.accounts.messages.syncFailed')); }
    setFxSyncing(false);
  }

  const totalAssets = accounts.filter((account) => !account.excludeFromTotal).reduce((sum, account) => sum + (Number(account.twdAccumulated) || 0), 0);
  const totalCreditOutstanding = creditAccounts.reduce((sum, account) => sum + Math.max(0, -(Number(account.twdAccumulated) || 0)), 0);

  function openAdd() {
    setForm({ ...EMPTY_FORM, currency: defaultCurrency });
    setEditId(null);
    setFormError('');
    setAccountDialogOpen(true);
  }

  function openEdit(account: any) {
    setForm({
      name: account.name,
      category: account.category || 'other',
      currency: account.currency || 'TWD',
      initialBalance: String(account.initialBalance ?? account.balance ?? ''),
      icon: account.icon || 'fa-wallet',
      excludeFromTotal: !!account.excludeFromTotal,
      linkedBankId: account.linkedBankId || '',
      overseasFeeRate: account.overseasFeeRate != null ? String(account.overseasFeeRate) : '',
      statementClosingDay: account.statementClosingDay != null ? String(account.statementClosingDay) : '',
      isActive: account.isActive !== false,
    });
    setEditId(account.id);
    setFormError('');
    setAccountDialogOpen(true);
  }

  async function toggleCard(account: any) {
    if (account.category !== 'credit_card') return;
    try {
      await apiPatch(`/api/accounts/${account.id}`, { isActive: account.isActive === false });
      await load();
    } catch (e: any) {
      alert(e.message || t('features.accounts.messages.saveFailed'));
    }
  }

  async function openCycles(account: any) {
    setCyclesAccount(account);
    setCyclesData(null);
    setCyclesError('');
    setCyclesOpen(true);
    setCyclesLoading(true);
    try {
      const data = await apiGet(`/api/accounts/${account.id}/cycles?count=12`);
      setCyclesData(data);
    } catch (e: any) {
      setCyclesError(e?.message || t('features.accounts.messages.loadFailed'));
    }
    setCyclesLoading(false);
  }

  function renderAccountCard(account: any) {
    const typeMeta = ACCOUNT_TYPES.find((item) => item.value === account.category);
    const Icon = typeMeta?.icon || KawaiiCoinBadge;
    const medallionBg = typeMeta?.surface || 'var(--primary-light-bg)';
    return (
      <div key={account.id} className={`rounded-2xl border border-[var(--border)] bg-[var(--surface)] p-4 shadow-xs transition-shadow hover:shadow-sm ${account.category === 'credit_card' && account.isActive === false ? 'opacity-70' : ''}`}>
        <div className="flex justify-between items-start mb-2 gap-2">
          <div className="flex items-center gap-3 min-w-0">
            <span
              aria-hidden="true"
              className="inline-flex size-11 shrink-0 items-center justify-center rounded-2xl"
              style={{ backgroundColor: medallionBg }}
            >
              <Icon size={24} />
            </span>
            <div className="min-w-0">
              <h3 className="font-semibold text-lg truncate text-[var(--text)]">{account.name}</h3>
              <div className="flex items-center gap-2">
                <p className="text-sm text-[var(--text-secondary)]">{categoryLabel(account.category, t)}</p>
                {account.category === 'credit_card' && account.isActive === false && <span className="text-xs bg-[var(--warning-bg)] text-[var(--today-text)] px-2 py-0.5 rounded-full">{t('features.accounts.cardDisabled')}</span>}
              </div>
            </div>
          </div>
          {canWrite && <div className="flex gap-1 shrink-0">
            {account.category === 'credit_card' && (
              <Button variant="ghost" size="icon" className={account.isActive === false ? 'text-[var(--income)]' : 'text-[var(--today-text)]'} onClick={() => toggleCard(account)} title={account.isActive === false ? t('features.accounts.enableCard') : t('features.accounts.disableCard')}>
                <Power size={16} />
              </Button>
            )}
            <Button variant="ghost" size="icon" aria-label={t('features.accounts.editAccount')} onClick={() => openEdit(account)}><Edit3 size={16} /></Button>
            <Button variant="ghost" size="icon" aria-label={t('common.delete')} className="text-red-500" onClick={() => setDeleteId(account.id)}><Trash2 size={16} /></Button>
          </div>}
        </div>
        <p className="font-bold text-lg mt-2 tabular-nums text-[var(--text)]">{fmt(account.balance, account.currency, locale)}</p>
        {account.currency !== 'TWD' && <p className="text-sm text-[var(--text-muted)] mt-1 tabular-nums">{t('features.accounts.convertedTotal', { amount: fmt(account.twdAccumulated, 'TWD', locale) })}</p>}
        {account.linkedBankId && <p className="text-xs text-[var(--text-secondary)] mt-2 inline-flex items-center gap-1.5"><KawaiiBankBuildingIcon size={13} aria-hidden="true" />{t('features.accounts.linkedBankLine', { name: bankAccounts.find((item) => item.id === account.linkedBankId)?.name || t('features.common.notRecorded') })}</p>}
        {account.overseasFeeRate != null && <p className="text-xs text-[var(--text-muted)] mt-1 tabular-nums">{t('features.accounts.overseasFeeRateLine', { rate: account.overseasFeeRate })}</p>}
        {account.statementClosingDay != null && (
          <p className="text-xs text-[var(--text-muted)] mt-2 inline-flex items-center gap-1.5"><KawaiiCalendarSakuraIcon size={13} aria-hidden="true" />{t('features.accounts.closingDayLine', { day: account.statementClosingDay })}</p>
        )}
        {account.statementClosingDay != null && account.cycleSpending != null && (
          <p className="text-sm font-medium text-[var(--expense)] mt-1 tabular-nums">
            {t('features.accounts.cycleSpending', { amount: fmt(account.cycleSpending, account.currency, locale) })}
            {account.cycleStart && account.cycleEnd && (
              <span className="text-xs font-normal text-[var(--text-muted)] ml-1">（{mdLabel(account.cycleStart)}–{mdLabel(account.cycleEnd)}）</span>
            )}
          </p>
        )}
        {account.statementClosingDay != null && account.lastCycleSpending != null && (
          <p className="text-sm mt-1 tabular-nums">
            <span className="text-[var(--text-secondary)]">{t('features.accounts.lastCycleBill')}</span>
            <span className="font-medium text-[var(--expense)]">{t('features.accounts.billSpending', { amount: fmt(account.lastCycleSpending, account.currency, locale) })}</span>
            <span className="text-[var(--text-muted)]"> / </span>
            <span className="font-medium text-[var(--income)]">{t('features.accounts.billPaid', { amount: fmt(account.lastCyclePayment ?? 0, account.currency, locale) })}</span>
            {account.lastCycleStart && account.lastCycleEnd && (
              <span className="text-xs font-normal text-[var(--text-muted)] ml-1">（{mdLabel(account.lastCycleStart)}–{mdLabel(account.lastCycleEnd)}）</span>
            )}
          </p>
        )}
        {account.statementClosingDay != null && (
          <button type="button" onClick={() => openCycles(account)} className="text-xs font-semibold text-[var(--primary)] hover:underline mt-2 block">{t('features.accounts.viewCycles')}</button>
        )}
        {account.excludeFromTotal && <span className="inline-block text-xs text-[var(--text-muted)] bg-[var(--surface-subtle)] px-2.5 py-0.5 rounded-full mt-2">{t('features.accounts.excludeFromTotal')}</span>}
      </div>
    );
  }

  return (
    <div className="space-y-6">
      <div className="flex items-center gap-3">
        <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--primary-light-bg)' }} aria-hidden="true">
          <KawaiiWalletIcon size={22} />
        </span>
        <h2 className="text-2xl font-bold text-[var(--text)]">{t('features.accounts.title')}</h2>
      </div>

      <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
        <div className="flex items-center gap-4 p-5 bg-[var(--surface)] border border-[var(--border)] rounded-2xl shadow-xs">
          <span className="flex h-12 w-12 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--income-bg)' }} aria-hidden="true">
            <KawaiiPiggyBankIcon size={26} />
          </span>
          <div>
            <p className="text-sm text-[var(--text-secondary)]">{t('features.accounts.totalAssets')}</p>
            <p className="text-2xl font-bold tabular-nums text-[var(--income)]">NT$ {Math.round(totalAssets).toLocaleString(localeTag(locale))}</p>
          </div>
        </div>
        <div className="flex items-center gap-4 p-5 bg-[var(--surface)] border border-[var(--border)] rounded-2xl shadow-xs">
          <span className="flex h-12 w-12 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--expense-bg)' }} aria-hidden="true">
            <KawaiiCreditCardIcon size={26} />
          </span>
          <div>
            <p className="text-sm text-[var(--text-secondary)]">{t('features.accounts.creditOutstanding')}</p>
            <p className="text-2xl font-bold tabular-nums text-[var(--expense)]">NT$ {Math.round(totalCreditOutstanding).toLocaleString(localeTag(locale))}</p>
          </div>
        </div>
      </div>

      <div className="flex flex-wrap gap-3">
        <Dialog open={canWrite && accountDialogOpen} onOpenChange={setAccountDialogOpen}>
          {canWrite && <Button className="gap-2 rounded-2xl" onClick={openAdd}><KawaiiPlusHeartIcon size={17} aria-hidden="true" /> {t('features.accounts.addAccount')}</Button>}
          <DialogContent>
            <DialogHeader><DialogTitle>{editId ? t('features.accounts.editAccount') : t('features.accounts.newAccount')}</DialogTitle></DialogHeader>
            <form onSubmit={handleSave} className="space-y-4">
              <Input label={t('features.accounts.accountName')} value={form.name} onChange={(e) => setForm((current) => ({ ...current, name: e.target.value }))} />
              <Select label={t('features.common.type')} options={ACCOUNT_TYPES.map((item) => ({ label: t(item.labelKey), value: item.value }))} value={form.category} onChange={(e) => setForm((current) => ({ ...current, category: e.target.value }))} />
              <Input label={t('features.common.currency')} value={form.currency} onChange={(e) => setForm((current) => ({ ...current, currency: e.target.value.toUpperCase() }))} />
              <Input label={editId ? t('features.accounts.initialBalanceEdit') : t('features.accounts.initialBalance')} type="number" step="any" value={form.initialBalance} onChange={(e) => setForm((current) => ({ ...current, initialBalance: e.target.value }))} />
              {form.category === 'credit_card' && (
                <>
                  <Select label={t('features.accounts.linkedBank')} options={[{ label: t('features.accounts.ungrouped'), value: '' }, ...bankAccounts.map((bank) => ({ label: bank.name, value: bank.id }))]} value={form.linkedBankId} onChange={(e) => setForm((current) => ({ ...current, linkedBankId: e.target.value }))} />
                  <Input label={t('features.accounts.overseasFeeRate')} type="number" step="0.01" value={form.overseasFeeRate} onChange={(e) => setForm((current) => ({ ...current, overseasFeeRate: e.target.value }))} />
                  <Input label={t('features.accounts.statementClosingDay')} type="number" min="1" max="31" step="1" placeholder={t('features.accounts.statementClosingDayPlaceholder')} value={form.statementClosingDay} onChange={(e) => setForm((current) => ({ ...current, statementClosingDay: e.target.value }))} />
                 <label className="flex items-center gap-2">
                   <input type="checkbox" checked={form.isActive} onChange={(e) => setForm((current) => ({ ...current, isActive: e.target.checked }))} className="w-4 h-4" />
                   {t('features.accounts.cardActive')}
                 </label>
                </>
              )}
              <label className="flex items-center gap-2">
                <input type="checkbox" checked={form.excludeFromTotal} onChange={(e) => setForm((current) => ({ ...current, excludeFromTotal: e.target.checked }))} className="w-4 h-4" />
                {t('features.accounts.excludeFromTotal')}
              </label>
              {formError && <p className="text-red-500 text-sm">{formError}</p>}
              <div className="flex justify-end gap-2">
                <Button type="button" variant="outline" onClick={() => setAccountDialogOpen(false)}>{t('common.cancel')}</Button>
                <Button type="submit" disabled={saving}>{saving ? t('common.saving') : t('common.save')}</Button>
              </div>
            </form>
          </DialogContent>
        </Dialog>

        {canWrite && creditAccounts.length > 0 && (
          <Button variant="outline" className="gap-2 rounded-2xl" onClick={() => setRepaymentOpen(true)}>
            <KawaiiCreditCardIcon size={17} aria-hidden="true" />
            {t('features.accounts.repayment.title')}
          </Button>
        )}
      </div>

      {error && <p className="text-red-500 text-sm">{error}</p>}

      {loading ? <p className="text-[var(--text-muted)]">{t('common.loading')}</p> : accounts.length === 0 ? (
        <div className="empty-state rounded-2xl border border-dashed" style={{ borderColor: 'var(--border-strong)', background: 'var(--surface)' }}>
          <KawaiiEmptyState variant="pilot" size={108} aria-hidden="true" />
          <p className="empty-state-title">{t('common.noData')}</p>
        </div>
      ) : (
        <div className="space-y-6">
          {groupedBanks.map((group) => (
            <section key={group.bank.id} className="space-y-3">
              <div className="flex items-center gap-2.5">
                <span className="flex h-8 w-8 items-center justify-center rounded-xl" style={{ background: 'var(--primary-light-bg)' }} aria-hidden="true">
                  <KawaiiBankBuildingIcon size={18} />
                </span>
                <h3 className="text-lg font-semibold text-[var(--text)]">{group.bank.name}</h3>
                <span className="text-sm tabular-nums text-[var(--text-secondary)]">{fmt(group.bank.balance, group.bank.currency, locale)}</span>
              </div>
              <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4">
                {renderAccountCard(group.bank)}
                {group.cards.map(renderAccountCard)}
              </div>
            </section>
          ))}

          {ungroupedAccounts.length > 0 && (
            <section className="space-y-3">
              <div className="flex items-center gap-2.5">
                <span className="flex h-8 w-8 items-center justify-center rounded-xl" style={{ background: 'var(--net-bg)' }} aria-hidden="true">
                  <KawaiiSparkleIcon size={17} />
                </span>
                <h3 className="text-lg font-semibold text-[var(--text)]">{t('features.accounts.otherAccounts')}</h3>
              </div>
              <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4">
                {ungroupedAccounts.map(renderAccountCard)}
              </div>
            </section>
          )}
        </div>
      )}

      <CreditCardRepaymentDialog
        open={canWrite && repaymentOpen}
        onClose={() => setRepaymentOpen(false)}
        bankAccounts={bankAccounts}
        defaultCurrency={defaultCurrency}
        onDone={load}
      />

      {canWrite && deleteId && (
        <div className="fixed inset-0 bg-black/50 flex items-center justify-center z-50">
          <div className="bg-white p-6 rounded-lg shadow-xl dark:bg-slate-900 dark:text-slate-100">
            <h3 className="text-lg font-semibold mb-4">{t('common.confirmDelete')}</h3>
            <p className="mb-4">{t('features.accounts.deleteMessage')}</p>
            <div className="flex justify-end gap-2">
              <Button variant="outline" onClick={() => setDeleteId(null)}>{t('common.cancel')}</Button>
              <Button variant="destructive" onClick={handleDelete}>{t('common.confirm')}</Button>
            </div>
          </div>
        </div>
      )}

      {cyclesOpen && (
        <div className="fixed inset-0 bg-black/50 flex items-center justify-center z-50 p-4" onClick={() => setCyclesOpen(false)}>
          <div className="bg-white dark:bg-slate-900 dark:text-slate-100 rounded-lg shadow-xl w-full max-w-lg max-h-[80vh] flex flex-col" onClick={(e) => e.stopPropagation()}>
            <div className="flex justify-between items-center p-5 border-b border-slate-200 dark:border-slate-800">
              <div>
                <h3 className="text-lg font-semibold">{t('features.accounts.cycles.title')}</h3>
                <p className="text-sm text-slate-500">{t('features.accounts.cycles.closingDay', { name: cyclesAccount?.name || '', day: cyclesAccount?.statementClosingDay || '' })}</p>
              </div>
              <Button variant="ghost" onClick={() => setCyclesOpen(false)}>{t('common.close')}</Button>
            </div>
            <div className="overflow-auto p-5">
              <p className="text-xs text-slate-400 mb-3">{t('features.accounts.cycles.help')}</p>
              {cyclesLoading && <p className="text-sm text-slate-500">{t('common.loading')}</p>}
              {cyclesError && <p className="text-sm text-red-500">{cyclesError}</p>}
              {!cyclesLoading && !cyclesError && cyclesData && (
                <table className="w-full text-sm">
                  <thead>
                    <tr className="text-slate-500 border-b border-slate-200 dark:border-slate-800">
                      <th className="text-left font-medium py-2">{t('features.accounts.cycles.period')}</th>
                      <th className="text-right font-medium py-2">{t('features.accounts.cycles.spending')}</th>
                      <th className="text-right font-medium py-2">{t('features.accounts.cycles.payment')}</th>
                    </tr>
                  </thead>
                  <tbody>
                    {cyclesData.cycles?.map((c: any) => (
                      <tr key={c.start} className="border-b border-slate-100 dark:border-slate-800/60">
                        <td className="py-2">
                          {mdLabel(c.start)}–{mdLabel(c.end)}
                          {c.current && <span className="ml-2 text-xs text-blue-600 bg-blue-50 dark:bg-blue-950/40 px-1.5 py-0.5 rounded">{t('features.accounts.cycles.current')}</span>}
                        </td>
                        <td className="py-2 text-right text-rose-600">{fmt(c.spending, cyclesData.currency, locale)}</td>
                        <td className="py-2 text-right text-emerald-600">{fmt(c.payment, cyclesData.currency, locale)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              )}
              {!cyclesLoading && !cyclesError && cyclesData?.cycles?.length === 0 && (
                <p className="text-sm text-slate-500">{t('common.noData')}</p>
              )}
            </div>
          </div>
        </div>
      )}

      <section className="p-6 bg-[var(--surface)] border border-[var(--border)] rounded-2xl shadow-xs space-y-4">
        <div className="flex items-center justify-between flex-wrap gap-3">
          <h3 className="flex items-center gap-2 text-lg font-semibold text-[var(--text)]">
            <KawaiiCoinBadge size={20} aria-hidden="true" />
            <span>{t('features.accounts.fx.title')}</span>
          </h3>
          {canWrite && <div className="flex items-center gap-3 flex-wrap">
            {!fxSettings.sharedLedger && (
              <label className="flex items-center gap-2 text-sm cursor-pointer">
                <input type="checkbox" checked={fxSettings.autoUpdate} onChange={(e) => handleFxAutoUpdate(e.target.checked)} className="w-4 h-4" />
                {t('features.accounts.fx.autoUpdate')}
              </label>
            )}
            <Button variant="outline" size="sm" onClick={handleFxSync} disabled={fxSyncing}>
              {fxSyncing ? t('features.accounts.fx.syncing') : t('features.accounts.fx.syncNow')}
            </Button>
          </div>}
        </div>
        {fxSettings.lastSyncedAt ? (
          <p className="text-xs text-slate-500">{t('features.accounts.fx.lastSynced', { date: new Date(fxSettings.lastSyncedAt).toLocaleString(localeTag(locale)) })}</p>
        ) : null}
        {fxRates.filter((r) => r.currency !== 'TWD').length > 0 ? (
          <div className="overflow-x-auto">
            <table className="w-full text-sm">
              <thead>
                <tr className="border-b text-slate-500 text-left">
                  <th className="pb-2 pr-6">{t('features.accounts.fx.currency')}</th>
                  <th className="pb-2 pr-6">{t('features.accounts.fx.unitToTwd')}</th>
                  {canWrite && <th className="pb-2"></th>}
                </tr>
              </thead>
              <tbody>
                {fxRates.filter((r) => r.currency !== 'TWD').map((r) => (
                  <tr key={r.currency} className="border-b last:border-0">
                    <td className="py-2 pr-6 font-medium">{r.currency}</td>
                    <td className="py-2 pr-6">{r.rateToTwd}</td>
                    {canWrite && <td className="py-2">
                      <Button variant="ghost" size="sm" className="text-red-500 hover:text-red-700 h-7 px-2" onClick={() => handleFxDelete(r.currency)} disabled={fxSaving}>{t('common.delete')}</Button>
                    </td>}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        ) : (
          <p className="text-sm text-slate-500">{t('features.accounts.fx.empty')}</p>
        )}
        {canWrite && <form onSubmit={handleFxAdd} className="flex flex-wrap gap-2 items-end">
          <div className="flex flex-col gap-1">
            <label className="text-xs text-slate-500">{t('features.accounts.fx.currencyLabel')}</label>
            <input
              type="text" maxLength={3} placeholder="USD"
              className="w-24 px-3 py-2 border border-slate-300 rounded-md text-sm focus:outline-none focus:ring-2 focus:ring-primary"
              value={newFxCurrency} onChange={(e) => setNewFxCurrency(e.target.value.toUpperCase())}
            />
          </div>
          <div className="flex flex-col gap-1">
            <label className="text-xs text-slate-500">{t('features.accounts.fx.rateToTwd')}</label>
            <input
              type="number" min="0.0001" step="0.0001" placeholder="32.5"
              className="w-32 px-3 py-2 border border-slate-300 rounded-md text-sm focus:outline-none focus:ring-2 focus:ring-primary"
              value={newFxRate} onChange={(e) => setNewFxRate(e.target.value)}
            />
          </div>
          <Button type="submit" size="sm" disabled={fxSaving}>{t('features.accounts.fx.addOrUpdate')}</Button>
        </form>}
        {fxMsg && <p className={`text-sm ${fxMsg === t('features.accounts.messages.saved') || fxMsg === t('features.accounts.messages.ratesUpdated') ? 'text-green-600' : 'text-red-500'}`}>{fxMsg}</p>}
      </section>
    </div>
  );
}
