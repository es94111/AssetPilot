'use client';

import { useT } from '@/components/i18n/I18nProvider';
import { useHideAmounts } from '@/lib/displayPreferences';
import type { Checked } from './check';
import { read, type Row } from './mapping';
import { isMoney, type ModuleRule } from './modules';

const SHOWN = 5;

/** 匯入以前：會新增幾筆、略過幾筆與原因、會多出哪些帳戶與分類，再加上前五筆。 */
export function ImportPreview({ module, rows, checked, counting, known, short, unused }: { module: ModuleRule; rows: readonly Row[]; checked: Checked; counting: boolean; known: boolean; /** 比標題少幾格的列 */ short: readonly number[]; /** 沒有用到的欄位 */ unused: readonly string[] }) {
  const { t } = useT();
  const [hidden] = useHideAmounts();
  const { fresh, skipped, problems, accounts, categories } = checked;
  const fields = module.fields.filter((field) => rows.slice(0, SHOWN).some((row) => read(module, row, field.key))).slice(0, 6);
  const label = (name: string) => (/^#\d+$/.test(name) ? t('ui.reconcile.format.nth', { number: name.slice(1) }) : name);
  const names = (items: string[]) => items.slice(0, 5).join('、') + (items.length > 5 ? t('ui.transfer.preview.andMore', { count: items.length }) : '');
  return (
    <section aria-labelledby="transfer-preview" className="border-t border-line pt-4">
      <h3 id="transfer-preview" className="type-section" aria-live="polite">{counting ? t('ui.transfer.preview.counting') : fresh ? t('ui.transfer.preview.title', { count: fresh }) : t('ui.transfer.preview.nothing')}</h3>
      <ul className="type-body mt-1 grid grid-cols-1 gap-1 text-text2">
        {!counting && skipped > 0 && <li>{t('ui.transfer.preview.skipped', { count: skipped })}</li>}
        {!counting && !known && <li>{t('ui.transfer.preview.unknown')}</li>}
        {accounts.length > 0 && <li>{t('ui.transfer.preview.accounts', { count: accounts.length, names: names(accounts) })}</li>}
        {categories.length > 0 && <li>{t('ui.transfer.preview.categories', { count: categories.length, names: names(categories) })}</li>}
        {short.length > 0 && <li>{t('ui.transfer.preview.short', { count: short.length, rows: names(short.map(String)) })}</li>}
        {unused.length > 0 && <li className="[overflow-wrap:anywhere]">{t('ui.transfer.preview.unused', { names: names(unused.map(label)) })}</li>}
      </ul>
      {problems.length > 0 && (
        <div className="mt-3 rounded-control bg-warn-soft px-3.5 py-3 forced-colors:border">
          <p className="type-row">{t('ui.transfer.preview.problems', { count: problems.length })}</p>
          <ul className="type-body mt-1 grid grid-cols-1 gap-0.5">
            {problems.slice(0, SHOWN).map(({ row, problem }) => <li key={row}>{t('ui.transfer.preview.row', { row, reason: t(`ui.transfer.problem.${problem}`) })}</li>)}
            {problems.length > SHOWN && <li>{t('ui.transfer.preview.moreRows', { count: problems.length - SHOWN })}</li>}
          </ul>
          <p className="type-sub mt-2 text-text2">{t('ui.transfer.preview.problemsHint')}</p>
        </div>
      )}
      <div className="tr-table" role="region" tabIndex={0} aria-label={t('ui.transfer.preview.sample')}>
        <table>
          <caption className="type-sub pb-1.5 text-start text-text2">{t('ui.transfer.preview.sample')}</caption>
          <thead><tr>{fields.map((field) => <th key={field.key} scope="col">{field.names[0]}</th>)}</tr></thead>
          <tbody>{rows.slice(0, SHOWN).map((row, index) => <tr key={index}>{fields.map((field) => <td key={field.key}>{hidden && isMoney(field.key) && read(module, row, field.key) ? '•••••' : read(module, row, field.key)}</td>)}</tr>)}</tbody>
        </table>
      </div>
    </section>
  );
}
