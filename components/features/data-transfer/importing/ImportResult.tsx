'use client';

import { Download } from 'lucide-react';
import Link from 'next/link';
import { useState, type RefObject } from 'react';
import { useT } from '@/components/i18n/I18nProvider';
import { Button, buttonVariants } from '@/components/ui/button';
import type { CsvFile } from '@/lib/csvRows';
import { downloadCsv } from '../../transactions/list/exportCsv';
import { failedCsv } from './check';
import type { ModuleKey } from './modules';
import type { ImportReply, Issue } from './send';

const PREVIEW = 5;
const PLACES: Record<ModuleKey, [href: string, label: string]> = {
  transactions: ['/finance/transactions', 'ui.transfer.result.seeTransactions'], accounts: ['/finance/accounts', 'ui.transfer.result.seeAccounts'], categories: ['/finance/categories', 'ui.transfer.result.seeCategories'],
  stockTransactions: ['/stocks/portfolio', 'ui.transfer.result.seeStocks'], stockDividends: ['/stocks/dividends', 'ui.transfer.result.seeDividends'],
};

function Issues({ title, items, danger = false }: { title: string; items: Issue[]; danger?: boolean }) {
  const { t } = useT();
  const [all, setAll] = useState(false);
  const rest = items.length - PREVIEW;
  return (
    <div>
      <p className={danger ? 'type-row text-danger' : 'type-row'}>{title}</p>
      <div role="region" aria-label={title} tabIndex={all ? 0 : undefined} className={all ? 'max-h-72 overflow-y-auto pe-2' : undefined}>
        <ul className="type-body mt-1 grid grid-cols-1 gap-1 [overflow-wrap:anywhere]">
          {(all ? items : items.slice(0, PREVIEW)).map((item, index) => <li key={index}>{t('features.dataTransfer.rowIssue', { row: item.row || '?', reason: item.reason || item.type || title })}</li>)}
        </ul>
      </div>
      {rest > 0 && <Button type="button" variant="link" aria-expanded={all} className="px-0" onClick={() => setAll(!all)}>{all ? t('features.dataTransfer.fewerIssues', { count: PREVIEW }) : t('features.dataTransfer.moreIssues', { count: rest })}</Button>}
    </div>
  );
}

/** 一次匯入的結果。成功、略過與錯誤是三個不重疊的數字。沒有成功的可以下載回去改。 */
export default function ImportResult({ heading, reply, csv, name, module }: { heading: RefObject<HTMLHeadingElement | null>; reply: ImportReply; csv: CsvFile; name: string; module: ModuleKey }) {
  const { t } = useT();
  const { errors, warnings, created } = reply;
  const [href, label] = PLACES[module];
  return (
    <section aria-labelledby="transfer-result" className="grid grid-cols-1 gap-4 border-t border-line pt-4">
      <div>
        <h3 ref={heading} id="transfer-result" tabIndex={-1} className="type-section outline-none [overflow-wrap:anywhere]">{t('features.dataTransfer.messages.importComplete', { name })}</h3>
        <div role="status" className="type-body mt-2 grid grid-cols-1 gap-1 tabular-nums">
          <p className="font-semibold">{t('features.dataTransfer.imported', { count: reply.imported })}</p>
          <p className="text-text2">{t('features.dataTransfer.skipped', { count: Math.max(0, reply.skipped - errors.length) })}</p>
          <p className={errors.length ? 'font-semibold text-danger' : 'text-text2'}>{t('features.dataTransfer.errorCount', { count: errors.length })}</p>
        </div>
        {!!created?.categories?.length && <p className="type-body mt-2 [overflow-wrap:anywhere]">{t('features.dataTransfer.createdCategories', { items: created.categories.join('、') })}</p>}
        {!!created?.accounts?.length && <p className="type-body mt-1 [overflow-wrap:anywhere]">{t('features.dataTransfer.createdAccounts', { items: created.accounts.join('、') })}</p>}
      </div>
      {errors.length > 0 && <Issues title={t('features.dataTransfer.error')} items={errors} danger />}
      {errors.length > 0 && (
        <div>
          <Button type="button" variant="outline" onClick={() => downloadCsv(failedCsv(csv, errors, t('ui.transfer.result.reasonColumn')), `${name.replace(/\.[^.]+$/, '')}-${t('ui.transfer.result.failedName')}.csv`)}><Download aria-hidden="true" strokeWidth={1.75} />{t('ui.transfer.result.download', { count: errors.length })}</Button>
          <p className="type-sub mt-1.5 text-text2">{t('ui.transfer.result.downloadHint')}</p>
        </div>
      )}
      {warnings.length > 0 && <Issues title={t('features.dataTransfer.warning')} items={warnings} />}
      {reply.imported > 0 && <div><Link href={href} className={buttonVariants({ variant: 'outline' })}>{t(label)}</Link></div>}
    </section>
  );
}
