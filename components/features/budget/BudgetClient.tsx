'use client';

import { useState, useEffect, useCallback, useRef, useSyncExternalStore } from 'react';
import { useActiveLedger } from '@/components/features/ledgers/LedgerSwitcher';
import { apiGet, apiPost, apiPut, apiDelete } from '@/lib/clientApi';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/Input';
import { Select } from '@/components/ui/Select';
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogTrigger } from '@/components/ui/dialog';
import { useT } from '@/components/i18n/I18nProvider';
import { localeTag } from '@/lib/i18n/localeTag';
import { Trash2, Edit3, ChevronLeft, ChevronRight } from 'lucide-react';
import {
  KawaiiBellIcon,
  KawaiiBudgetJarIcon,
  KawaiiCalendarSakuraIcon,
  KawaiiCategoryIcon,
  KawaiiEmptyState,
  KawaiiExpenseBerryIcon,
  KawaiiGoalStarIcon,
  KawaiiPlusHeartIcon,
  KawaiiSparkleIcon,
} from '@/components/icons/KawaiiIcons';
import { budgetProgress, budgetTotals, isTotalBudget } from '@/lib/budgetTotals';
import { monthInUserTz } from '@/lib/userTime';

const EMPTY_FORM = { categoryId: '', amount: '', period: 'monthly' };

function fmt(n: number | string, locale: string) { return 'NT$ ' + Math.round(Number(n) || 0).toLocaleString(localeTag(locale)); }
function formatMonthLabel(month: string, locale: string, t: (path: string, vars?: Record<string, string | number>) => string) {
  const [year, monthNumber] = month.split('-').map(Number);
  if (locale !== 'zh-TW' && locale !== 'zh-CN') {
    return new Date(year, monthNumber - 1, 1).toLocaleDateString(localeTag(locale), { year: 'numeric', month: 'long' });
  }
  return t('features.budget.monthLabel', { year, month: monthNumber });
}

// 長條與下方的標籤用同一組顏色。
const STATUS_TONE = {
  ok: { color: 'var(--income)', background: 'var(--income-bg)', icon: KawaiiGoalStarIcon },
  near: { color: 'var(--net)', background: 'var(--net-bg)', icon: KawaiiBellIcon },
  over: { color: 'var(--expense)', background: 'var(--expense-bg)', icon: KawaiiExpenseBerryIcon },
};

const subscribeNothing = () => () => {};

