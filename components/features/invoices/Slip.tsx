'use client';

import { useMemo } from 'react';
import { Money } from '@/components/ui/Money';
import type { InvoiceDetail } from '@/types/api';
import { numberText } from './model';
import { useWords } from './useWords';

/** 發票的內容，和交易明細裡的收據同一個樣子。這裡只給人看，改分類在下面的「付款與品項分類」。 */
export function InvoiceSlip({ detail, categories }: { detail: InvoiceDetail; categories: { id: string; name: string }[] | null }) {
  const { t } = useWords();
  const names = useMemo(() => new Map(categories?.map((category) => [category.id, category.name])), [categories]);
  const paidLess = detail.paidAmount !== null && detail.paidAmount !== detail.invoiceTotal;
  const voucher = Number(detail.voucherAmount) > 0;
  return (
    <section className="tx-slip inv-slip" aria-label={t('ui.tx.invoice.title')}>
      <header><h4>{t('ui.tx.invoice.title')}</h4><span>{numberText(detail.invoiceNumber)}</span></header>
      <ul>
        {detail.items.map((item) => {
          const quantity = Number(item.quantity);
          return (
            <li key={item.id}>
              <div className="tx-slip-line">
                <span>{item.name}{quantity > 1 && <small> × {quantity}{item.unitPrice !== null && <> @<Money value={item.unitPrice} /></>}</small>}</span>
                <b>{item.subtotal === null ? '—' : <Money value={item.subtotal} />}</b>
              </div>
              {(item.categoryId || (paidLess && item.netAmount !== null)) && (
                <div className="tx-slip-line is-sub">
                  <span>{item.categoryId && (names.get(item.categoryId) ?? t('ui.tx.chosenCategory'))}</span>
                  {paidLess && item.netAmount !== null && <span>{t('ui.tx.invoice.netPaid')} <Money value={item.netAmount} /></span>}
                </div>
              )}
            </li>
          );
        })}
      </ul>
      {detail.items.length === 0 && <p className="type-body py-1 text-text2">{t('features.invoices.noItems')}</p>}
      <dl>
        <div><dt>{t('ui.tx.invoice.total', { count: detail.items.length })}</dt><dd><Money value={detail.invoiceTotal} /></dd></div>
        {paidLess && <div><dt>{t('ui.tx.invoice.paid')}</dt><dd><Money value={detail.paidAmount} /></dd></div>}
        {voucher && <div><dt>{t('ui.tx.invoice.voucher')}</dt><dd><Money value={detail.voucherAmount} /></dd></div>}
      </dl>
    </section>
  );
}
