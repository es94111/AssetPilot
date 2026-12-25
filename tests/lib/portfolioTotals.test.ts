import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { totalsOf, type Portfolio } from '../../components/features/stocks/shared/model.ts';

// 這份檔案是伺服器真的回傳的內容，由 server/internal/stocks/stockapi 的 TestPortfolioTotals 產生並核對。
type Case = { Name: string; Response: Portfolio & { portfolioSummary: { bookProfitTwd: number | null } } };
const cases: Case[] = JSON.parse(readFileSync(new URL('../../server/testdata/portfolio-totals.json', import.meta.url), 'utf8'));

for (const { Name, Response } of cases) {
  test('伺服器的合計和 totalsOf 完全相同：' + Name, () => {
    const summary = Response.portfolioSummary, totals = totalsOf(Response);
    assert.deepEqual(
      { book: summary.bookProfitTwd, realized: summary.realizedTwd, total: summary.totalReturnTwd, day: summary.dayChangeTwd, dayPercent: summary.dayChangePercent },
      { book: totals.book, realized: totals.realized, total: totals.total, day: totals.day, dayPercent: totals.dayPercent },
    );
  });
}

test('涵蓋不知道與知道的情況', () => {
  for (const key of ['bookProfitTwd', 'realizedTwd', 'totalReturnTwd', 'dayChangeTwd'] as const) {
    const values = cases.map((c) => c.Response.portfolioSummary[key]);
    assert.ok(values.includes(null) && values.some((value) => typeof value === 'number' && value !== 0), key);
  }
});