export default function BudgetClient(_props: { user?: any } = {}) {
  const { t, locale } = useT();
  const { canWrite, timezone } = useActiveLedger();
  const [budgets, setBudgets] = useState<any[]>([]);
  const [pickedMonth, setMonth] = useState(''); // 空字串是這個月
  const month = pickedMonth || monthInUserTz(timezone);
  const isBrowser = useSyncExternalStore(subscribeNothing, () => true, () => false);
  const [loading, setLoading] = useState(true);
  const [categories, setCategories] = useState<any[]>([]);
  const [form, setForm] = useState(EMPTY_FORM);
  const [editId, setEditId] = useState<string | null>(null);
  const [formOpen, setFormOpen] = useState(false);
  const [saving, setSaving] = useState(false);
  const [formError, setFormError] = useState('');
  const [deleteId, setDeleteId] = useState<string | null>(null);

  const latestLoad = useRef(0);
  const load = useCallback(async () => {
    const id = ++latestLoad.current;
    setLoading(true);
    let rows: any[] | null = null;
    try {
      const data = await apiGet(`/api/budgets?yearMonth=${encodeURIComponent(month)}`);
      rows = data.budgets || data || [];
    } catch (_) {}
    if (id !== latestLoad.current) return; // 已經換月份，晚回來的不能蓋掉
    if (rows) setBudgets(rows);
    setLoading(false);
  }, [month]);

  const loadCats = useCallback(async () => {
    try { const data = await apiGet('/api/categories'); setCategories(data.filter((c: any) => c.type === 'expense')); } catch (_) {}
  }, []);

  useEffect(() => { loadCats(); }, [loadCats]);
  useEffect(() => { load(); }, [load]);

  function prepareForm(budget?: any) {
    setForm(budget ? { categoryId: budget.category_id || budget.categoryId || '', amount: budget.amount, period: budget.period } : EMPTY_FORM);
    setEditId(budget?.id ?? null);
    setFormError('');
    setMonth(month); // 填寫時跨過月底午夜，仍存到開啟時的月份
  }

  async function handleSave(e: React.FormEvent) {
    e.preventDefault();
    if (!form.amount || Number(form.amount) <= 0) { setFormError(t('features.budget.messages.amountRequired')); return; }
    setSaving(true);
    setFormError('');
    try {
      const body = { categoryId: form.categoryId || null, amount: Number(form.amount), period: form.period, yearMonth: month };
      if (editId) { await apiPut(`/api/budgets/${editId}`, body); }
      else { await apiPost('/api/budgets', body); }
      setFormOpen(false);
      await load();
    } catch (e: any) { setFormError(e.message); }
    setSaving(false);
  }

  async function handleDelete() {
    if (!deleteId) return;
    try { await apiDelete(`/api/budgets/${deleteId}`); setDeleteId(null); await load(); } catch (e: any) { alert(e.message); }
  }

  const changeMonth = (delta: number) => {
    const [y, m] = month.split('-').map(Number);
    const d = new Date(y, m - 1 + delta, 1);
    setMonth(`${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`);
  };

  const { amount: totalBudget, used: totalSpent } = budgetTotals(budgets, categories);

  const content = (
    <div className="space-y-6">
      <div className="flex items-center gap-3">
        <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--primary-light-bg)' }} aria-hidden="true">
          <KawaiiBudgetJarIcon size={22} />
        </span>
        <h2 className="text-2xl font-bold text-[var(--text)]">{t('features.budget.title')}</h2>
      </div>
      <div className="flex items-center gap-3 justify-center">
        {/* 純圖示按鈕需要 aria-label 才有可讀名稱（issue #264 無障礙檢測抓到的
            critical 違規：button-name）。沿用儀表板月份切換已有的翻譯字串。 */}
        <Button variant="outline" size="icon" className="rounded-2xl" aria-label={t('dashboard.filters.previousMonth')} onClick={() => changeMonth(-1)}><ChevronLeft /></Button>
        <span className="inline-flex min-h-10 items-center gap-2 rounded-2xl border border-[var(--border)] bg-[var(--surface)] px-4 font-semibold text-[var(--text)] tabular-nums">
          <KawaiiCalendarSakuraIcon size={17} aria-hidden="true" />
          {/* 靜態頁在建置時就產生，那時的月份不能留在畫面上。 */}
          <span>{isBrowser ? formatMonthLabel(month, locale, t) : ' '}</span>
        </span>
        <Button variant="outline" size="icon" className="rounded-2xl" aria-label={t('dashboard.filters.nextMonth')} onClick={() => changeMonth(1)}><ChevronRight /></Button>
      </div>

      {budgets.length > 0 && (
        <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
          <div className="flex items-center gap-4 p-5 bg-[var(--surface)] border border-[var(--border)] rounded-2xl shadow-xs">
            <span className="flex h-12 w-12 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--primary-light-bg)' }} aria-hidden="true">
              <KawaiiBudgetJarIcon size={25} />
            </span>
            <div>
              <p className="text-sm text-[var(--text-secondary)]">{t('features.budget.totalBudget')}</p>
              <p className="text-2xl font-bold tabular-nums text-[var(--primary)]">{fmt(totalBudget, locale)}</p>
            </div>
          </div>
          <div className="flex items-center gap-4 p-5 bg-[var(--surface)] border border-[var(--border)] rounded-2xl shadow-xs">
            <span className="flex h-12 w-12 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--expense-bg)' }} aria-hidden="true">
              <KawaiiExpenseBerryIcon size={25} />
            </span>
            <div>
              <p className="text-sm text-[var(--text-secondary)]">{t('features.budget.spent')}</p>
              <p className="text-2xl font-bold tabular-nums text-[var(--expense)]">{fmt(totalSpent, locale)}</p>
            </div>
          </div>
        </div>
      )}

      {canWrite && <DialogTrigger asChild>
        <Button className="gap-2 rounded-2xl" onClick={() => prepareForm()}><KawaiiPlusHeartIcon size={17} aria-hidden="true" /> {t('features.budget.addBudget')}</Button>
      </DialogTrigger>}
        <DialogContent closeLabel={t('common.close')}>
          <DialogHeader>
            <DialogTitle className="flex items-center gap-2">
              <KawaiiBudgetJarIcon size={20} aria-hidden="true" />
              <span>{editId ? t('features.budget.editBudget') : t('features.budget.newBudget')}</span>
            </DialogTitle>
          </DialogHeader>
          <form onSubmit={handleSave} className="space-y-4">
            <Select label={t('features.budget.categoryLabel')} options={[
              { label: t('features.budget.totalBudgetOption'), value: '' },
              ...categories
                .filter((c: any) => !c.parent_id || c.parent_id === '')
                .flatMap((p: any) => [
                  { label: p.name, value: p.id },
                  ...categories
                    .filter((c: any) => c.parent_id === p.id)
                    .map((c: any) => ({ label: `　${c.name}`, value: c.id })),
                ]),
            ]} value={form.categoryId} onChange={e => setForm(f => ({ ...f, categoryId: e.target.value }))} />
            <Input label={t('features.budget.amountLabel')} type="number" value={form.amount} onChange={e => setForm(f => ({ ...f, amount: e.target.value }))} />
            {formError && <p className="text-red-500 text-sm">{formError}</p>}
            <Button type="submit" disabled={saving}>{saving ? t('common.saving') : t('common.save')}</Button>
          </form>
        </DialogContent>

      {loading ? (
        <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4" aria-busy="true">
          {Array.from({ length: 6 }).map((_, i) => <div key={i} className="ui-skeleton h-36 rounded-2xl" />)}
        </div>
      ) : budgets.length === 0 ? (
        <div className="empty-state rounded-2xl border border-dashed" style={{ borderColor: 'var(--border-strong)', background: 'var(--surface)' }}>
          <KawaiiEmptyState variant="bento" size={108} aria-hidden="true" />
          <p className="empty-state-title">{t('common.noData')}</p>
          {canWrite && <p className="empty-state-hint">{t('features.budget.totalBudget')}：{t('features.budget.addBudget')}</p>}
        </div>
      ) : (
        <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-4">
          {budgets.map(b => {
            const { percent, bar, status } = budgetProgress(b.used, b.amount);
            const overBudget = status === 'over';
            const tone = STATUS_TONE[status];
            const catName = !isTotalBudget(b) ? (categories.find(c => c.id === (b.category_id || b.categoryId))?.name || t('features.common.notRecorded')) : t('features.budget.totalBudgetName');
            return (
              <div key={b.id} className="p-4 bg-[var(--surface)] border border-[var(--border)] rounded-2xl shadow-xs space-y-3">
                <div className="flex justify-between items-start gap-2">
                  <div className="flex items-center gap-2.5 min-w-0">
                    <span
                      className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl"
                      style={{ background: overBudget ? 'var(--expense-bg)' : 'var(--primary-light-bg)' }}
                      aria-hidden="true"
                    >
                      {isTotalBudget(b)
                        ? <KawaiiBudgetJarIcon size={19} />
                        : <KawaiiCategoryIcon category={catName} type="expense" size={19} />}
                    </span>
                    <h3 className="font-semibold truncate text-[var(--text)]">{catName}</h3>
                  </div>
                  {canWrite && <div className="flex gap-1 shrink-0">
                    <DialogTrigger asChild>
                      <Button variant="ghost" size="icon" aria-label={t('features.budget.editBudget')} onClick={() => prepareForm(b)}><Edit3 size={16} /></Button>
                    </DialogTrigger>
                    <Button variant="ghost" size="icon" aria-label={t('common.delete')} className="text-red-500" onClick={() => setDeleteId(b.id)}><Trash2 size={16} /></Button>
                  </div>}
                </div>
                <div className={`text-lg font-bold tabular-nums ${overBudget ? 'text-[var(--expense)]' : 'text-[var(--text)]'}`}>{fmt(b.used, locale)} / {fmt(b.amount, locale)}</div>
                <div className="w-full rounded-full h-3 overflow-hidden" style={{ background: 'var(--surface-hover)' }}>
                  <div className="h-3 rounded-full transition-colors" style={{ width: `${bar}%`, background: tone.color }}></div>
                </div>
                <div className="flex items-center justify-between gap-2 text-xs">
                  <span className="inline-flex items-center gap-1.5 rounded-full px-2.5 py-1 font-semibold tabular-nums" style={{ background: tone.background, color: tone.color }}>
                    <tone.icon size={13} aria-hidden="true" />
                    <span>{percent}% {overBudget ? t('features.budget.overBudget') : ''}</span>
                  </span>
                  <KawaiiSparkleIcon size={15} style={{ color: overBudget ? 'var(--expense)' : 'var(--primary)' }} aria-hidden="true" />
                </div>
              </div>
            );
          })}
        </div>
      )}

      {canWrite && deleteId && (
        <div className="fixed inset-0 bg-black/50 flex items-center justify-center z-50">
          <div className="bg-white p-6 rounded-lg shadow-xl dark:bg-slate-900 dark:text-slate-100">
            <h3 className="text-lg font-semibold mb-4">{t('common.confirmDelete')}</h3>
            <p className="mb-4">{t('features.budget.deleteMessage')}</p>
            <div className="flex justify-end gap-2">
              <Button variant="outline" onClick={() => setDeleteId(null)}>{t('common.cancel')}</Button>
              <Button variant="destructive" onClick={handleDelete}>{t('common.confirm')}</Button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
  return <Dialog open={canWrite && formOpen} onOpenChange={setFormOpen}>{content}</Dialog>;
}
