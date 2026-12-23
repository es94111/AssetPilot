"use client";

import { useState, useEffect, useCallback } from "react";
import { usePathname, useRouter, useSearchParams } from "next/navigation";
import { apiGet, apiPost, apiPut, apiDelete } from "@/lib/clientApi";
import StocksTabNav from "./StocksTabNav";
import Disclosure from "@/components/ui/Disclosure";
import { useActiveLedger } from "@/components/features/ledgers/LedgerSwitcher";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/Input";
import { Select } from "@/components/ui/Select";
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from "@/components/ui/table";
import { useT } from "@/components/i18n/I18nProvider";
import { localeTag } from "@/lib/i18n/localeTag";
import { Plus, Trash2, Edit3, RefreshCw } from "lucide-react";
import {
  KawaiiDividendCoinIcon,
  KawaiiEmptyState,
  KawaiiSparkleIcon,
} from "@/components/icons/KawaiiIcons";

function fmtCurrency(n: number | string, currency: string, locale: string) {
  const code = String(currency || "TWD").toUpperCase();
  const digits = code === "TWD" ? 0 : 2;
  return `${code === "TWD" ? "NT$" : "$"} ${(Number(n) || 0).toLocaleString(localeTag(locale), { minimumFractionDigits: digits, maximumFractionDigits: digits })}`;
}

const SYNC_ISSUES_SHOWN = 5; // 超過時先收合
const EMPTY_FORM = {
  stockId: "",
  date: "",
  cashDividend: "",
  stockDividendShares: "",
  reinvest: false,
  reinvestShares: "",
  reinvestPrice: "",
  accountId: "",
  note: "",
};
const PAGE_SIZE_OPTIONS = [10, 20, 50, 100, 200];

type QueryParams = { get(name: string): string | null };

function readPageParam(searchParams: QueryParams) {
  return Math.max(1, Number(searchParams.get("page")) || 1);
}

function readPageSizeParam(searchParams: QueryParams) {
  const value = Number(searchParams.get("pageSize")) || 20;
  return PAGE_SIZE_OPTIONS.includes(value) ? value : 20;
}

