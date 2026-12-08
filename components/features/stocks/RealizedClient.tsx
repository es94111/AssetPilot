"use client";

import { useState, useEffect, useCallback } from "react";
import { usePathname, useRouter, useSearchParams } from "next/navigation";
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
import { TrendingDown, TrendingUp } from "lucide-react";
import {
  KawaiiCalendarSakuraIcon,
  KawaiiCoinBadge,
  KawaiiEmptyState,
  KawaiiGridBentoIcon,
  KawaiiSparkleIcon,
  KawaiiTrendUpIcon,
} from "@/components/icons/KawaiiIcons";

function fmtCurrency(n: number | string, currency: string, locale: string) {
  const code = String(currency || "TWD").toUpperCase();
  const digits = code === "TWD" ? 0 : 2;
  return `${code === "TWD" ? "NT$" : "$"} ${(Number(n) || 0).toLocaleString(localeTag(locale), { minimumFractionDigits: digits, maximumFractionDigits: digits })}`;
}
function fmtPL(n: number | string, locale: string, currency = "TWD") {
  const num = Number(n) || 0;
  return `${num > 0 ? "+" : ""}${fmtCurrency(num, currency, locale)}`;
}
function plClass(n: number | string) {
  const num = Number(n) || 0;
  return num > 0 ? "text-[var(--income)]" : num < 0 ? "text-[var(--expense)]" : "text-[var(--text)]";
}

function plBadgeClass(n: number | string) {
  const num = Number(n) || 0;
  if (num > 0) return "bg-[var(--income-bg)] text-[var(--income)]";
  if (num < 0) return "bg-[var(--expense-bg)] text-[var(--expense)]";
  return "bg-[var(--surface-subtle)] text-[var(--text-secondary)]";
}

