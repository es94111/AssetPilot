'use client';

import { useState, useEffect, useCallback, useRef } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { apiGet, apiPost, apiPut, apiDelete, apiPatch } from '@/lib/clientApi';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/Input';
import { Select } from '@/components/ui/Select';
import { Dialog, DialogContent, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { useT } from '@/components/i18n/I18nProvider';
import { localeTag } from '@/lib/i18n/localeTag';
import { RecurringFxRequestGuard, resolveFxRateAfterAccountCurrencyChange, type FxRateRequestToken } from '@/lib/recurringFxRequest';
import { Plus, Trash2, Edit3, Pause, Play, StickyNote } from 'lucide-react';
import {
  KawaiiCalendarSakuraIcon,
  KawaiiCategoryIcon,
  KawaiiEmptyState,
  KawaiiExpenseBerryIcon,
  KawaiiIncomeLeafIcon,
  KawaiiRecurringLoopIcon,
  KawaiiSparkleIcon,
  KawaiiWalletIcon,
} from '@/components/icons/KawaiiIcons';
import { todayInUserTz } from '@/lib/userTime';

const FREQUENCY_VALUES = ['daily', 'weekly', 'monthly', 'yearly'] as const;
const EMPTY_FORM = { type: 'expense', amount: '', currency: 'TWD', fxRate: '', categoryId: '', accountId: '', frequency: 'monthly', startDate: '', note: '', excludeFromStats: false, fxFee: '' };
const DEFAULT_CURRENCIES = ['TWD', 'USD', 'JPY', 'EUR', 'CNY', 'HKD', 'GBP', 'AUD', 'CAD', 'SGD'];

function fmt(n: number | string, locale: string) { return 'NT$ ' + Math.round(Number(n) || 0).toLocaleString(localeTag(locale)); }

// recurring 的 amount 存的是 TWD；外幣需先還原成原幣別金額才能編輯，否則每次儲存都會再次套用匯率換算。
function fmtAmountForEdit(n: number): string {
  if (!Number.isFinite(n)) return '';
  return n % 1 === 0 ? String(n) : n.toFixed(2);
}

export default function RecurringClient(_props: { user?: any } = {}) {
  const { canWrite, timezone } = useActiveLedger();
  const { t, locale } = useT();
  const [recs, setRecs] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [categories, setCategories] = useState<any[]>([]);
  const [accounts, setAccounts] = useState<any[]>([]);
  const [currencyOptions, setCurrencyOptions] = useState<string[]>(DEFAULT_CURRENCIES);
  const [defaultCurrency, setDefaultCurrency] = useState('TWD');
  const [form, setForm] = useState(EMPTY_FORM);
  const [editId, setEditId] = useState<string | null>(null);
  const [dialogOpen, setDialogOpen] = useState(false);
  const [saving, setSaving] = useState(false);
  const [formError, setFormError] = useState('');
  const [deleteId, setDeleteId] = useState<string | null>(null);
  const [fxLoading, setFxLoading] = useState(false);
  const [fxFeeEdited, setFxFeeEdited] = useState(false);
  // 固定收支智慧偵測（issue #252）：僅為提示，使用者按「設為固定收支」才寫入。
  const [suggestions, setSuggestions] = useState<any[]>([]);
  const [suggestionsEnabled, setSuggestionsEnabled] = useState(true);
  const [prefillSignature, setPrefillSignature] = useState<string | null>(null);
  const [prefillCurrency, setPrefillCurrency] = useState<string | null>(null);
  const [prefillFxRate, setPrefillFxRate] = useState<string | null>(null);
  const fxRateRequestGuard = useRef(new RecurringFxRequestGuard());
  const preservedHistoricalCurrencyRef = useRef<string | null>(null);
  const fxRateManuallyEditedRef = useRef(false);

  const closeDialog = useCallback(() => {
    fxRateRequestGuard.current.invalidate();
    setFxLoading(false);
    setDialogOpen(false);
  }, []);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const [data, cats, accts, pinned] = await Promise.all([
        apiGet('/api/recurring').catch(() => []),
        apiGet('/api/categories').catch(() => []),
        apiGet('/api/accounts').catch(() => []),
        apiGet('/api/user/settings/pinned-currencies').catch(() => ({ pinnedCurrencies: ['TWD'] })),
      ]);
      setRecs(data || []);
      setCategories(cats);
      setAccounts(accts);
      const pinnedCurrencies = Array.isArray(pinned?.pinnedCurrencies) ? pinned.pinnedCurrencies : ['TWD'];
      const nextDefaultCurrency = String(pinned?.defaultCurrency || 'TWD').toUpperCase();
      setDefaultCurrency(nextDefaultCurrency);
      const accountCurrencies = (Array.isArray(accts) ? accts : []).map((account: any) => String(account.currency || 'TWD').toUpperCase());
      const mergedCurrencies = Array.from(new Set([nextDefaultCurrency, 'TWD', ...pinnedCurrencies, ...accountCurrencies, ...DEFAULT_CURRENCIES]));
      setCurrencyOptions(mergedCurrencies);
    } catch (_) {}
    setLoading(false);
  }, []);

  // 週期偵測建議：載入清單後另外查詢，失敗（含後端未啟用）時靜默略過，不影響主要功能。
  const loadSuggestions = useCallback(async () => {
    try {
      const data = await apiGet('/api/recurring/suggestions');
      setSuggestionsEnabled(data?.enabled !== false);
      setSuggestions(Array.isArray(data?.suggestions) ? data.suggestions : []);
    } catch (_) {
      setSuggestions([]);
    }
  }, []);

  useEffect(() => { load(); }, [load]);
  useEffect(() => { void loadSuggestions(); }, [loadSuggestions]);

  const fetchFxRate = useCallback(async (request: FxRateRequestToken) => {
    const normalizedCurrency = request.currency;
    if (!normalizedCurrency || normalizedCurrency === 'TWD' || !fxRateRequestGuard.current.isLatest(request)) {
      return;
    }

    setFxLoading(true);
    const applyRate = (rate: unknown) => {
      const rateToTwd = String(rate || '');
      if (!(Number(rateToTwd) > 0)) return;
      setForm((current) => fxRateRequestGuard.current.canApply(request, {
        currentCurrency: current.currency,
        preservedHistoricalCurrency: preservedHistoricalCurrencyRef.current,
        fxRateManuallyEdited: fxRateManuallyEditedRef.current,
      }) ? { ...current, fxRate: rateToTwd } : current);
    };

    try {
      const refresh = await apiPost('/api/exchange-rates/refresh', { currencies: [normalizedCurrency] });
      const matched = Array.isArray(refresh?.rates)
        ? refresh.rates.find((rate: any) => rate.currency === normalizedCurrency)
        : null;
      if (matched?.rateToTwd) applyRate(matched.rateToTwd);
    } catch (_) {
      try {
        const existing = await apiGet('/api/exchange-rates');
        const matched = Array.isArray(existing?.rates)
          ? existing.rates.find((rate: any) => rate.currency === normalizedCurrency)
          : null;
        if (matched?.rateToTwd) applyRate(matched.rateToTwd);
      } catch (_) {
        // Keep manual entry available when auto fetch fails.
      }
    } finally {
      if (fxRateRequestGuard.current.isLatest(request)) setFxLoading(false);
    }
  }, []);

  useEffect(() => {
    if (!dialogOpen || editId) return;
    if (!form.currency || form.currency === 'TWD') {
      fxRateRequestGuard.current.invalidate();
      setFxLoading(false);
      return;
    }
    // A historical suggestion owns its same-currency rate; invalidate any earlier
    // lookup before restoring it so an older response cannot overwrite the prefill.
    if (prefillCurrency && form.currency === prefillCurrency) {
      fxRateRequestGuard.current.invalidate();
      setFxLoading(false);
      if (prefillFxRate && !form.fxRate) {
        setForm((current) => current.currency === prefillCurrency && !current.fxRate
          ? { ...current, fxRate: prefillFxRate }
          : current);
      }
      return;
    }
    const request = fxRateRequestGuard.current.begin(form.currency);
    fxRateManuallyEditedRef.current = false;
    void fetchFxRate(request);
    return () => {
      if (fxRateRequestGuard.current.isLatest(request)) fxRateRequestGuard.current.invalidate();
    };
  }, [dialogOpen, editId, form.currency, fetchFxRate, prefillCurrency, prefillFxRate]);

  async function handleSave(e: React.FormEvent) {
    e.preventDefault();
    if (!form.amount || Number(form.amount) <= 0) { setFormError(t('features.recurring.messages.amountRequired')); return; }
    if (form.currency !== 'TWD' && !(Number(form.fxRate) > 0)) {
      setFormError(t('features.smartAssist.fxRateRequired'));
      return;
    }
    setSaving(true);
    setFormError('');
    const body = {
      type: form.type,
      amount: Number(form.amount),
      currency: form.currency || 'TWD',
      fxRate: Number(form.fxRate) || 1,
      categoryId: form.categoryId || null,
      accountId: form.accountId || null,
      frequency: form.frequency,
      startDate: form.startDate,
      note: form.note,
      excludeFromStats: form.excludeFromStats,
      ...(prefillSignature ? { smartSuggestionSignature: prefillSignature } : {}),
      // Foreign-currency credit cards: only send a manually overridden fee.
      ...(overseasApplies && form.fxFee !== '' ? { fxFee: Math.max(0, Number(form.fxFee) || 0) } : {}),
    };
    try {
      if (editId) { await apiPut(`/api/recurring/${editId}`, body); }
      else { await apiPost('/api/recurring', body); }
      // 由建議卡片建立的配方一旦寫入成功，該組建議即不再提示（使用者已確認）。
      if (prefillSignature) {
        await apiPost('/api/recurring/suggestions/dismiss', { signature: prefillSignature }).catch(() => {});
        setPrefillSignature(null);
      }
      await load();
      await loadSuggestions();
    } catch (e: any) { setFormError(e.message); }
    setSaving(false);
  }

  async function handleDismissSuggestion(signature: string) {
    try {
      await apiPost('/api/recurring/suggestions/dismiss', { signature });
      setSuggestions((current) => current.filter((item) => item.signature !== signature));
    } catch (e: any) { alert(e.message); }
  }

  /** 由建議卡片帶入表單預填值；仍須使用者按「儲存」才會寫入固定收支。 */
  function openCreateFromSuggestion(suggestion: any) {
    const currency = String(suggestion.currency || 'TWD').toUpperCase();
    fxRateRequestGuard.current.invalidate();
    preservedHistoricalCurrencyRef.current = currency;
    fxRateManuallyEditedRef.current = false;
    setFxLoading(false);
    setForm({
      ...EMPTY_FORM,
      type: suggestion.type,
      // suggestion.amount 是 TWD 金額；新增表單收的是原幣金額，故用最近一筆交易的
      // original_amount / currency / fx_rate 預填，避免外幣交易被再乘一次匯率。
      amount: String(suggestion.suggestedAmount ?? suggestion.amount),
      currency,
      fxRate: String(suggestion.fxRate || 1),
      categoryId: suggestion.categoryId || '',
      accountId: suggestion.accountId || '',
      frequency: suggestion.frequency,
      startDate: suggestion.suggestedStartDate || todayInUserTz(timezone),
      note: suggestion.sampleNote || '',
    });
    setEditId(null);
    setFxFeeEdited(false);
    setPrefillCurrency(currency);
    setPrefillFxRate(String(suggestion.fxRate || 1));
    setPrefillSignature(suggestion.signature || null);
    setFormError('');
    setDialogOpen(true);
  }

  async function handleDelete() {
    if (!deleteId) return;
    try { await apiDelete(`/api/recurring/${deleteId}`); setDeleteId(null); await load(); } catch (e: any) { alert(e.message); }
  }

  async function handleToggle(id: string) {
    try { await apiPatch(`/api/recurring/${id}/toggle`); await load(); } catch (e: any) { alert(e.message); }
  }

  function openCreate() {
    const preferredAccount = accounts.find((account: any) => String(account.currency || 'TWD').toUpperCase() === defaultCurrency) || accounts[0];
    const defaultAccountId = preferredAccount?.id || '';
    const nextCurrency = String(preferredAccount?.currency || defaultCurrency || 'TWD').toUpperCase();
    fxRateRequestGuard.current.invalidate();
    preservedHistoricalCurrencyRef.current = null;
    fxRateManuallyEditedRef.current = false;
    setForm({ ...EMPTY_FORM, startDate: todayInUserTz(timezone), accountId: defaultAccountId, currency: nextCurrency, fxRate: '' });
    setEditId(null);
    setPrefillSignature(null);
    setPrefillCurrency(null);
    setPrefillFxRate(null);
    setFxFeeEdited(false);
    setFormError('');
    setDialogOpen(true);
  }

  function openEdit(rec: any) {
    const currency = String(rec.currency || 'TWD').toUpperCase();
    fxRateRequestGuard.current.invalidate();
    preservedHistoricalCurrencyRef.current = null;
    fxRateManuallyEditedRef.current = false;
    const rate = Number(rec.fxRate || rec.fx_rate) || 1;
    const shownAmount = (currency === 'TWD' || !(rate > 0)) ? Number(rec.amount) || 0 : (Number(rec.amount) || 0) / rate;
    setForm({
      ...rec,
      categoryId: rec.category_id || rec.categoryId,
      accountId: rec.account_id || rec.accountId,
      startDate: rec.startDate || rec.start_date,
      currency,
      amount: fmtAmountForEdit(shownAmount),
      fxRate: String(rec.fxRate || rec.fx_rate || 1),
      excludeFromStats: !!rec.excludeFromStats,
      fxFee: Number(rec.fxFee) > 0 ? String(Math.round(Number(rec.fxFee))) : '',
    });
    setEditId(rec.id);
    setPrefillSignature(null);
    setPrefillCurrency(null);
    setPrefillFxRate(null);
    setFxFeeEdited(Number(rec.fxFee) > 0);
    setFormError('');
    setDialogOpen(true);
  }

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

  useEffect(() => {
    if (!dialogOpen) return;
    if (!overseasApplies) {
      setForm((current) => current.fxFee === '' ? current : { ...current, fxFee: '' });
      return;
    }
    if (fxFeeEdited) return;
    const next = autoFxFee > 0 ? String(autoFxFee) : '';
    setForm((current) => current.fxFee === next ? current : { ...current, fxFee: next });
  }, [dialogOpen, overseasApplies, autoFxFee, fxFeeEdited]);
  const frequencyOptions = FREQUENCY_VALUES.map(value => ({ label: t(`features.recurring.frequencyLabels.${value}`), value }));

  return (
    <div className="space-y-6">
      <div className="flex items-center gap-3">
        <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl bg-[var(--primary-light-bg)] text-[var(--primary)] shadow-sm">
          <KawaiiRecurringLoopIcon size={24} aria-hidden="true" />
        </span>
        <h2 className="text-2xl font-bold tracking-tight text-[var(--text)]">{t('features.recurring.title')}</h2>
      </div>

      {canWrite && <Button onClick={openCreate}><Plus size={16} className="mr-2" /> {t('features.recurring.add')}</Button>}

      <Dialog open={canWrite && dialogOpen} onOpenChange={(open) => {
        if (!open) closeDialog();
        else setDialogOpen(true);
      }}>
        <DialogContent>
          <DialogHeader><DialogTitle>{editId ? t('features.recurring.edit') : t('features.recurring.create')}</DialogTitle></DialogHeader>
          <form onSubmit={handleSave} className="space-y-4">
            <Select label={t('features.common.type')} options={[{label: t('features.common.expense'), value: 'expense'}, {label: t('features.common.income'), value: 'income'}]} value={form.type} onChange={e => setForm(f => ({ ...f, type: e.target.value }))} />
            <Input label={t('features.recurring.amountLabel')} type="number" step="any" min="0" value={form.amount} onChange={e => setForm(f => ({ ...f, amount: e.target.value }))} />
            <Select label={t('features.common.currency')} options={currencyOptions.map(currency => ({ label: currency, value: currency }))} value={form.currency} onChange={e => {
              const currency = e.target.value.toUpperCase();
              const currencyChanged = currency !== form.currency;
              if (currencyChanged) {
                fxRateRequestGuard.current.invalidate();
                fxRateManuallyEditedRef.current = false;
                setFxLoading(false);
              }
              const fxRate = resolveFxRateAfterAccountCurrencyChange({
                currentRate: form.fxRate,
                currentCurrency: form.currency,
                nextCurrency: currency,
                preservedHistoricalCurrency: prefillCurrency,
                historicalRate: prefillFxRate,
              });
              setForm(f => ({ ...f, currency, fxRate }));
            }} />
            {form.currency !== 'TWD' && (
              <div className="space-y-1">
                <Input label={t('features.common.exchangeRate')} type="number" step="0.0001" value={form.fxRate} onChange={e => {
                  fxRateRequestGuard.current.invalidate();
                  fxRateManuallyEditedRef.current = true;
                  setFxLoading(false);
                  setForm(f => ({ ...f, fxRate: e.target.value }));
                }} />
                {fxLoading && <p className="text-xs text-slate-500">{t('features.recurring.latestRateLoading')}</p>}
              </div>
            )}
            {overseasApplies && (
              <div className="space-y-1">
                <label className="text-sm font-medium text-slate-700">{t('features.recurring.fxFeeLabel')}</label>
                <div className="flex items-center gap-2">
                  <input
                    type="number" min="0" step="1" placeholder={t('features.recurring.fxFeePlaceholder')}
                    className="w-full px-3 py-2 border border-slate-300 rounded-md text-sm focus:outline-none focus:ring-2 focus:ring-primary"
                    value={form.fxFee}
                    onChange={e => { setFxFeeEdited(true); setForm(f => ({ ...f, fxFee: e.target.value })); }}
                  />
                  <button
                    type="button"
                    className="shrink-0 rounded-md border border-slate-300 px-3 py-2 text-sm font-medium text-slate-600 hover:bg-slate-100"
                    onClick={() => { setFxFeeEdited(false); setForm(f => ({ ...f, fxFee: autoFxFee > 0 ? String(autoFxFee) : '' })); }}
                  >
                    {t('features.common.autoCalculate')}
                  </button>
                </div>
                <p className="text-xs text-slate-500">{t('features.recurring.fxFeeHint', {
                  rate: overseasFeeRate,
                  suggestion: autoFxFee > 0 ? t('features.recurring.fxFeeSuggestion', { amount: autoFxFee.toLocaleString(localeTag(locale)) }) : '',
                })}</p>
              </div>
            )}
            <Select label={t('features.recurring.category')} options={[{label: t('features.common.uncategorized'), value: ''}, ...categories.map(c => ({ label: c.name, value: c.id }))]} value={form.categoryId} onChange={e => setForm(f => ({ ...f, categoryId: e.target.value }))} />
            <Select label={t('features.common.account')} options={[{label: t('features.common.unspecified'), value: ''}, ...accounts.map(a => ({ label: a.name, value: a.id }))]} value={form.accountId} onChange={e => {
              const acct = accounts.find((account: any) => account.id === e.target.value);
              const nextCurrency = String(acct?.currency || 'TWD').toUpperCase();
              const currencyChanged = nextCurrency !== form.currency;
              if (currencyChanged) {
                fxRateRequestGuard.current.invalidate();
                fxRateManuallyEditedRef.current = false;
                setFxLoading(false);
              }
              const fxRate = resolveFxRateAfterAccountCurrencyChange({
                currentRate: form.fxRate,
                currentCurrency: form.currency,
                nextCurrency,
                preservedHistoricalCurrency: prefillCurrency,
                historicalRate: prefillFxRate,
              });
              setForm(f => ({ ...f, accountId: e.target.value, currency: nextCurrency, fxRate }));
            }} />
            <Select label={t('features.recurring.frequency')} options={frequencyOptions} value={form.frequency} onChange={e => setForm(f => ({ ...f, frequency: e.target.value }))} />
            <Input label={t('features.recurring.startDate')} type="date" value={form.startDate} onChange={e => setForm(f => ({ ...f, startDate: e.target.value }))} />
            <Input label={t('features.common.note')} value={form.note} onChange={e => setForm(f => ({ ...f, note: e.target.value }))} />
            <label className="flex items-center gap-2 text-sm text-slate-700 cursor-pointer">
              <input type="checkbox" className="w-4 h-4" checked={form.excludeFromStats} onChange={e => setForm(f => ({ ...f, excludeFromStats: e.target.checked }))} />
              {t('features.common.excludeFromStats')}
            </label>
            {formError && <p className="text-red-500 text-sm">{formError}</p>}
            <div className="flex gap-2">
              <Button type="button" variant="outline" onClick={closeDialog}>{t('common.cancel')}</Button>
              <Button type="submit" disabled={saving || fxLoading}>{saving ? t('common.saving') : t('common.save')}</Button>
            </div>
          </form>
        </DialogContent>
      </Dialog>

      {canWrite && !suggestionsEnabled && (
        <p className="text-xs text-slate-500">{t('features.smartAssist.disabledNotice')}</p>
      )}

      {canWrite && suggestionsEnabled && suggestions.length > 0 && (
        <section className="kawaii-stitch p-4">
          <h3 className="flex items-center gap-2 text-base font-semibold text-[var(--text)]">
            <KawaiiSparkleIcon size={18} className="text-[var(--primary)]" aria-hidden="true" />
            {t('features.smartAssist.recurringTitle')}
          </h3>
          <p className="mt-1 text-xs leading-snug text-[var(--text-secondary)]">{t('features.smartAssist.recurringHint')}</p>
          <ul className="mt-3 space-y-2">
            {suggestions.map((suggestion) => (
              <li key={suggestion.signature} className="flex flex-col gap-2 rounded-xl border border-[var(--border)] bg-[var(--surface)] p-3 sm:flex-row sm:items-center sm:justify-between">
                <div className="min-w-0 text-sm text-[var(--text)]">
                  <p className="font-semibold tabular-nums">
                    {suggestion.type === 'income' ? t('features.common.income') : t('features.common.expense')}
                    {' · '}{fmt(suggestion.amount, locale)}
                    {' · '}{t(`features.recurring.frequencyLabels.${suggestion.frequency}`)}
                  </p>
                  <p className="text-xs text-[var(--text-secondary)]">
                    {t('features.smartAssist.recurringDetail', {
                      category: suggestion.categoryName || t('features.common.uncategorized'),
                      account: suggestion.accountName || t('features.common.unspecified'),
                      count: suggestion.occurrences,
                      lastDate: suggestion.lastDate,
                    })}
                  </p>
                  <p className="text-xs text-[var(--text-muted)] tabular-nums">
                    {t('features.smartAssist.confidenceLabel', { percent: Math.round(Number(suggestion.confidence) * 100) })}
                  </p>
                </div>
                <div className="flex shrink-0 gap-2">
                  <Button variant="outline" className="min-h-9" onClick={() => handleDismissSuggestion(suggestion.signature)}>
                    {t('features.smartAssist.dismiss')}
                  </Button>
                  <Button className="min-h-9" onClick={() => openCreateFromSuggestion(suggestion)}>
                    {t('features.smartAssist.createRecurring')}
                  </Button>
                </div>
              </li>
            ))}
          </ul>
        </section>
      )}

      {loading ? (
        <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4" aria-busy="true">
          {Array.from({ length: 6 }).map((_, i) => <div key={i} className="ui-skeleton h-36 rounded-xl" />)}
        </div>
      ) : recs.length === 0 ? (
        <div className="empty-state kawaii-stitch">
          <KawaiiEmptyState variant="cat" size={108} aria-hidden="true" />
          <p className="empty-state-title">{t('common.noData')}</p>
          <p className="empty-state-hint">{t('nav.recurring')}</p>
        </div>
      ) : (
        <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-4">
          {recs.map(r => {
            const catName = categories.find(c => c.id === (r.category_id || r.categoryId))?.name || t('features.common.uncategorized');
            const acctName = accounts.find(a => a.id === (r.account_id || r.accountId))?.name || t('features.common.unspecified');
            const isIncome = r.type === 'income';
            return (
              <div key={r.id} className={`kawaii-sticker p-4 ${!r.isActive ? 'opacity-70' : ''}`}>
                <div className="flex justify-between items-start mb-2">
                  <span className={`inline-flex items-center gap-1 rounded-full px-2.5 py-0.5 text-xs font-semibold ${isIncome ? 'bg-[var(--income-bg)] text-[var(--income)]' : 'bg-[var(--expense-bg)] text-[var(--expense)]'}`}>
                    {isIncome ? <KawaiiIncomeLeafIcon size={12} aria-hidden="true" /> : <KawaiiExpenseBerryIcon size={12} aria-hidden="true" />}
                    {isIncome ? t('features.common.income') : t('features.common.expense')}
                  </span>
                  {canWrite && <div className="flex gap-1">
                    <Button variant="ghost" size="icon" onClick={() => handleToggle(r.id)}>{r.isActive ? <Pause size={16} /> : <Play size={16} />}</Button>
                    <Button variant="ghost" size="icon" onClick={() => openEdit(r)}><Edit3 size={16} /></Button>
                    <Button variant="ghost" size="icon" className="text-[var(--danger)]" onClick={() => setDeleteId(r.id)}><Trash2 size={16} /></Button>
                  </div>}
                </div>
                <h3 className="font-bold text-lg tabular-nums text-[var(--text)]">{fmt(r.amount, locale)} <span className="text-sm font-medium text-[var(--text-secondary)]">({t(`features.recurring.frequencyLabels.${r.frequency}`)})</span></h3>
                <div className="text-sm text-[var(--text-secondary)] mt-2.5 space-y-1.5">
                  <p className="flex items-center gap-1.5">
                    <KawaiiCategoryIcon category={catName} type={r.type} size={15} className="shrink-0" aria-hidden="true" />
                    <span>{t('features.recurring.categoryLine', { name: catName })}</span>
                  </p>
                  <p className="flex items-center gap-1.5">
                    <KawaiiWalletIcon size={15} className="shrink-0" aria-hidden="true" />
                    <span>{t('features.recurring.accountLine', { name: acctName })}</span>
                  </p>
                  <p className="flex items-center gap-1.5 tabular-nums">
                    <KawaiiCalendarSakuraIcon size={15} className="shrink-0" aria-hidden="true" />
                    <span>{t('features.recurring.nextRun', { date: r.nextDate || t('features.common.notRecorded') })}</span>
                  </p>
                  {Number(r.fxFee) > 0 && <p className="tabular-nums">{t('features.recurring.fxFeeLine', { amount: Math.round(Number(r.fxFee)).toLocaleString(localeTag(locale)) })}</p>}
                  {r.excludeFromStats && <span className="inline-block text-xs text-[var(--text-muted)] bg-[var(--surface-subtle)] px-2 py-0.5 rounded-full">{t('features.common.excludeFromStats')}</span>}
                </div>
                {r.note && <p className="text-xs text-[var(--text-muted)] mt-3 italic flex items-center gap-1"><StickyNote size={12}/> {r.note}</p>}
              </div>
            );
          })}
        </div>
      )}

      {canWrite && deleteId && (
        <div className="fixed inset-0 bg-black/50 flex items-center justify-center z-50">
          <div className="rounded-2xl border border-[var(--border)] bg-[var(--surface)] p-6 text-[var(--text)] shadow-xl">
            <h3 className="text-lg font-semibold mb-4">{t('common.confirmDelete')}</h3>
            <p className="mb-4">{t('features.recurring.deleteMessage')}</p>
            <div className="flex justify-end gap-2">
              <Button variant="outline" onClick={() => setDeleteId(null)}>{t('common.cancel')}</Button>
              <Button variant="destructive" onClick={handleDelete}>{t('common.confirm')}</Button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