export default function DividendsClient(_props: { user?: any } = {}) {
  const { canWrite } = useActiveLedger();
  const { t, locale } = useT();
  const router = useRouter();
  const pathname = usePathname();
  const searchParams = useSearchParams();
  const currentQuery = searchParams.toString();
  const [divs, setDivs] = useState<any[]>([]);
  const [total, setTotal] = useState(0);
  const [page, setPage] = useState(() => readPageParam(searchParams));
  const [pageSize, setPageSize] = useState(() =>
    readPageSizeParam(searchParams),
  );
  const [stocks, setStocks] = useState<any[]>([]);
  // 新增表單會預選第一檔股票，清單到齊之前先不能開啟。
  const [metaLoading, setMetaLoading] = useState(true);
  const [accounts, setAccounts] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [filterStockId, setFilterStockId] = useState(
    () => searchParams.get("stockId") || "",
  );
  const [filterDateFrom, setFilterDateFrom] = useState(
    () => searchParams.get("dateFrom") || "",
  );
  const [filterDateTo, setFilterDateTo] = useState(
    () => searchParams.get("dateTo") || "",
  );
  const [form, setForm] = useState(EMPTY_FORM);
  const [editId, setEditId] = useState<string | null>(null);
  const [dialogOpen, setDialogOpen] = useState(false);
  const [saving, setSaving] = useState(false);
  const [formError, setFormError] = useState("");
  const [deleteId, setDeleteId] = useState<string | null>(null);
  const [syncModal, setSyncModal] = useState(false);
  const [syncing, setSyncing] = useState(false);
  const [syncResult, setSyncResult] = useState<{
    synced: number;
    skipped: number;
    needsReview: number;
    errors: string[];
  } | null>(null);
  const [showAllIssues, setShowAllIssues] = useState(false);

  const load = useCallback(
    async (p = page) => {
      setLoading(true);
      try {
        const params = new URLSearchParams({
          page: String(p),
          pageSize: String(pageSize),
        });
        if (filterStockId) params.set("stockId", filterStockId);
        if (filterDateFrom) params.set("dateFrom", filterDateFrom);
        if (filterDateTo) params.set("dateTo", filterDateTo);
        const result = await apiGet(`/api/stock-dividends?${params}`);
        setDivs(result.data || result.dividends || []);
        setTotal(result.total || 0);
      } catch (error) {
        if (process.env.NODE_ENV === "development")
          console.warn("[stock-dividends] load failed", error);
      }
      setLoading(false);
    },
    [page, pageSize, filterStockId, filterDateFrom, filterDateTo],
  );

  const loadMeta = useCallback(async () => {
    const [stockResp, acctResp] = await Promise.all([
      apiGet("/api/stocks").catch(() => []),
      apiGet("/api/accounts").catch(() => []),
    ]);
    setStocks(Array.isArray(stockResp) ? stockResp : stockResp?.stocks || []);
    setAccounts(Array.isArray(acctResp) ? acctResp : []);
    setMetaLoading(false);
  }, []);

  useEffect(() => {
    loadMeta();
  }, [loadMeta]);
  useEffect(() => {
    load(page);
  }, [page, load]);

  useEffect(() => {
    const nextPage = readPageParam(searchParams);
    const nextPageSize = readPageSizeParam(searchParams);
    const nextStockId = searchParams.get("stockId") || "";
    const nextDateFrom = searchParams.get("dateFrom") || "";
    const nextDateTo = searchParams.get("dateTo") || "";
    if (nextPage !== page) setPage(nextPage);
    if (nextPageSize !== pageSize) setPageSize(nextPageSize);
    if (nextStockId !== filterStockId) setFilterStockId(nextStockId);
    if (nextDateFrom !== filterDateFrom) setFilterDateFrom(nextDateFrom);
    if (nextDateTo !== filterDateTo) setFilterDateTo(nextDateTo);
  }, [currentQuery]);

  useEffect(() => {
    const params = new URLSearchParams();
    params.set("page", String(page));
    params.set("pageSize", String(pageSize));
    if (filterStockId) params.set("stockId", filterStockId);
    if (filterDateFrom) params.set("dateFrom", filterDateFrom);
    if (filterDateTo) params.set("dateTo", filterDateTo);
    const nextQuery = params.toString();
    if (nextQuery !== currentQuery) {
      router.replace(`${pathname}?${nextQuery}`, { scroll: false });
    }
  }, [
    currentQuery,
    filterStockId,
    filterDateFrom,
    filterDateTo,
    page,
    pageSize,
    pathname,
    router,
  ]);

  function updateFilter(setter: (value: string) => void, value: string) {
    setPage(1);
    setter(value);
  }

  async function handleSave(e: React.FormEvent) {
    e.preventDefault();
    if (!form.stockId) {
      setFormError(t("features.stocks.dividends.messages.stockRequired"));
      return;
    }
    if (!form.cashDividend && !form.stockDividendShares) {
      setFormError(t("features.stocks.dividends.messages.dividendRequired"));
      return;
    }
    setSaving(true);
    setFormError("");
    const body = {
      stockId: form.stockId,
      date: form.date,
      cashDividend: Number(form.cashDividend) || 0,
      stockDividendShares: Number(form.stockDividendShares) || 0,
      // DRIP：現金股利再買入同一標的（見 lib/stockHelpers.ts validateDripInput）。
      reinvest: !!form.reinvest,
      reinvestShares: form.reinvest ? Number(form.reinvestShares) || 0 : 0,
      reinvestPrice: form.reinvest ? Number(form.reinvestPrice) || 0 : 0,
      accountId: form.accountId || null,
      note: form.note,
    };
    try {
      if (editId) {
        await apiPut(`/api/stock-dividends/${editId}`, body);
      } else {
        await apiPost("/api/stock-dividends", body);
      }
      setDialogOpen(false);
      setPage(1);
      await load(1);
    } catch (e: any) {
      setFormError(e.message);
    }
    setSaving(false);
  }

  async function handleDelete() {
    if (!deleteId) return;
    try {
      await apiDelete(`/api/stock-dividends/${deleteId}`);
      setDeleteId(null);
      await load(page);
    } catch (e: any) {
      alert(e.message);
    }
  }

  async function handleSync() {
    setSyncing(true);
    setSyncResult(null);
    setShowAllIssues(false);
    try {
      const res = await apiPost("/api/stock-dividends/sync", {});
      setSyncResult({
        synced: res.synced ?? 0,
        skipped: res.skipped ?? 0,
        needsReview: res.needsReview ?? 0,
        errors: res.errors ?? [],
      });
      await load(1);
    } catch (e: any) {
      alert(e.message);
    }
    setSyncing(false);
  }

  const totalPages = Math.max(1, Math.ceil(total / pageSize));

  return (
    <div className="space-y-6">
      <div className="flex items-center gap-3">
        <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl bg-[var(--today-bg)] text-[var(--today)] shadow-sm">
          <KawaiiDividendCoinIcon size={24} aria-hidden="true" />
        </span>
        <h2 className="text-2xl font-bold tracking-tight text-[var(--text)]">
          {t("features.stocks.dividends.title")}
        </h2>
      </div>
      <StocksTabNav tools={canWrite ? (
        <Button
            variant="outline"
            onClick={() => {
              setSyncResult(null);
              setSyncModal(true);
            }}
          >
            <RefreshCw size={16} className="mr-2" />{" "}
            {t("features.stocks.dividends.syncExDividends")}
          </Button>
      ) : null} />

      <Disclosure title={t("mobileLegacy.filter")} hint={stocks.find(stock => stock.id === filterStockId)?.symbol || [filterDateFrom, filterDateTo].filter(Boolean).join(" – ")}>
        <div className="flex flex-wrap items-end gap-3">
        <Select
          options={stocks.map((s) => ({
            label: `${String(s.market || "TW").toUpperCase() === "US" ? t("features.stocks.common.marketUs") : t("features.stocks.common.marketTaiwan")} · ${s.symbol} ${s.name}`,
            value: s.id,
          }))}
          value={filterStockId}
          onChange={(e) => updateFilter(setFilterStockId, e.target.value)}
          label={t("features.stocks.common.stockLabel")}
          className="min-w-0 sm:w-48"
        />
        <Input
          type="date"
          value={filterDateFrom}
          onChange={(e) => updateFilter(setFilterDateFrom, e.target.value)}
          label={t("features.common.startDate")}
        />
        <Input
          type="date"
          value={filterDateTo}
          onChange={(e) => updateFilter(setFilterDateTo, e.target.value)}
          label={t("features.common.endDate")}
        />
        <Button
          variant="outline"
          onClick={() => {
            setPage(1);
            setFilterStockId("");
            setFilterDateFrom("");
            setFilterDateTo("");
          }}
        >
          {t("common.clear")}
        </Button>
        </div>
      </Disclosure>

      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex gap-2">
          {canWrite && (
          <Button
            disabled={metaLoading}
            onClick={() => {
              setForm({
                ...EMPTY_FORM,
                date: new Date().toISOString().slice(0, 10),
                stockId: stocks[0]?.id || "",
              });
              setEditId(null);
              setFormError("");
              setDialogOpen(true);
            }}
          >
            <Plus size={16} className="mr-2" />{" "}
            {t("features.stocks.dividends.addDividend")}
          </Button>
          )}

        </div>
        <div className="flex items-center gap-3">
          <span className="text-sm text-slate-500">
            {t("common.totalRecords", { count: total })}
          </span>
          <label className="flex items-center gap-2 text-sm text-slate-500">
            {t("common.perPage")}
            <select
              value={pageSize}
              onChange={(e) => {
                setPageSize(Number(e.target.value));
                setPage(1);
              }}
              className="rounded-md border border-slate-300 bg-white px-2 py-1 text-sm text-slate-700 shadow-sm dark:border-slate-700 dark:bg-slate-900 dark:text-slate-100"
            >
              {PAGE_SIZE_OPTIONS.map((size) => (
                <option key={size} value={size}>
                  {t("common.recordsUnit", { count: size })}
                </option>
              ))}
            </select>
          </label>
        </div>
      </div>

      <Dialog open={dialogOpen && canWrite} onOpenChange={setDialogOpen}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>
              {editId
                ? t("features.stocks.dividends.editDividend")
                : t("features.stocks.dividends.newDividend")}
            </DialogTitle>
          </DialogHeader>
          <form onSubmit={handleSave} className="space-y-4">
            <Select
              label={t("features.stocks.common.stockRequired")}
              options={stocks.map((s) => ({
                label: `${String(s.market || "TW").toUpperCase() === "US" ? t("features.stocks.common.marketUs") : t("features.stocks.common.marketTaiwan")} · ${s.symbol} ${s.name}`,
                value: s.id,
              }))}
              value={form.stockId}
              onChange={(e) =>
                setForm((f) => ({ ...f, stockId: e.target.value }))
              }
            />
            <Input
              label={t("features.common.date")}
              type="date"
              value={form.date}
              onChange={(e) => setForm((f) => ({ ...f, date: e.target.value }))}
            />
            <Input
              label={t("features.stocks.dividends.cashDividendLabel")}
              type="number"
              value={form.cashDividend}
              onChange={(e) =>
                setForm((f) => ({ ...f, cashDividend: e.target.value }))
              }
            />
            <Input
              label={t("features.stocks.dividends.stockDividendLabel")}
              type="number"
              value={form.stockDividendShares}
              onChange={(e) =>
                setForm((f) => ({ ...f, stockDividendShares: e.target.value }))
              }
            />
            {/* 股利再投資（DRIP）：以現金股利買回同一標的，自動產生買入紀錄並計入 FIFO 成本。 */}
            <label className="mb-2 flex items-start gap-2 text-sm text-gray-700">
              <input
                type="checkbox"
                className="mt-1 h-4 w-4"
                checked={!!form.reinvest}
                onChange={(e) =>
                  setForm((f) => ({ ...f, reinvest: e.target.checked }))
                }
              />
              <span>
                {t("features.stocks.dividends.reinvestLabel")}
                <span className="block text-xs text-slate-500">
                  {t("features.stocks.dividends.reinvestHint")}
                </span>
              </span>
            </label>
            {form.reinvest && (
              <>
                <Input
                  label={t("features.stocks.dividends.reinvestSharesLabel")}
                  type="number"
                  value={form.reinvestShares}
                  onChange={(e) =>
                    setForm((f) => ({ ...f, reinvestShares: e.target.value }))
                  }
                />
                <Input
                  label={t("features.stocks.dividends.reinvestPriceLabel")}
                  type="number"
                  value={form.reinvestPrice}
                  onChange={(e) =>
                    setForm((f) => ({ ...f, reinvestPrice: e.target.value }))
                  }
                />
              </>
            )}
            <Disclosure title={t("ux.advancedOptions")}>
              <div className="space-y-3">
            <Select
              label={t("features.stocks.dividends.depositAccount")}
              options={[
                {
                  label: t("features.stocks.common.cancelAccounting"),
                  value: "",
                },
                ...accounts.map((a) => ({ label: a.name, value: a.id })),
              ]}
              value={form.accountId}
              onChange={(e) =>
                setForm((f) => ({ ...f, accountId: e.target.value }))
              }
            />
            <Input
              label={t("features.common.note")}
              value={form.note}
              onChange={(e) => setForm((f) => ({ ...f, note: e.target.value }))}
            />
              </div>
            </Disclosure>
            {formError && <p className="text-red-500 text-sm">{formError}</p>}
            <div className="flex gap-2">
              <Button
                type="button"
                variant="outline"
                onClick={() => setDialogOpen(false)}
              >
                {t("common.cancel")}
              </Button>
              <Button type="submit" disabled={saving}>
                {saving ? t("common.saving") : t("common.save")}
              </Button>
            </div>
          </form>
        </DialogContent>
      </Dialog>

      <Dialog open={syncModal && canWrite} onOpenChange={setSyncModal}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>
              {t("features.stocks.dividends.syncExDividends")}
            </DialogTitle>
          </DialogHeader>
          <div className="space-y-4">
            <p className="text-sm text-slate-500">
              {t("features.stocks.dividends.syncDescription")}
            </p>
            {syncResult && (
              <div className="space-y-3 text-sm" role="status">
                <p className="rounded-[var(--radius-sm)] bg-[var(--income-bg)] p-3 text-[var(--income)]">
                  {t(
                    syncResult.needsReview > 0
                      ? "features.stocks.dividends.syncResultWithFailed"
                      : "features.stocks.dividends.syncResult",
                    {
                      synced: syncResult.synced,
                      skipped: syncResult.skipped,
                      failed: syncResult.needsReview,
                    },
                  )}
                </p>
                {syncResult.errors.length > 0 && (
                  <div className="rounded-[var(--radius-sm)] border border-[var(--warning-border)] bg-[var(--warning-bg)] p-3 text-[var(--today-text)]">
                    <p className="font-semibold">{t("features.stocks.dividends.syncIssuesTitle")}</p>
                    <ul className="mt-2 list-disc space-y-1.5 break-words pl-5">
                      {(showAllIssues ? syncResult.errors : syncResult.errors.slice(0, SYNC_ISSUES_SHOWN)).map((issue, i) => (
                        <li key={i}>{issue}</li>
                      ))}
                    </ul>
                    {syncResult.errors.length > SYNC_ISSUES_SHOWN && (
                      <Button
                        variant="outline"
                        size="sm"
                        className="mt-3"
                        aria-expanded={showAllIssues}
                        onClick={() => setShowAllIssues((shown) => !shown)}
                      >
                        {showAllIssues
                          ? t("features.stocks.dividends.syncIssuesCollapse")
                          : t("features.stocks.dividends.syncIssuesExpand", { count: syncResult.errors.length })}
                      </Button>
                    )}
                  </div>
                )}
              </div>
            )}
            <div className="flex gap-2">
              <Button variant="outline" onClick={() => setSyncModal(false)}>
                {t("common.close")}
              </Button>
              <Button onClick={handleSync} disabled={syncing}>
                {syncing
                  ? t("features.stocks.dividends.syncing")
                  : t("features.stocks.dividends.syncStart")}
              </Button>
            </div>
          </div>
        </DialogContent>
      </Dialog>

      {loading ? (
        <div className="space-y-2" aria-busy="true"><div className="ui-skeleton h-12 w-full" /><div className="ui-skeleton h-12 w-full" /><div className="ui-skeleton h-12 w-full" /></div>
      ) : divs.length === 0 ? (
        <div className="empty-state kawaii-stitch">
          <KawaiiEmptyState variant="cat" size={108} aria-hidden="true" />
          <p className="empty-state-title">{t("common.noData")}</p>
          <p className="empty-state-hint flex items-center gap-1.5">
            <KawaiiSparkleIcon size={15} aria-hidden="true" />
            <span>{t("features.stocks.dividends.title")}</span>
          </p>
        </div>
      ) : (
        <Table scrollLabel={t("features.stocks.dividends.title")}>
          <TableHeader>
            <TableRow>
              <TableHead>{t("features.common.date")}</TableHead>
              <TableHead>{t("features.common.stock")}</TableHead>
              <TableHead>{t("features.stocks.common.cashDividend")}</TableHead>
              <TableHead>{t("features.stocks.common.stockDividend")}</TableHead>
              <TableHead>{t("features.stocks.dividends.reinvestBadge")}</TableHead>
              <TableHead>{t("features.common.note")}</TableHead>
              <TableHead>{t("features.common.actions")}</TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {divs.map((d) => (
              <TableRow key={d.id}>
                <TableCell className="tabular-nums">{d.date}</TableCell>
                <TableCell>
                  <span className="inline-flex items-center gap-1.5">
                    <span className="rounded-full bg-[var(--surface-subtle)] px-2 py-0.5 text-[11px] font-semibold text-[var(--text-secondary)]">
                      {String(d.market || "TW").toUpperCase() === "US"
                        ? t("features.stocks.common.marketUs")
                        : t("features.stocks.common.marketTaiwan")}
                    </span>
                    <span className="font-semibold text-[var(--text)]">{d.symbol}</span>
                    <span className="text-[var(--text-secondary)]">{d.stock_name}</span>
                  </span>
                </TableCell>
                <TableCell className="font-semibold tabular-nums text-[var(--income)]">
                  {fmtCurrency(
                    d.cash_dividend ?? d.cashDividend,
                    d.currency,
                    locale,
                  )}
                </TableCell>
                <TableCell className="tabular-nums">
                  {d.stock_dividend_shares ??
                    d.stockDividendShares ??
                    t("features.common.notRecorded")}
                </TableCell>
                <TableCell>
                  {Number(d.reinvest) === 1 ? (
                    <span className="kawaii-pill tabular-nums">
                      {t("features.stocks.dividends.reinvestBadge")}
                      {Number(d.reinvest_shares ?? d.reinvestShares) > 0 &&
                        ` · ${Number(d.reinvest_shares ?? d.reinvestShares).toLocaleString(localeTag(locale))} @ ${fmtCurrency(d.reinvest_price ?? d.reinvestPrice, d.currency, locale)}`}
                    </span>
                  ) : (
                    t("features.common.notRecorded")
                  )}
                </TableCell>
                <TableCell>
                  {d.note || t("features.common.notRecorded")}
                </TableCell>
                <TableCell className="flex gap-2">
                  {canWrite && <>
                  <Button
                    variant="ghost"
                    size="icon"
                    aria-label={t("common.edit")}
                    onClick={() => {
                      setForm({
                        stockId: d.stockId || d.stock_id,
                        date: d.date,
                        cashDividend: d.cashDividend ?? d.cash_dividend,
                        stockDividendShares:
                          d.stockDividendShares ?? d.stock_dividend_shares,
                        reinvest: Number(d.reinvest) === 1,
                        reinvestShares:
                          d.reinvestShares ?? d.reinvest_shares ?? "",
                        reinvestPrice: d.reinvestPrice ?? d.reinvest_price ?? "",
                        accountId: d.accountId || d.account_id || "",
                        note: d.note || "",
                      });
                      setEditId(d.id);
                      setFormError("");
                      setDialogOpen(true);
                    }}
                  >
                    <Edit3 size={16} />
                  </Button>
                  <Button
                    variant="ghost"
                    size="icon"
                    className="text-red-500"
                    aria-label={t("common.delete")}
                    onClick={() => setDeleteId(d.id)}
                  >
                    <Trash2 size={16} />
                  </Button>

                  </>}
                  </TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      )}

      {totalPages > 1 && (
        <div className="flex gap-2 justify-center mt-4">
          <Button
            variant="outline"
            disabled={page <= 1}
            onClick={() => setPage((p) => p - 1)}
          >
            {t("common.previousPage")}
          </Button>
          <span className="self-center">
            {page} / {totalPages}
          </span>
          <Button
            variant="outline"
            disabled={page >= totalPages}
            onClick={() => setPage((p) => p + 1)}
          >
            {t("common.nextPage")}
          </Button>
        </div>
      )}

      {deleteId && (
        <div className="fixed inset-0 bg-black/50 flex items-center justify-center z-50">
          <div className="rounded-2xl border border-[var(--border)] bg-[var(--surface)] p-6 text-[var(--text)] shadow-xl">
            <h3 className="text-lg font-semibold mb-4">
              {t("common.confirmDelete")}
            </h3>
            <p className="mb-4">
              {t("features.stocks.dividends.deleteMessage")}
            </p>
            <div className="flex justify-end gap-2">
              <Button variant="outline" onClick={() => setDeleteId(null)}>
                {t("common.cancel")}
              </Button>
              <Button variant="destructive" onClick={handleDelete}>
                {t("common.confirm")}
              </Button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
