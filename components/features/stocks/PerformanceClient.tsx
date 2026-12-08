"use client";

import { useState, useEffect, useCallback, useMemo } from "react";
import { useSearchParams } from "next/navigation";
import { apiGet } from "@/lib/clientApi";
import StocksTabNav from "./StocksTabNav";
import Disclosure from "@/components/ui/Disclosure";
import { Select } from "@/components/ui/Select";
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from "@/components/ui/table";
import { Button } from "@/components/ui/button";
import { useT } from "@/components/i18n/I18nProvider";
import { localeTag } from "@/lib/i18n/localeTag";
import { Download } from "lucide-react";
import {
  KawaiiCoinBadge,
  KawaiiEmptyState,
  KawaiiGoalStarIcon,
  KawaiiRecurringLoopIcon,
  KawaiiReportPieIcon,
  KawaiiSparkleIcon,
  KawaiiTrendUpIcon,
} from "@/components/icons/KawaiiIcons";

function fmtMoney(n: number | string | null | undefined, currency: string, locale: string) {
  if (n === null || n === undefined) return "—";
  const num = Number(n);
  if (!Number.isFinite(num)) return "—";
  const code = String(currency || "TWD").toUpperCase();
  const digits = code === "TWD" ? 0 : 2;
  const prefix = code === "TWD" ? "NT$ " : code === "USD" ? "$ " : `${code} `;
  return `${prefix}${num.toLocaleString(localeTag(locale), {
    minimumFractionDigits: digits,
    maximumFractionDigits: digits,
  })}`;
}

function fmtRate(n: number | string | null | undefined): string {
  if (n === null || n === undefined) return "—";
  const num = Number(n);
  if (!Number.isFinite(num)) return "—";
  const pct = (num * 100).toFixed(2);
  return `${num > 0 ? "+" : ""}${pct}%`;
}

function rateClass(n: number | string | null | undefined): string {
  if (n === null || n === undefined) return "";
  const num = Number(n);
  if (!Number.isFinite(num)) return "";
  return num > 0 ? "text-[var(--income)]" : num < 0 ? "text-[var(--expense)]" : "";
}

function pad2(n: number): string {
  return String(n).padStart(2, "0");
}

