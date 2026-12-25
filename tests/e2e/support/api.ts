// tests/e2e/support/api.ts — 以登入中的身分直接呼叫 API，準備或核對資料
//
// 不經過頁面，所以不會被 page.route() 攔截，也不會觸發 page 的 request 事件。
import type { Page } from '@playwright/test';
import { ledgerDataOwner, query } from './db';

export async function callApi<Result>(page: Page, method: 'GET' | 'POST' | 'PUT' | 'PATCH' | 'DELETE', path: string, data?: unknown): Promise<Result> {
  const { origin } = new URL(process.env.E2E_BASE_URL!);
  const response = await page.request.fetch(path, { method, data, headers: { Origin: origin } });
  if (!response.ok()) throw new Error(`${method} ${path} 回應 ${response.status()}：${await response.text()}`);
  return await response.json() as Result;
}

export async function createSharedLedger(page: Page, name: string, timezone?: string): Promise<{ id: string; dataOwner: string }> {
  const { id } = await callApi<{ id: string }>(page, 'POST', '/api/ledgers', { name });
  if (timezone) await query('UPDATE financial_ledgers SET timezone = $2 WHERE id = $1', [id, timezone]);
  return { id, dataOwner: (await ledgerDataOwner(id))! };
}

export interface InvoiceDetail {
  id: string;
  voucherAmount: number | null;
  items: { id: string; categoryId: string | null; manualAmount: number | null }[];
}
export const getInvoice = (page: Page, id: string) => callApi<InvoiceDetail>(page, 'GET', `/api/invoices/${id}`);
export const updateInvoice = (page: Page, id: string, change: unknown) => callApi<InvoiceDetail>(page, 'PATCH', `/api/invoices/${id}`, change);

/** 發票平時由外部服務匯入，測試直接寫入已匯入的結果。 */
export async function importInvoice(userId: string, invoice: {
  number: string; issueDate: string; seller: string; total: number;
  items: { name: string; quantity: string; unitPrice: string; subtotal: string }[];
}): Promise<string> {
  const id = `${userId}-invoice`;
  await query(
    `INSERT INTO expense_invoices (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, details_discount_total, allocation_method)
     VALUES ($1, $2, $3, $4, $5, '11512', $6, '', $7, '0', 'proportional')`,
    [id, userId, invoice.number, invoice.issueDate, `${invoice.issueDate}T13:00:00+08:00`, invoice.seller, invoice.total]);
  for (const [position, item] of invoice.items.entries()) {
    await query(
      `INSERT INTO expense_invoice_items (id, user_id, invoice_id, position, name, quantity, unit_price, subtotal, adjusted_subtotal)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $8)`,
      [`${id}-${position}`, userId, id, position, item.name, item.quantity, item.unitPrice, item.subtotal]);
  }
  return id;
}
