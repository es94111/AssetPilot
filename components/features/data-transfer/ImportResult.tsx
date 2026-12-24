'use client';

import { useState } from 'react';
import { useT } from '@/components/i18n/I18nProvider';

type Issue = { row?: number; reason?: string; type?: string };

export type CsvImportResult = {
  imported?: number;
  /** 沒有寫入的全部筆數，包含錯誤。畫面要分開顯示。 */
  skipped?: number;
  errors?: Issue[];
  warnings?: Issue[];
  created?: { categories?: string[]; accounts?: string[] };
  /** 匯入沒有完成的原因與下一步。有值時沒有其他欄位。 */
  failure?: string;
};

const PREVIEW = 5;

function Issues({ title, items, danger = false }: { title: string; items: Issue[]; danger?: boolean }) {
  const { t } = useT();
  const [all, setAll] = useState(false);
  const rest = items.length - PREVIEW;
  return (
    <div className="space-y-1">
      <p className={danger ? 'font-medium text-[var(--danger)]' : 'font-medium'}>{title}</p>
      <div role="region" aria-label={title} tabIndex={all ? 0 : undefined} className={all ? 'max-h-72 overflow-y-auto pr-2' : undefined}>
        <ul className={`list-disc pl-5 space-y-1 break-words ${danger ? 'text-[var(--danger)]' : ''}`}>
          {(all ? items : items.slice(0, PREVIEW)).map((item, index) => (
            <li key={index}>{t('features.dataTransfer.rowIssue', { row: item.row || '?', reason: item.reason || item.type || title })}</li>
          ))}
        </ul>
      </div>
      {rest > 0 && (
        <button type="button" aria-expanded={all} onClick={() => setAll(!all)} className="text-sm font-medium text-[var(--primary)] underline underline-offset-2">
          {all ? t('features.dataTransfer.fewerIssues', { count: PREVIEW }) : t('features.dataTransfer.moreIssues', { count: rest })}
        </button>
      )}
    </div>
  );
}

/** 一次 CSV 匯入的結果。成功、略過與錯誤是三個不重疊的數字。 */
export default function ImportResult({ result }: { result: CsvImportResult }) {
  const { t } = useT();
  const box = 'rounded-xl border p-4 text-sm';
  if (result.failure) {
    return <div role="alert" className={`${box} border-[var(--danger)]/30 bg-[var(--danger-bg)] text-[var(--danger)]`}>{result.failure}</div>;
  }
  const { errors = [], warnings = [], created } = result;
  return (
    <div className={`${box} border-[var(--border)] bg-[var(--surface-subtle)] space-y-2 text-[var(--text)]`}>
      <div role="status" className="tabular-nums space-y-1">
        <p>{t('features.dataTransfer.imported', { count: result.imported ?? 0 })}</p>
        <p>{t('features.dataTransfer.skipped', { count: Math.max(0, (result.skipped ?? 0) - errors.length) })}</p>
        <p className={errors.length > 0 ? 'text-[var(--danger)]' : undefined}>{t('features.dataTransfer.errorCount', { count: errors.length })}</p>
      </div>
      {!!created?.categories?.length && <p>{t('features.dataTransfer.createdCategories', { items: created.categories.join(', ') })}</p>}
      {!!created?.accounts?.length && <p>{t('features.dataTransfer.createdAccounts', { items: created.accounts.join(', ') })}</p>}
      {warnings.length > 0 && <Issues title={t('features.dataTransfer.warning')} items={warnings} />}
      {errors.length > 0 && <Issues title={t('features.dataTransfer.error')} items={errors} danger />}
    </div>
  );
}