function toIsoStringDate(d: Date): string {
  return `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;
}

function offsetDays(base: Date, days: number): string {
  const d = new Date(base.getTime());
  d.setDate(d.getDate() + days);
  return toIsoStringDate(d);
}

export default function PerformanceClient() {
  const { t, locale } = useT();
  const searchParams = useSearchParams();

  const [market, setMarket] = useState<"TW" | "US">(() => {
    const m = (searchParams.get("market") || "TW").toUpperCase();
    return m === "US" ? "US" : "TW";
  });
  const [baseCurrency, setBaseCurrency] = useState<string>(() => searchParams.get("baseCurrency") || "");
  const [availableCurrencies, setAvailableCurrencies] = useState<string[]>(["TWD", "USD"]);

  const todayStr = useMemo(() => toIsoStringDate(new Date()), []);
  const [to, setTo] = useState<string>(todayStr);
  const [from, setFrom] = useState<string>(() => offsetDays(new Date(), -365));

  const [loading, setLoading] = useState(true);
  const [report, setReport] = useState<any>(null);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  const loadData = useCallback(async () => {
    setLoading(true);
    setErrorMsg(null);
    try {
      const params = new URLSearchParams();
      params.set("market", market);
      params.set("from", from);
      params.set("to", to);
      if (baseCurrency) params.set("baseCurrency", baseCurrency);

      const res = await apiGet(`/api/stock-performance?${params.toString()}`);
      setReport(res);
      if (Array.isArray(res?.availableCurrencies) && res.availableCurrencies.length > 0) {
        setAvailableCurrencies(res.availableCurrencies);
      }
    } catch (err: any) {
      if (process.env.NODE_ENV === "development") {
        console.warn("[stock-performance] load failed", err);
      }
      setErrorMsg(err?.message || "載入績效分析失敗");
    } finally {
      setLoading(false);
    }
  }, [market, from, to, baseCurrency]);

  useEffect(() => {
    loadData();
  }, [loadData]);

  const handlePreset = (type: "1m" | "3m" | "6m" | "1y" | "ytd" | "3y") => {
    const now = new Date();
    setTo(toIsoStringDate(now));
    if (type === "1m") setFrom(offsetDays(now, -30));
    else if (type === "3m") setFrom(offsetDays(now, -90));
    else if (type === "6m") setFrom(offsetDays(now, -180));
    else if (type === "1y") setFrom(offsetDays(now, -365));
    else if (type === "ytd") setFrom(`${now.getFullYear()}-01-01`);
    else if (type === "3y") setFrom(offsetDays(now, -1095));
  };

  const handleExport = (format: "csv" | "xlsx") => {
    const params = new URLSearchParams();
    params.set("market", market);
    params.set("from", from);
    params.set("to", to);
    if (baseCurrency) params.set("baseCurrency", baseCurrency);
    params.set("format", format);
    window.open(`/api/stock-performance?${params.toString()}`, "_blank");
  };

  // 數值提取（優先原幣；若 FX 可用且選擇切換時可用）
  const displayCurrency = report?.currency || (market === "US" ? "USD" : "TWD");
  const summary = report?.summary;
  const xirr = report?.xirr;
  const twr = report?.twr;
  const benchmark = report?.benchmark;

  return (
    <div className="space-y-6">
      <div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between">
        <div className="flex items-center gap-3">
          <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl bg-[var(--primary-light-bg)] text-[var(--primary)] shadow-sm">
            <KawaiiTrendUpIcon size={24} aria-hidden="true" />
          </span>
          <div>
            <h2 className="text-2xl font-bold tracking-tight text-[var(--text)]">
              {t("features.stocks.performance.title")}
            </h2>
            <p className="text-sm text-[var(--text-secondary)]">
              {t("features.stocks.performance.subtitle")}
            </p>
          </div>
        </div>
        <Disclosure title={t("ux.export")} className="sm:min-w-40">
          <div className="flex flex-wrap items-center gap-2">
          <Button
            variant="outline"
            size="sm"
            onClick={() => handleExport("csv")}
            disabled={loading || !report}
            className="gap-1.5"
          >
            <Download size={14} aria-hidden="true" />
            {t("features.stocks.performance.exportCsv")}
          </Button>
          <Button
            variant="outline"
            size="sm"
            onClick={() => handleExport("xlsx")}
            disabled={loading || !report}
            className="gap-1.5"
          >
            <Download size={14} aria-hidden="true" />
            {t("features.stocks.performance.exportXlsx")}
          </Button>
          </div>
        </Disclosure>
      </div>

      <StocksTabNav />

      {/* 篩選條件區 */}
      <Disclosure title={t("mobileLegacy.filter")} hint={`${from} – ${to}`}>
        <div className="flex flex-wrap items-end gap-3">
          <div className="w-32">
            <label className="mb-1 block text-xs font-medium text-[var(--text-secondary)]">
              {t("features.stocks.performance.filterMarket")}
            </label>
            <Select
              value={market}
              onChange={(e) => setMarket(e.target.value as "TW" | "US")}
              options={[
                { label: t("features.stocks.common.marketTaiwan"), value: "TW" },
                { label: t("features.stocks.common.marketUs"), value: "US" },
              ]}
            />
          </div>

          <div className="w-36">
            <label className="mb-1 block text-xs font-medium text-[var(--text-secondary)]">
              {t("features.stocks.performance.filterFrom")}
            </label>
            <input
              type="date"
              value={from}
              onChange={(e) => setFrom(e.target.value)}
              className="w-full rounded-xl border border-[var(--border)] bg-[var(--surface)] px-3 py-1.5 text-sm text-[var(--text)] shadow-sm focus:border-[var(--primary)] focus:outline-none"
            />
          </div>

          <div className="w-36">
            <label className="mb-1 block text-xs font-medium text-[var(--text-secondary)]">
              {t("features.stocks.performance.filterTo")}
            </label>
            <input
              type="date"
              value={to}
              onChange={(e) => setTo(e.target.value)}
              className="w-full rounded-xl border border-[var(--border)] bg-[var(--surface)] px-3 py-1.5 text-sm text-[var(--text)] shadow-sm focus:border-[var(--primary)] focus:outline-none"
            />
          </div>

          <div className="w-32">
            <label className="mb-1 block text-xs font-medium text-[var(--text-secondary)]">
              {t("features.stocks.performance.filterBaseCurrency")}
            </label>
            <Select
              value={baseCurrency}
              onChange={(e) => setBaseCurrency(e.target.value)}
              options={[
                { label: `${t("features.stocks.common.autoCalculate")} (${displayCurrency})`, value: "" },
                ...availableCurrencies.map((c) => ({ label: c, value: c })),
              ]}
            />
          </div>

          <Button onClick={loadData} disabled={loading} size="sm" className="h-9">
            {t("features.stocks.performance.query")}
          </Button>

          {/* 期間快速選取標籤 */}
          <div className="ms-auto flex flex-wrap gap-1.5">
            {[
              { id: "1m", label: t("features.stocks.performance.preset1m") },
              { id: "3m", label: t("features.stocks.performance.preset3m") },
              { id: "6m", label: t("features.stocks.performance.preset6m") },
              { id: "1y", label: t("features.stocks.performance.preset1y") },
              { id: "ytd", label: t("features.stocks.performance.presetYtd") },
              { id: "3y", label: t("features.stocks.performance.preset3y") },
            ].map((p) => (
              <button
                key={p.id}
                type="button"
                onClick={() => handlePreset(p.id as any)}
                className="min-h-11 rounded-full border border-[var(--border)] bg-[var(--surface)] px-3 py-1 text-xs font-medium text-[var(--text-secondary)] transition hover:bg-[var(--primary-light-bg)] hover:text-[var(--primary-solid)] dark:hover:text-[var(--primary)]"
              >
                {p.label}
              </button>
            ))}
          </div>
        </div>
      </Disclosure>

      {/* 警告通知 */}
      {errorMsg && (
        <div className="rounded-lg border border-[var(--danger)]/30 bg-[var(--danger-bg)] p-4 text-sm text-[var(--danger)]">
          {errorMsg}
        </div>
      )}

      {report?.missingPrices && report.missingPrices.length > 0 && (
        <div className="rounded-lg border border-[var(--warning-border)] bg-[var(--warning-bg)] p-3 text-xs text-[var(--today-text)]">
          <p className="font-semibold">{t("features.stocks.performance.missingPriceWarning")}</p>
          <p className="mt-1 opacity-90">
            {report.missingPrices.map((m: any) => `${m.symbol} (${m.date})`).join("、")}
          </p>
        </div>
      )}

      {loading ? (
        <div className="space-y-4" aria-busy="true">
          <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
            <div className="ui-skeleton h-24 rounded-lg" />
            <div className="ui-skeleton h-24 rounded-lg" />
            <div className="ui-skeleton h-24 rounded-lg" />
            <div className="ui-skeleton h-24 rounded-lg" />
          </div>
          <div className="ui-skeleton h-64 rounded-lg" />
        </div>
      ) : report ? (
        <>
          {/* 四大核心指標卡片 */}
          <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
            {/* XIRR */}
            <div className="kawaii-sticker p-4">
              <div className="flex items-center justify-between gap-2">
                <span className="inline-flex items-center gap-1.5 text-xs font-medium text-[var(--text-secondary)]">
                  <span className="flex h-6 w-6 items-center justify-center rounded-lg bg-[var(--primary-light-bg)] text-[var(--primary)]">
                    <KawaiiSparkleIcon size={14} aria-hidden="true" />
                  </span>
                  {t("features.stocks.performance.xirr")}
                </span>
                {xirr?.status === "ok" ? (
                  <span className="rounded-full bg-[var(--income-bg)] px-2 py-0.5 text-[10px] font-semibold text-[var(--income)]">
                    {xirr.iterations} iters
                  </span>
                ) : (
                  <span className="rounded-full bg-[var(--surface-subtle)] px-2 py-0.5 text-[10px] font-medium text-[var(--text-secondary)]">
                    {xirr?.reason || "unavailable"}
                  </span>
                )}
              </div>
              <p className={`mt-2 text-2xl font-bold tabular-nums ${rateClass(xirr?.status === "ok" ? xirr.rate : null)}`}>
                {xirr?.status === "ok" ? fmtRate(xirr.rate) : t("features.stocks.performance.xirrUnavailable")}
              </p>
              <p className="mt-1 text-[11px] text-[var(--text-muted)]">
                {t("features.stocks.performance.xirrDesc")}
              </p>
            </div>

            {/* TWR */}
            <div className="kawaii-sticker p-4">
              <div className="flex items-center justify-between gap-2">
                <span className="inline-flex items-center gap-1.5 text-xs font-medium text-[var(--text-secondary)]">
                  <span className="flex h-6 w-6 items-center justify-center rounded-lg bg-[var(--income-bg)] text-[var(--income)]">
                    <KawaiiRecurringLoopIcon size={14} aria-hidden="true" />
                  </span>
                  {t("features.stocks.performance.twr")}
                </span>
                {twr?.status === "incomplete" ? (
                  <span className="rounded-full bg-[var(--warning-bg)] px-2 py-0.5 text-[10px] font-semibold text-[var(--today-text)]">
                    {t("features.stocks.performance.twrIncomplete")}
                  </span>
                ) : twr?.status === "ok" ? (
                  <span className="rounded-full bg-[var(--primary-light-bg)] px-2 py-0.5 text-[10px] font-semibold text-[var(--primary-solid)] dark:text-[var(--primary)]">
                    {twr.subPeriods} subperiods
                  </span>
                ) : null}
              </div>
              <p className={`mt-2 text-2xl font-bold tabular-nums ${rateClass(twr?.twr)}`}>
                {fmtRate(twr?.twr)}
              </p>
              <p className="mt-1 text-[11px] text-[var(--text-muted)]">
                {t("features.stocks.performance.twrDesc")}
              </p>
            </div>

            {/* Benchmark 對比 */}
            <div className="kawaii-sticker p-4">
              <div className="flex items-center justify-between gap-2">
                <span className="inline-flex items-center gap-1.5 text-xs font-medium text-[var(--text-secondary)]">
                  <span className="flex h-6 w-6 items-center justify-center rounded-lg bg-[var(--today-bg)] text-[var(--today)]">
                    <KawaiiGoalStarIcon size={14} aria-hidden="true" />
                  </span>
                  {t("features.stocks.performance.benchmark")}
                </span>
                <span className="rounded-full bg-[var(--surface-subtle)] px-2 py-0.5 text-xs font-bold text-[var(--text)]">
                  {benchmark?.meta?.symbol ?? (market === "TW" ? "0050" : "SPY")}
                </span>
              </div>
              <p className={`mt-2 text-2xl font-bold tabular-nums ${rateClass(benchmark?.return)}`}>
                {benchmark?.available ? fmtRate(benchmark.return) : "—"}
              </p>
              <div className="mt-1 flex items-center justify-between text-[11px]">
                <span className="text-[var(--text-muted)]">
                  {t("features.stocks.performance.excessReturn")}
                </span>
                <span className={`font-semibold tabular-nums ${rateClass(benchmark?.difference)}`}>
                  {benchmark?.available ? fmtRate(benchmark.difference) : "—"}
                </span>
              </div>
            </div>

            {/* 總損益 */}
            <div className="kawaii-sticker p-4">
              <div className="flex items-center justify-between gap-2">
                <span className="inline-flex items-center gap-1.5 text-xs font-medium text-[var(--text-secondary)]">
                  <span className="flex h-6 w-6 items-center justify-center rounded-lg bg-[var(--income-bg)] text-[var(--income)]">
                    <KawaiiCoinBadge size={14} aria-hidden="true" />
                  </span>
                  {t("features.stocks.performance.totalGain")}
                </span>
                <span className="rounded-full bg-[var(--surface-subtle)] px-2 py-0.5 text-xs font-medium text-[var(--text-secondary)]">{displayCurrency}</span>
              </div>
              <p className={`mt-2 text-2xl font-bold tabular-nums ${rateClass(summary?.totalGain)}`}>
                {fmtMoney(summary?.totalGain, displayCurrency, locale)}
              </p>
              <div className="mt-1 flex items-center justify-between text-[11px] text-[var(--text-muted)]">
                <span>{t("features.stocks.performance.netFlow")}:</span>
                <span className="font-medium text-[var(--text-secondary)] tabular-nums">
                  {fmtMoney(summary?.netFlow, displayCurrency, locale)}
                </span>
              </div>
            </div>
          </div>

          {/* 收益歸因拆解 */}
          <div className="kawaii-sticker p-5">
            <h3 className="flex items-center gap-2 text-base font-semibold text-[var(--text)]">
              <KawaiiReportPieIcon size={18} className="text-[var(--primary)]" aria-hidden="true" />
              {t("features.stocks.performance.attributionTitle")}
            </h3>
            <p className="mt-0.5 text-xs text-[var(--text-muted)]">
              {t("features.stocks.performance.attributionDesc")}
            </p>

            <div className="mt-4 grid grid-cols-2 gap-3 sm:grid-cols-4">
              <div className="rounded-xl bg-[var(--surface-subtle)] p-3">
                <p className="text-xs text-[var(--text-secondary)]">
                  {t("features.stocks.performance.realizedPl")}
                </p>
                <p className={`mt-1 text-base font-semibold tabular-nums ${rateClass(summary?.realizedPl)}`}>
                  {fmtMoney(summary?.realizedPl, displayCurrency, locale)}
                </p>
              </div>

              <div className="rounded-xl bg-[var(--surface-subtle)] p-3">
                <p className="text-xs text-[var(--text-secondary)]">
                  {t("features.stocks.performance.unrealizedChange")}
                </p>
                <p className={`mt-1 text-base font-semibold tabular-nums ${rateClass(summary?.unrealizedChange)}`}>
                  {fmtMoney(summary?.unrealizedChange, displayCurrency, locale)}
                </p>
              </div>

              <div className="rounded-xl bg-[var(--income-bg)] p-3">
                <p className="text-xs text-[var(--text-secondary)]">
                  {t("features.stocks.performance.dividends")}
                </p>
                <p className="mt-1 text-base font-semibold text-[var(--income)] tabular-nums">
                  {fmtMoney(summary?.dividends, displayCurrency, locale)}
                </p>
              </div>

              <div className="rounded-xl bg-[var(--expense-bg)] p-3">
                <p className="text-xs text-[var(--text-secondary)]">
                  {t("features.stocks.performance.feesAndTaxes")}
                </p>
                <p className="mt-1 text-base font-semibold text-[var(--expense)] tabular-nums">
                  {fmtMoney(summary?.feesAndTaxes, displayCurrency, locale)}
                </p>
              </div>
            </div>

            {/* 市值與現金流前後比對 */}
            <div className="mt-4 flex flex-wrap items-center justify-between gap-2 border-t border-[var(--border)] pt-3 text-xs text-[var(--text-secondary)]">
              <span>
                {t("features.stocks.performance.startValue")}:{" "}
                <strong className="text-[var(--text)] tabular-nums">
                  {fmtMoney(summary?.startValue, displayCurrency, locale)}
                </strong>
              </span>
              <span>
                {t("features.stocks.performance.contributions")}:{" "}
                <strong className="text-[var(--income)] tabular-nums">
                  {fmtMoney(summary?.contributions, displayCurrency, locale)}
                </strong>
              </span>
              <span>
                {t("features.stocks.performance.withdrawals")}:{" "}
                <strong className="text-[var(--text)] tabular-nums">
                  {fmtMoney(summary?.withdrawals, displayCurrency, locale)}
                </strong>
              </span>
              <span>
                {t("features.stocks.performance.endValue")}:{" "}
                <strong className="text-[var(--text)] tabular-nums">
                  {fmtMoney(summary?.endValue, displayCurrency, locale)}
                </strong>
              </span>
            </div>
          </div>

          {/* 資產走勢與累積投入圖表 */}
          <div className="kawaii-sticker p-5">
            <div className="mb-4 flex flex-col gap-1 sm:flex-row sm:items-center sm:justify-between">
              <div>
                <h3 className="flex items-center gap-2 text-base font-semibold text-[var(--text)]">
                  <KawaiiTrendUpIcon size={18} className="text-[var(--primary)]" aria-hidden="true" />
                  {t("features.stocks.performance.trendTitle")}
                </h3>
              </div>
              <div className="flex items-center gap-4 text-xs">
                <div className="flex items-center gap-1.5">
                  <span className="h-2.5 w-2.5 rounded-full bg-[var(--primary)]" />
                  <span className="text-[var(--text-secondary)]">
                    {t("features.stocks.performance.trendMarketValue")}
                  </span>
                </div>
                <div className="flex items-center gap-1.5">
                  <span className="h-0.5 w-3 border-t-2 border-dashed border-[var(--text-muted)]" />
                  <span className="text-[var(--text-secondary)]">
                    {t("features.stocks.performance.trendNetContributions")}
                  </span>
                </div>
              </div>
            </div>

            <PerformanceTrendChart
              trend={report.trend || []}
              currency={displayCurrency}
              locale={locale}
              noDataText={t("features.stocks.performance.trendNoData")}
            />
          </div>

          {/* 外部現金流明細 */}
          <div className="kawaii-sticker overflow-hidden">
            <div className="border-b border-[var(--border)] p-4">
              <h3 className="flex items-center gap-2 text-base font-semibold text-[var(--text)]">
                <KawaiiCoinBadge size={18} aria-hidden="true" />
                {t("features.stocks.performance.flowsTitle")}
              </h3>
            </div>
            {report.flows && report.flows.length > 0 ? (
              <div className="max-h-80 overflow-y-auto">
                <Table scrollLabel={t("features.stocks.performance.flowsTitle")}>
                  <TableHeader>
                    <TableRow>
                      <TableHead>{t("features.stocks.performance.flowDate")}</TableHead>
                      <TableHead>{t("features.stocks.performance.flowKind")}</TableHead>
                      <TableHead>{t("features.stocks.performance.flowSymbol")}</TableHead>
                      <TableHead>{t("features.stocks.performance.flowDirection")}</TableHead>
                      <TableHead className="text-right">
                        {t("features.stocks.performance.flowAmount")}
                      </TableHead>
                    </TableRow>
                  </TableHeader>
                  <TableBody>
                    {report.flows.map((flow: any, index: number) => {
                      const isIn = flow.direction === "in";
                      return (
                        <TableRow key={`${flow.date}-${flow.stockId}-${index}`}>
                          <TableCell className="font-mono text-xs tabular-nums">{flow.date}</TableCell>
                          <TableCell className="text-xs uppercase">{flow.kind}</TableCell>
                          <TableCell className="font-medium">{flow.symbol}</TableCell>
                          <TableCell>
                            <span
                              className={`inline-block rounded-full px-2 py-0.5 text-xs font-semibold ${
                                isIn
                                  ? "bg-[var(--income-bg)] text-[var(--income)]"
                                  : "bg-[var(--surface-subtle)] text-[var(--text-secondary)]"
                              }`}
                            >
                              {isIn
                                ? t("features.stocks.performance.flowIn")
                                : t("features.stocks.performance.flowOut")}
                            </span>
                          </TableCell>
                          <TableCell className="text-right font-mono font-medium tabular-nums">
                            {fmtMoney(flow.amount, displayCurrency, locale)}
                          </TableCell>
                        </TableRow>
                      );
                    })}
                  </TableBody>
                </Table>
              </div>
            ) : (
              <div className="empty-state py-8">
                <KawaiiEmptyState variant="bento" size={88} aria-hidden="true" />
                <p className="empty-state-title">{t("features.stocks.performance.flowsEmpty")}</p>
              </div>
            )}
          </div>
        </>
      ) : null}
    </div>
  );
}

// ---------------------------------------------------------------------------
// SVG 走勢圖元件
// ---------------------------------------------------------------------------

function PerformanceTrendChart({
  trend,
  currency,
  locale,
  noDataText,
}: {
  trend: any[];
  currency: string;
  locale: string;
  noDataText: string;
}) {
  const points = useMemo(() => {
    return trend.map((t) => ({
      date: t.date,
      value: t.marketValue !== null ? Number(t.marketValue) : null,
      contrib: Number(t.netContributions) || 0,
    }));
  }, [trend]);

  if (points.length === 0) {
    return (
      <div className="empty-state py-8">
        <KawaiiEmptyState variant="cat" size={92} aria-hidden="true" />
        <p className="empty-state-title">{noDataText}</p>
      </div>
    );
  }

  const WIDTH = 860;
  const HEIGHT = 260;
  const PAD = { left: 64, right: 24, top: 20, bottom: 32 };
  const plotW = WIDTH - PAD.left - PAD.right;
  const plotH = HEIGHT - PAD.top - PAD.bottom;

  const validValues = points.flatMap((p) => [
    ...(p.value !== null ? [p.value] : []),
    p.contrib,
  ]);
  const minVal = validValues.length > 0 ? Math.min(0, ...validValues) : 0;
  const maxVal = validValues.length > 0 ? Math.max(1, ...validValues) : 1;
  const valRange = maxVal - minVal || 1;

  const getX = (index: number) => {
    if (points.length <= 1) return PAD.left + plotW / 2;
    return PAD.left + (index / (points.length - 1)) * plotW;
  };
  const getY = (val: number) => {
    return PAD.top + plotH - ((val - minVal) / valRange) * plotH;
  };

  // 生成 Market Value 折線 Path
  let marketPath = "";
  points.forEach((p, i) => {
    if (p.value !== null) {
      const x = getX(i);
      const y = getY(p.value);
      marketPath += marketPath === "" ? `M ${x} ${y}` : ` L ${x} ${y}`;
    }
  });

  // 生成 Net Contributions 折線 Path
  let contribPath = "";
  points.forEach((p, i) => {
    const x = getX(i);
    const y = getY(p.contrib);
    contribPath += contribPath === "" ? `M ${x} ${y}` : ` L ${x} ${y}`;
  });

  const numTicks = 4;
  const ticks = Array.from({ length: numTicks + 1 }, (_, i) => {
    const val = minVal + (valRange / numTicks) * i;
    const y = getY(val);
    return { val, y };
  });

  const xLabelStep = Math.max(1, Math.ceil(points.length / 6));

  return (
    <div className="w-full overflow-x-auto">
      <svg
        viewBox={`0 0 ${WIDTH} ${HEIGHT}`}
        className="block h-auto w-full min-w-[560px]"
        role="img"
        aria-label="投資績效趨勢圖"
      >
        {/* 背景網格線與 Y 軸標籤 */}
        {ticks.map((tick, i) => (
          <g key={i}>
            <line
              x1={PAD.left}
              x2={WIDTH - PAD.right}
              y1={tick.y}
              y2={tick.y}
              stroke="var(--border)"
              strokeDasharray="4 4"
            />
            <text
              x={PAD.left - 8}
              y={tick.y + 4}
              textAnchor="end"
              fontSize="10"
              fill="var(--text-muted)"
            >
              {fmtMoney(tick.val, currency, locale)}
            </text>
          </g>
        ))}

        {/* 累積淨投入 (虛線) */}
        {contribPath && (
          <path
            d={contribPath}
            fill="none"
            stroke="var(--text-muted)"
            strokeWidth="1.5"
            strokeDasharray="4 4"
          />
        )}

        {/* 市值折線 (主題實線) */}
        {marketPath && (
          <path
            d={marketPath}
            fill="none"
            stroke="var(--primary)"
            strokeWidth="2.5"
            strokeLinecap="round"
            strokeLinejoin="round"
          />
        )}

        {/* 節點點點與 Tooltip */}
        {points.map((p, i) => {
          if (p.value === null) return null;
          const x = getX(i);
          const y = getY(p.value);
          return (
            <circle
              key={i}
              cx={x}
              cy={y}
              r="3.5"
              fill="var(--primary)"
              className="transition-colors hover:r-5 cursor-pointer"
            >
              <title>{`${p.date}\n市值: ${fmtMoney(p.value, currency, locale)}\n投入: ${fmtMoney(p.contrib, currency, locale)}`}</title>
            </circle>
          );
        })}

        {/* X 軸日期標籤 */}
        {points.map((p, i) => {
          if (i % xLabelStep !== 0 && i !== points.length - 1) return null;
          const x = getX(i);
          return (
            <text
              key={i}
              x={x}
              y={HEIGHT - 10}
              textAnchor="middle"
              fontSize="10"
              fill="var(--text-muted)"
            >
              {p.date.slice(5)}
            </text>
          );
        })}
      </svg>
    </div>
  );
}
