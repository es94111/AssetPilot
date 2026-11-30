"use client";

import { ChevronLeft, ChevronRight } from "lucide-react";
import { useRouter, useSearchParams } from "next/navigation";
import { KawaiiCalendarSakuraIcon } from "@/components/icons/KawaiiIcons";
import { useT } from "@/components/i18n/I18nProvider";
import { localeTag } from "@/lib/i18n/localeTag";

function currentMonth() {
  const now = new Date();
  return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}`;
}

function normalizeMonth(value: string | null) {
  return value && /^\d{4}-\d{2}$/.test(value) ? value : currentMonth();
}

function shiftMonth(value: string, delta: number) {
  const [year, month] = value.split("-").map(Number);
  const next = new Date(year, month - 1 + delta, 1);
  return `${next.getFullYear()}-${String(next.getMonth() + 1).padStart(2, "0")}`;
}

function displayMonth(value: string, locale: string) {
  const [year, month] = value.split("-").map(Number);
  return new Intl.DateTimeFormat(localeTag(locale), {
    year: "numeric",
    month: "long",
  }).format(new Date(year, month - 1, 1));
}

export function DashboardFilters() {
  const router = useRouter();
  const searchParams = useSearchParams();
  const { locale, t } = useT();
  const selectedMonth = normalizeMonth(searchParams.get("month"));
  const thisMonth = currentMonth();

  function navigateToMonth(month: string) {
    const params = new URLSearchParams(searchParams);
    if (month === thisMonth) {
      params.delete("month");
    } else {
      params.set("month", month);
    }
    const query = params.toString();
    router.push(query ? `/dashboard?${query}` : "/dashboard");
  }

  return (
    <div className="flex flex-wrap items-center gap-2" role="group" aria-label={t("dashboard.filters.currentMonth")}>
      <button
        type="button"
        onClick={() => navigateToMonth(shiftMonth(selectedMonth, -1))}
        className="inline-flex h-11 w-11 items-center justify-center rounded-2xl border transition-colors hover:bg-[var(--surface-hover)]"
        style={{ borderColor: "var(--border)", background: "var(--surface)", color: "var(--text-secondary)" }}
        title={t("dashboard.filters.previousMonth")}
        aria-label={t("dashboard.filters.previousMonth")}
      >
        <ChevronLeft size={18} aria-hidden="true" />
      </button>
      <div
        className="inline-flex h-11 min-w-44 items-center justify-center gap-2 rounded-2xl border px-4 text-sm font-semibold tabular-nums shadow-xs"
        style={{ borderColor: "var(--border)", background: "var(--surface)", color: "var(--text)" }}
      >
        <KawaiiCalendarSakuraIcon size={18} aria-hidden="true" />
        <span>{displayMonth(selectedMonth, locale)}</span>
      </div>
      <button
        type="button"
        onClick={() => navigateToMonth(shiftMonth(selectedMonth, 1))}
        className="inline-flex h-11 w-11 items-center justify-center rounded-2xl border transition-colors hover:bg-[var(--surface-hover)]"
        style={{ borderColor: "var(--border)", background: "var(--surface)", color: "var(--text-secondary)" }}
        title={t("dashboard.filters.nextMonth")}
        aria-label={t("dashboard.filters.nextMonth")}
      >
        <ChevronRight size={18} aria-hidden="true" />
      </button>
      {selectedMonth !== thisMonth && (
        <button
          type="button"
          onClick={() => navigateToMonth(thisMonth)}
          className="h-11 rounded-2xl border px-3.5 text-sm font-medium transition-colors hover:bg-[var(--primary-light-bg)]"
          style={{ borderColor: "var(--border)", background: "var(--surface)", color: "var(--primary)" }}
        >
          {t("dashboard.filters.currentMonth")}
        </button>
      )}
    </div>
  );
}