export default function RealizedClient(_props: { user?: any } = {}) {
  const { t, locale } = useT();
  const router = useRouter();
  const pathname = usePathname();
  const searchParams = useSearchParams();
  const currentQuery = searchParams.toString();
  const [records, setRecords] = useState<any[]>([]);
  const [summary, setSummary] = useState<any>(null);
  const [stocks, setStocks] = useState<any[]>([]);
  const [filterStockId, setFilterStockId] = useState(
    () => searchParams.get("stockId") || "",
  );
  const [loading, setLoading] = useState(true);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const [resp, stockResp] = await Promise.all([
        apiGet("/api/stock-realized-pl"),
        apiGet("/api/stocks").catch(() => []),
      ]);
      const stockList = Array.isArray(stockResp)
        ? stockResp
        : stockResp?.stocks || [];
      setStocks(stockList);

      const allEntries = Array.isArray(resp?.entries) ? resp.entries : [];
      const normalized = allEntries.map((e: any) => ({
        id: e.transactionId,
        date: e.sellDate,
        stockId: e.stockId,
        symbol: e.symbol,
        name: e.name,
        market: e.market || "TW",
        currency: e.currency || "TWD",
        shares: e.shares,
        sellPrice: e.sellPrice,
        feeAndTax: e.feeAndTax,
        costPerShare: e.costPrice,
        totalCost: e.totalCost,
        realizedPL: e.realizedPL,
        returnRate: e.returnRate,
      }));
      setRecords(normalized);
      setSummary(resp?.summary || null);
    } catch (error) {
      if (process.env.NODE_ENV === "development")
        console.warn("[stock-realized] load failed", error);
    }
    setLoading(false);
  }, []);

  useEffect(() => {
    load();
  }, [load]);

  useEffect(() => {
    const nextStockId = searchParams.get("stockId") || "";
    if (nextStockId !== filterStockId) setFilterStockId(nextStockId);
  }, [currentQuery]);

  useEffect(() => {
    const params = new URLSearchParams();
    if (filterStockId) params.set("stockId", filterStockId);
    const nextQuery = params.toString();
    const nextUrl = nextQuery ? `${pathname}?${nextQuery}` : pathname;
    if (nextQuery !== currentQuery) router.replace(nextUrl, { scroll: false });
  }, [currentQuery, filterStockId, pathname, router]);

  const filtered = filterStockId
    ? records.filter((r) => r.stockId === filterStockId)
    : records;

  const thisYear = new Date().getFullYear().toString();
  const totalPL =
    summary && !filterStockId
      ? (summary.totalRealizedPLTwd ?? summary.totalRealizedPL)
      : filtered.reduce((s, r) => s + (Number(r.realizedPL) || 0), 0);
  const totalCost = filtered.reduce(
    (s, r) => s + (Number(r.totalCost) || 0),
    0,
  );
  const overallRate =
    summary &&
    !filterStockId &&
    (summary.overallReturnRateTwd ?? summary.overallReturnRate) !== null
      ? (summary.overallReturnRateTwd ?? summary.overallReturnRate)
      : totalCost > 0
        ? Math.round((totalPL / totalCost) * 10000) / 100
        : null;
  const yearPL =
    summary && !filterStockId
      ? (summary.ytdRealizedPLTwd ?? summary.ytdRealizedPL)
      : filtered
          .filter((r) => (r.date || "").startsWith(thisYear))
          .reduce((s, r) => s + (Number(r.realizedPL) || 0), 0);

  const summaryCards = [
    {
      label: t("features.stocks.common.totalRealizedPL"),
      value: fmtPL(totalPL, locale),
      color: plClass(totalPL),
      Icon: KawaiiCoinBadge,
      medallionBg: totalPL >= 0 ? "bg-[var(--income-bg)]" : "bg-[var(--expense-bg)]",
    },
    {
      label: t("features.stocks.common.overallReturnRate"),
      value:
        overallRate !== null
          ? `${overallRate >= 0 ? "+" : ""}${overallRate}%`
          : t("features.common.notRecorded"),
      color: plClass(overallRate || 0),
      Icon: KawaiiTrendUpIcon,
      medallionBg: "bg-[var(--primary-light-bg)]",
    },
    {
      label: t("features.stocks.common.yearRealizedPL"),
      value: fmtPL(yearPL, locale),
      color: plClass(yearPL),
      Icon: KawaiiCalendarSakuraIcon,
      medallionBg: "bg-[var(--today-bg)]",
    },
    {
      label: t("features.stocks.common.realizedCount"),
      value: t("features.stocks.common.recordsCount", {
        count: filtered.length,
      }),
      color: "text-[var(--text)]",
      Icon: KawaiiGridBentoIcon,
      medallionBg: "bg-[var(--surface-subtle)]",
    },
  ];

  return (
    <div className="space-y-6">
      <div className="flex items-center gap-3">
        <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl bg-[var(--primary-light-bg)] text-[var(--primary)] shadow-sm">
          <KawaiiCoinBadge size={24} aria-hidden="true" />
        </span>
        <h2 className="text-2xl font-bold tracking-tight text-[var(--text)]">
          {t("features.stocks.realized.title")}
        </h2>
      </div>
      <StocksTabNav />

      <div className="grid grid-cols-1 gap-4 md:grid-cols-2 lg:grid-cols-4">
        {summaryCards.map((item, i) => {
          const Icon = item.Icon;
          return (
            <div key={i} className="kawaii-sticker flex items-center gap-3.5 p-4">
              <span
                className={`flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl ${item.medallionBg}`}
              >
                <Icon size={22} aria-hidden="true" />
              </span>
              <div className="min-w-0">
                <p className="text-xs font-medium text-[var(--text-secondary)]">
                  {item.label}
                </p>
                <p className={`mt-0.5 text-xl font-bold tabular-nums ${item.color}`}>
                  {item.value}
                </p>
              </div>
            </div>
          );
        })}
      </div>

      <Disclosure
        title={t("mobileLegacy.filter")}
        hint={stocks.find((stock) => stock.id === filterStockId)?.symbol}
      >
        <div className="flex flex-wrap items-end gap-2">
          <Select
            options={stocks.map((s) => ({
              label: `${String(s.market || "TW").toUpperCase() === "US" ? t("features.stocks.common.marketUs") : t("features.stocks.common.marketTaiwan")} · ${s.symbol} ${s.name}`,
              value: s.id,
            }))}
            value={filterStockId}
            onChange={(e) => setFilterStockId(e.target.value)}
            label={t("features.stocks.common.stockLabel")}
            className="min-w-0 sm:w-48"
          />
          {filterStockId && (
            <Button variant="outline" onClick={() => setFilterStockId("")}>
              {t("common.clear")}
            </Button>
          )}
        </div>
      </Disclosure>

      {loading ? (
        <div className="space-y-2" aria-busy="true">
          <div className="ui-skeleton h-12 w-full" />
          <div className="ui-skeleton h-12 w-full" />
          <div className="ui-skeleton h-12 w-full" />
        </div>
      ) : filtered.length === 0 ? (
        <div className="empty-state kawaii-stitch">
          <KawaiiEmptyState variant="bento" size={108} aria-hidden="true" />
          <p className="empty-state-title">{t("common.noData")}</p>
          <p className="empty-state-hint flex items-center gap-1.5">
            <KawaiiSparkleIcon size={15} aria-hidden="true" />
            <span>{t("features.stocks.realized.title")}</span>
          </p>
        </div>
      ) : (
        <Table scrollLabel={t("features.stocks.realized.title")}>
          <TableHeader>
            <TableRow>
              <TableHead>{t("features.common.date")}</TableHead>
              <TableHead>{t("features.common.stock")}</TableHead>
              <TableHead>{t("features.stocks.common.shares")}</TableHead>
              <TableHead>{t("features.stocks.common.sellAverage")}</TableHead>
              <TableHead>{t("features.stocks.common.costAverage")}</TableHead>
              <TableHead>{t("features.stocks.common.feeAndTax")}</TableHead>
              <TableHead>{t("features.stocks.common.realizedPL")}</TableHead>
              <TableHead>{t("features.stocks.common.returnRate")}</TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {filtered.map((r, i) => {
              const rateNum = Number(r.returnRate || 0);
              const plNum = Number(r.realizedPL || 0);
              return (
                <TableRow key={r.id || i}>
                  <TableCell className="tabular-nums">{r.date}</TableCell>
                  <TableCell>
                    <span className="inline-flex items-center gap-1.5">
                      <span className="rounded-full bg-[var(--surface-subtle)] px-2 py-0.5 text-[11px] font-semibold text-[var(--text-secondary)]">
                        {String(r.market || "TW").toUpperCase() === "US"
                          ? t("features.stocks.common.marketUs")
                          : t("features.stocks.common.marketTaiwan")}
                      </span>
                      <span className="font-semibold text-[var(--text)]">{r.symbol}</span>
                      <span className="text-[var(--text-secondary)]">{r.name}</span>
                    </span>
                  </TableCell>
                  <TableCell className="tabular-nums">
                    {Number(r.shares).toLocaleString(localeTag(locale))}
                  </TableCell>
                  <TableCell className="tabular-nums">
                    {fmtCurrency(r.sellPrice, r.currency, locale)}
                  </TableCell>
                  <TableCell className="tabular-nums">
                    {fmtCurrency(r.costPerShare || 0, r.currency, locale)}
                  </TableCell>
                  <TableCell className="tabular-nums">
                    {fmtCurrency(
                      r.feeAndTax ?? (r.fee || 0) + (r.tax || 0),
                      r.currency,
                      locale,
                    )}
                  </TableCell>
                  <TableCell className={`font-semibold tabular-nums ${plClass(plNum)}`}>
                    {fmtPL(r.realizedPL, locale, r.currency)}
                  </TableCell>
                  <TableCell>
                    <span
                      className={`inline-flex items-center gap-1 rounded-full px-2.5 py-0.5 text-xs font-semibold tabular-nums ${plBadgeClass(rateNum)}`}
                    >
                      {rateNum > 0 ? (
                        <TrendingUp size={12} aria-hidden="true" />
                      ) : rateNum < 0 ? (
                        <TrendingDown size={12} aria-hidden="true" />
                      ) : null}
                      {rateNum >= 0 ? "+" : ""}
                      {rateNum.toFixed(2)}%
                    </span>
                  </TableCell>
                </TableRow>
              );
            })}
          </TableBody>
        </Table>
      )}
    </div>
  );
}
