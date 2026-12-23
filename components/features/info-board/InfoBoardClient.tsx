'use client';

import { Fragment } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { KawaiiInfoBoardIcon, KawaiiNetCrownIcon } from '@/components/icons/KawaiiIcons';
import { LoadErrorState } from '@/components/ui/AsyncState';
import { TableScrollArea } from '@/components/ui/table';
import { useApiData } from '@/hooks/useApiData';
import { apiGetPersonal } from '@/lib/clientApi';
import type { BoardRow, BoardSection, BoardTone, FullMoonInfoBoardData } from '@/lib/fullMoonInfoBoard';
import { FULL_MOON_MONTHS, isFutureMonthIndex } from '@/lib/fullMoonInfoBoardCutoff';
import { localeTag } from '@/lib/i18n/localeTag';

const toneColors: Record<BoardTone, { background: string; ink: string }> = {
  asset: { background: 'var(--income-bg)', ink: 'var(--income)' },
  income: { background: 'var(--income-bg)', ink: 'var(--income)' },
  debt: { background: 'var(--expense-bg)', ink: 'var(--expense)' },
  investment: { background: 'var(--net-bg)', ink: 'var(--net)' },
  expense: { background: 'var(--expense-bg)', ink: 'var(--expense)' },
};

function sum(values: number[]) {
  return values.reduce((total, value) => total + value, 0);
}

function monthlyTotals(section: BoardSection) {
  return FULL_MOON_MONTHS.map((_, index) => section.rows.reduce((total, row) => total + (row.values[index] || 0), 0));
}

function change(values: number[], endIndex = values.length - 1) {
  return (values[endIndex] || 0) - (values[0] || 0);
}

function growth(values: number[], endIndex = values.length - 1) {
  const start = values[0];
  if (!start) return null;
  return change(values, endIndex) / start;
}

function formatMoney(value: number, locale: string, blankZero = true) {
  if (blankZero && value === 0) return '';
  return Math.round(value).toLocaleString(localeTag(locale));
}

function formatPercent(value: number | null) {
  if (value === null || !Number.isFinite(value)) return '0%';
  return `${Math.round(value * 100)}%`;
}

function rowTotal(row: BoardRow, section: BoardSection, visibleThroughMonthIndex: number) {
  return section.totalMode === 'change' ? change(row.values, visibleThroughMonthIndex) : sum(row.values);
}

function sectionTotal(section: BoardSection, visibleThroughMonthIndex: number) {
  const totals = monthlyTotals(section);
  return section.totalMode === 'change' ? change(totals, visibleThroughMonthIndex) : sum(totals);
}

function sectionPercent(section: BoardSection, visibleThroughMonthIndex: number) {
  if (section.totalMode === 'change') return growth(monthlyTotals(section), visibleThroughMonthIndex);
  return sectionTotal(section, visibleThroughMonthIndex) ? 1 : null;
}

function rowPercent(row: BoardRow, section: BoardSection, total: number, visibleThroughMonthIndex: number) {
  if (section.totalMode === 'change') return growth(row.values, visibleThroughMonthIndex);
  return total ? rowTotal(row, section, visibleThroughMonthIndex) / total : null;
}

function InfoBoardTable({ board, locale }: { board: FullMoonInfoBoardData; locale: string }) {
  const sections = board.sections;
  const assetTotals = monthlyTotals(sections[0]);
  const incomeTotals = monthlyTotals(sections[1]);
  const debtTotals = monthlyTotals(sections[2]);
  const expenseTotals = monthlyTotals(sections[3]);
  const netWorth = FULL_MOON_MONTHS.map((_, index) => assetTotals[index] + incomeTotals[index] - debtTotals[index] - expenseTotals[index]);
  const monthlyGrowth = netWorth.map((value, index) => {
    if (index === 0 || !netWorth[index - 1]) return null;
    return (value - netWorth[index - 1]) / netWorth[index - 1];
  });
  const isFutureMonth = (index: number) => isFutureMonthIndex(index, board.visibleThroughMonthIndex);

  return (
    <section
      className="overflow-hidden rounded-lg border"
      style={{ background: 'var(--surface-glass)', borderColor: 'var(--glass-border)', boxShadow: 'var(--shadow)' }}
    >
      <TableScrollArea label="滿月資訊版年度月表">
        <table
          aria-label="滿月資訊版年度月表"
          className="min-w-[1540px] border-collapse bg-[var(--surface)] text-xs leading-normal text-[var(--text)]"
        >
          <thead>
            <tr>
              <th colSpan={3} className="border border-[var(--border)] bg-[var(--surface-subtle)] px-3 py-2 text-left align-middle text-base font-bold text-[var(--text-secondary)]">
                <span className="block">【滿月記帳表】</span>
                <span className="block text-sm font-semibold">投資理財從關注自己的淨值開始</span>
              </th>
              <th colSpan={12} className="border border-[var(--border)] bg-[var(--primary-light-bg)] px-3 py-2 text-left align-middle text-lg font-bold text-[var(--text)]">
                {board.year}年
              </th>
              <th className="w-[136px] border border-[var(--border)] bg-[var(--surface-subtle)] px-2 py-2 text-left text-base font-bold">Total</th>
              <th className="w-[84px] border border-[var(--border)] bg-[var(--surface-subtle)] px-2 py-2 text-left text-base font-bold">%</th>
            </tr>
            <tr>
              <th className="w-[112px] border border-[var(--border)] bg-[var(--surface-subtle)] px-2 py-2 text-left font-bold text-[var(--text)]">分類</th>
              <th className="w-[96px] border border-[var(--border)] bg-[var(--surface-subtle)] px-2 py-2 text-left font-bold text-[var(--text)]">型態</th>
              <th className="w-[178px] border border-[var(--border)] bg-[var(--surface-subtle)] px-2 py-2 text-left font-bold text-[var(--text)]">項目</th>
              {FULL_MOON_MONTHS.map(month => (
                <th key={month} className="w-[86px] border border-[var(--border)] bg-[var(--surface-subtle)] px-2 py-2 text-left font-bold text-[var(--text)]">
                  {month}
                </th>
              ))}
              <th className="border border-[var(--border)] bg-[var(--surface-subtle)] px-2 py-2 text-left font-bold">Total</th>
              <th className="border border-[var(--border)] bg-[var(--surface-subtle)] px-2 py-2 text-left font-bold">%</th>
            </tr>
          </thead>
          <tbody>
            {sections.map(section => {
              const totals = monthlyTotals(section);
              const total = sectionTotal(section, board.visibleThroughMonthIndex);
              const sectionStyle = toneColors[section.tone];

              return (
                <Fragment key={section.title}>
                  {section.rows.map((row, rowIndex) => {
                    const rowTone = row.tone || section.tone;
                    const style = toneColors[rowTone];
                    const previousGroup = section.rows[rowIndex - 1]?.group;
                    const showGroup = row.group && row.group !== previousGroup;
                    const totalValue = rowTotal(row, section, board.visibleThroughMonthIndex);

                    return (
                      <tr key={`${section.title}-${row.group}-${row.item}`}>
                        <td className="h-7 border border-[var(--border)] px-2 py-1.5 align-top font-bold" style={{ background: style.background, color: style.ink }}>
                          {rowIndex === 0 ? section.title : ''}
                        </td>
                        <td className="h-7 border border-[var(--border)] px-2 py-1.5 align-top font-semibold" style={{ background: style.background, color: style.ink }}>
                          {showGroup ? row.group : ''}
                        </td>
                        <td className="h-7 border border-[var(--border)] px-2 py-1.5 align-top font-medium" style={{ background: style.background, color: style.ink }}>
                          {row.item}
                        </td>
                        {row.values.map((value, index) => (
                          <td key={`${row.item}-${FULL_MOON_MONTHS[index]}`} className="h-7 border border-[var(--border)] px-2 py-1.5 text-right align-middle tabular-nums">
                            {formatMoney(value, locale)}
                          </td>
                        ))}
                        <td className="h-7 border border-[var(--border)] px-2 py-1.5 text-right align-middle font-semibold tabular-nums" style={{ background: sectionStyle.background, color: sectionStyle.ink }}>
                          {formatMoney(totalValue, locale, false)}
                        </td>
                        <td className="h-7 border border-[var(--border)] px-2 py-1.5 text-right align-middle font-semibold tabular-nums" style={{ background: sectionStyle.background, color: sectionStyle.ink }}>
                          {formatPercent(rowPercent(row, section, total, board.visibleThroughMonthIndex))}
                        </td>
                      </tr>
                    );
                  })}
                  <tr>
                    <td colSpan={3} className="h-8 border border-[var(--border)] px-2 py-1.5 font-bold" style={{ background: sectionStyle.background, color: sectionStyle.ink }}>
                      {section.totalLabel}
                    </td>
                    {totals.map((value, index) => (
                      <td key={`${section.title}-total-${FULL_MOON_MONTHS[index]}`} className="h-8 border border-[var(--border)] px-2 py-1.5 text-right font-bold tabular-nums" style={{ background: sectionStyle.background, color: sectionStyle.ink }}>
                        {isFutureMonth(index) ? '' : formatMoney(value, locale, false)}
                      </td>
                    ))}
                    <td className="h-8 border border-[var(--border)] px-2 py-1.5 text-right font-bold tabular-nums" style={{ background: sectionStyle.background, color: sectionStyle.ink }}>
                      {formatMoney(total, locale, false)}
                    </td>
                    <td className="h-8 border border-[var(--border)] px-2 py-1.5 text-right font-bold tabular-nums" style={{ background: sectionStyle.background, color: sectionStyle.ink }}>
                      {formatPercent(sectionPercent(section, board.visibleThroughMonthIndex))}
                    </td>
                  </tr>
                </Fragment>
              );
            })}

            <tr>
              <td colSpan={3} className="h-12 border border-[var(--border)] bg-[var(--primary-light-bg)] px-2 py-2 align-top font-bold text-[var(--text)]">
                <span className="inline-flex items-center gap-1.5">
                  <KawaiiNetCrownIcon size={15} aria-hidden="true" />
                  <span>個人淨值</span>
                </span>
              </td>
              {netWorth.map((value, index) => (
                <td key={`net-${FULL_MOON_MONTHS[index]}`} className="h-12 border border-[var(--border)] bg-[var(--primary-light-bg)] px-2 py-2 text-right align-top font-bold tabular-nums text-[var(--text)]">
                  {isFutureMonth(index) ? '' : formatMoney(value, locale, false)}
                </td>
              ))}
              <td className="h-12 border border-[var(--border)] px-2 py-2 text-right align-top font-bold tabular-nums">
                {formatMoney(change(netWorth, board.visibleThroughMonthIndex), locale, false)}
              </td>
              <td className="h-12 border border-[var(--border)] px-2 py-2 text-right align-top font-bold tabular-nums">
                {formatPercent(growth(netWorth, board.visibleThroughMonthIndex))}
              </td>
            </tr>
            <tr>
              <td colSpan={3} className="h-9 border border-[var(--border)] bg-[var(--surface-subtle)] px-2 py-2 font-bold text-[var(--text)]">
                淨值月成長率(%)
              </td>
              {monthlyGrowth.map((value, index) => (
                <td key={`growth-${FULL_MOON_MONTHS[index]}`} className="h-9 border border-[var(--border)] bg-[var(--surface-subtle)] px-2 py-2 text-right font-semibold tabular-nums text-[var(--text)]">
                  {isFutureMonth(index) || value === null ? '' : formatPercent(value)}
                </td>
              ))}
              <td className="h-9 border border-[var(--border)] px-2 py-2" />
              <td className="h-9 border border-[var(--border)] px-2 py-2" />
            </tr>
          </tbody>
        </table>
      </TableScrollArea>
    </section>
  );
}

// 資訊看板一律是登入者本人的個人資料，切換到共享帳本時也不變。
async function loadBoard(): Promise<FullMoonInfoBoardData> {
  const { infoBoard } = await apiGetPersonal('/api/reports?include=infoBoard');
  return infoBoard;
}

export default function InfoBoardClient() {
  const { t, locale } = useT();
  const { data, error, reload } = useApiData(loadBoard);

  return (
    <div className="space-y-5" style={{ letterSpacing: 0 }}>
      <div className="page-header flex-row items-center gap-3">
        <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl" style={{ background: 'var(--primary-light-bg)' }} aria-hidden="true">
          <KawaiiInfoBoardIcon size={24} />
        </span>
        <div>
          <h1>滿月資訊版</h1>
          <p>{data ? `${data.year} 年度月表 · 依目前紀錄產生` : error ? '\u00a0' : t('common.loading')}</p>
        </div>
      </div>

      {error
        ? <LoadErrorState error={error} onRetry={reload} />
        : data
          ? <InfoBoardTable board={data} locale={locale} />
          : <div className="ui-skeleton h-[32rem] w-full rounded-lg" role="status" aria-busy="true" aria-label={t('common.loading')} />}
    </div>
  );
}
