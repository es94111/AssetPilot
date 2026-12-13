import Decimal from 'decimal.js';
import { getDB, queryAll, queryOne, readPostgresSnapshot } from './db';
import { uid } from './userDefaults';
import {
  allocateInvoiceAmounts,
  invoiceItemsCoverTotal,
  InvoiceError,
  isInvoiceAllocationMethod,
  isTwdAmount,
  type InvoiceAllocationMethod,
  type InvoiceAllocationStatus,
  type InvoiceBindingStatus,
  type InvoiceMatchReason,
} from './invoiceCore';
import type { InvosInvoice } from './invosProvider';

type InvoiceRow = {
  id: string;
  invoice_number: string;
  issue_date: string;
  issued_at: string;
  period: string;
  seller_name: string;
  seller_id: string;
  invoice_total: string | number;
  details_discount_total: string;
  transaction_id: string | null;
  bound_amount: string | number | null;
  paid_amount: string | number | null;
  voucher_amount: string | number | null;
  fully_voucher_covered: boolean;
  allocation_method: InvoiceAllocationMethod;
  auto_match_blocked: boolean;
  expense_count: string | number;
  invoice_count: string | number;
};

type ItemRow = {
  id: string;
  position: number;
  name: string;
  quantity: string | null;
  unit_price: string | null;
  subtotal: string;
  adjusted_subtotal: string;
  category_id: string | null;
  manual_amount: string | number | null;
};

const INVOICE_SELECT = `
  SELECT i.*, t.amount AS paid_amount,
    CASE WHEN i.transaction_id IS NULL AND NOT i.auto_match_blocked AND NOT i.fully_voucher_covered THEN (
      SELECT COUNT(*) FROM transactions e
      WHERE e.user_id = i.user_id AND e.type = 'expense' AND e.currency = 'TWD'
        AND COALESCE(e.is_fx_fee, 0) = 0 AND e.amount > 0
        AND e.date = i.issue_date AND e.amount = i.invoice_total
        AND NOT EXISTS (SELECT 1 FROM expense_invoices used WHERE used.transaction_id = e.id)
    ) ELSE 0 END AS expense_count,
    CASE WHEN i.transaction_id IS NULL AND NOT i.auto_match_blocked AND NOT i.fully_voucher_covered THEN (
      SELECT COUNT(*) FROM expense_invoices peer
      WHERE peer.user_id = i.user_id AND peer.transaction_id IS NULL
        AND NOT peer.fully_voucher_covered AND peer.issue_date = i.issue_date AND peer.invoice_total = i.invoice_total
    ) ELSE 0 END AS invoice_count
  FROM expense_invoices i
  LEFT JOIN transactions t ON t.id = i.transaction_id AND t.user_id = i.user_id
    AND t.type = 'expense' AND t.currency = 'TWD' AND COALESCE(t.is_fx_fee, 0) = 0
`;

function nullableAmount(value: string | number | null): number | null {
  return value === null ? null : Number(value);
}

function matchReason(row: InvoiceRow): InvoiceMatchReason | null {
  if (row.transaction_id) return null;
  if (row.fully_voucher_covered) return 'fully_covered';
  if (row.auto_match_blocked) return 'released';
  if (Number(row.expense_count) === 0) return 'no_match';
  if (Number(row.expense_count) > 1 || Number(row.invoice_count) > 1) return 'multiple_matches';
  return 'pending';
}

function serializeInvoice(row: InvoiceRow) {
  const bindingStatus: InvoiceBindingStatus = row.transaction_id ? 'linked' : 'unlinked';
  const invoiceTotal = Number(row.invoice_total);
  const voucherAmount = nullableAmount(row.voucher_amount);
  const zeroPayment = row.transaction_id === null && (row.fully_voucher_covered || invoiceTotal === 0);
  return {
    id: row.id,
    invoiceNumber: row.invoice_number,
    issueDate: row.issue_date,
    issuedAt: row.issued_at,
    period: row.period,
    sellerName: row.seller_name,
    sellerId: row.seller_id,
    currency: 'TWD' as const,
    invoiceTotal,
    transactionId: row.transaction_id,
    paidAmount: zeroPayment ? 0 : nullableAmount(row.paid_amount),
    voucherAmount,
    fullyVoucherCovered: row.fully_voucher_covered,
    bindingStatus,
    matchReason: matchReason(row),
    allocationMethod: row.allocation_method,
  };
}

function getInvoiceRow(userId: string, invoiceId: string): InvoiceRow {
  const row = queryOne(INVOICE_SELECT + ' WHERE i.user_id = ? AND i.id = ?', [userId, invoiceId]);
  if (!row) throw new InvoiceError('找不到這張發票', 404, 'NotFound');
  return row as unknown as InvoiceRow;
}

function getItemRows(userId: string, invoiceId: string): ItemRow[] {
  return queryAll(
    'SELECT * FROM expense_invoice_items WHERE user_id = ? AND invoice_id = ? ORDER BY position',
    [userId, invoiceId],
  ) as unknown as ItemRow[];
}

type AllocationInput = Pick<InvoiceRow, 'transaction_id' | 'paid_amount' | 'bound_amount' | 'allocation_method'
  | 'invoice_total' | 'details_discount_total'>;

function effectiveAllocation(invoice: AllocationInput, items: ItemRow[]): {
  status: InvoiceAllocationStatus;
  itemAmounts: number[];
  unallocatedAmount: number;
} {
  const empty = { itemAmounts: [], unallocatedAmount: 0 };
  if (!invoice.transaction_id) return { status: 'unlinked', ...empty };
  if (items.length === 0) return { status: 'no_items', ...empty };

  const paid = nullableAmount(invoice.paid_amount);
  if (!isTwdAmount(paid) || paid !== nullableAmount(invoice.bound_amount)) return { status: 'pending', ...empty };
  if (invoice.allocation_method === 'proportional') {
    if (items.some((item) => !item.adjusted_subtotal)) return { status: 'pending', ...empty };
    const allocation = allocateInvoiceAmounts(items.map((item) => ({
      subtotal: item.subtotal,
      adjustedSubtotal: item.adjusted_subtotal,
    })), paid, Number(invoice.invoice_total), invoice.details_discount_total);
    return allocation.unallocatedAmount > 0
      ? { status: 'pending', itemAmounts: [], unallocatedAmount: allocation.unallocatedAmount }
      : { status: 'ready', ...allocation };
  }

  const amounts = items.map((item) => nullableAmount(item.manual_amount));
  if (!amounts.every(isTwdAmount) || amounts.reduce((sum, amount) => sum + amount, 0) !== paid) {
    return { status: 'pending', ...empty };
  }
  const subtotals = items.map((item) => item.subtotal);
  if (subtotals.every(Boolean)
    && !invoiceItemsCoverTotal(subtotals, Number(invoice.invoice_total), invoice.details_discount_total)) {
    return { status: 'pending', itemAmounts: [], unallocatedAmount: paid };
  }
  return { status: 'ready', itemAmounts: amounts, unallocatedAmount: 0 };
}

export function getInvoiceDetail(userId: string, invoiceId: string) {
  return readPostgresSnapshot(() => {
    const row = getInvoiceRow(userId, invoiceId);
    const items = getItemRows(userId, invoiceId);
    const invoice = serializeInvoice(row);
    const allocation = row.transaction_id === null && invoice.paidAmount === 0 && items.length > 0
      ? { status: 'ready' as const, itemAmounts: items.map(() => 0), unallocatedAmount: 0 }
      : effectiveAllocation(row, items);
    return {
      ...invoice,
      allocationStatus: allocation.status,
      unallocatedAmount: allocation.unallocatedAmount,
      items: items.map((item, index) => ({
        id: item.id,
        name: item.name,
        quantity: item.quantity,
        unitPrice: item.unit_price,
        subtotal: item.subtotal || null,
        adjustedSubtotal: item.adjusted_subtotal || null,
        categoryId: item.category_id,
        manualAmount: nullableAmount(item.manual_amount),
        netAmount: allocation.itemAmounts[index] ?? null,
      })),
    };
  });
}

export type InvoiceDetail = ReturnType<typeof getInvoiceDetail>;

export function listInvoices(userId: string, status: InvoiceBindingStatus | null, page: number, limit: number) {
  return readPostgresSnapshot(() => {
    const counts = queryOne(`
      SELECT COUNT(*) AS total, COUNT(*) FILTER (WHERE transaction_id IS NULL) AS unlinked
      FROM expense_invoices WHERE user_id = ?
    `, [userId]);
    const total = Number(counts?.total ?? 0);
    const unlinked = Number(counts?.unlinked ?? 0);
    const linked = total - unlinked;
    const condition = status === 'linked' ? ' AND i.transaction_id IS NOT NULL'
      : status === 'unlinked' ? ' AND i.transaction_id IS NULL' : '';
    const rows = queryAll(
      INVOICE_SELECT + ' WHERE i.user_id = ?' + condition +
        ' ORDER BY i.issue_date DESC, i.issued_at DESC, i.id DESC LIMIT ? OFFSET ?',
      [userId, limit, (page - 1) * limit],
    ) as unknown as InvoiceRow[];
    return { invoices: rows.map(serializeInvoice), counts: { total, linked, unlinked }, page, limit };
  });
}

export type InvoiceList = ReturnType<typeof listInvoices>;

export function getInvoiceAllocationMethod(userId: string): InvoiceAllocationMethod {
  const current = queryOne('SELECT invoice_allocation_method FROM user_settings WHERE user_id = ?', [userId]);
  const method = current?.invoice_allocation_method;
  return isInvoiceAllocationMethod(method) ? method : 'proportional';
}

const invoiceLockKey = "hashtextextended('assetpilot:expense-invoices:' || ?, 0)";

export function lockInvoiceChanges(userId: string): void {
  getDB().run(`SELECT pg_advisory_xact_lock(${invoiceLockKey})`, [userId]);
}

// Multi-row deletes lock their full set before the per-ledger lock. Invoice writers
// use SKIP LOCKED when choosing transactions, so they can never wait in reverse.
export function lockInvoiceTransactionDeletion(userId: string, transactionIds?: string[]): void {
  if (transactionIds?.length === 0) return;
  const predicate = transactionIds ? ' AND id IN (' + transactionIds.map(() => '?').join(', ') + ')' : '';
  getDB().run('SELECT id FROM transactions WHERE user_id = ?' + predicate + ' ORDER BY id FOR UPDATE',
    [userId, ...(transactionIds ?? [])]);
  lockInvoiceChanges(userId);
}

function inInvoiceTransaction<T>(work: () => T): T {
  const db = getDB();
  db.run('BEGIN');
  try {
    const result = work();
    db.run('COMMIT');
    return result;
  } catch (error) {
    db.run('ROLLBACK');
    throw error;
  }
}

export function writeInvoices<T>(userId: string, work: () => T): T {
  return inInvoiceTransaction(() => {
    lockInvoiceChanges(userId);
    return work();
  });
}

// PostgreSQL records a retry when it skips a locked candidate. A rollback has no matching trigger.
export function retryPendingInvoiceMatches(): void {
  const ledgers = queryAll(`
    SELECT user_id FROM expense_invoices WHERE retry_match_at IS NOT NULL AND transaction_id IS NULL
    GROUP BY user_id ORDER BY MIN(retry_match_at), user_id LIMIT 25
  `);
  for (const row of ledgers) {
    const userId = String(row.user_id);
    inInvoiceTransaction(() => {
      const lock = queryOne(`SELECT pg_try_advisory_xact_lock(${invoiceLockKey})::int AS acquired`, [userId]);
      if (Number(lock?.acquired) === 1) queryOne('SELECT match_expense_invoices(?) AS count', [userId]);
    });
  }
}

export function setInvoiceAllocationMethod(userId: string, method: InvoiceAllocationMethod): void {
  getDB().run(`
    INSERT INTO user_settings (user_id, invoice_allocation_method, updated_at) VALUES (?, ?, ?)
    ON CONFLICT (user_id) DO UPDATE SET invoice_allocation_method = EXCLUDED.invoice_allocation_method,
      updated_at = EXCLUDED.updated_at
  `, [userId, method, Date.now()]);
}

function mergeInvoiceItems(userId: string, invoiceId: string, storedDiscountTotal: string, invoice: InvosInvoice): void {
  const db = getDB();
  const incoming = invoice.items;
  const existing = incoming.length ? getItemRows(userId, invoiceId) : [];
  for (const [position, item] of existing.entries()) {
    const add = incoming[position];
    if (item.position !== position || !add || item.name !== add.name
      || (item.quantity && add.quantity && item.quantity !== add.quantity)
      || (item.unit_price && add.unitPrice && item.unit_price !== add.unitPrice)
      || (item.subtotal && add.subtotal && item.subtotal !== add.subtotal)) return;
  }

  const detailsDiscountTotal = Decimal.max(storedDiscountTotal, invoice.detailsDiscountTotal);
  if (detailsDiscountTotal.gt(storedDiscountTotal)) {
    db.run('UPDATE expense_invoices SET details_discount_total = ? WHERE user_id = ? AND id = ?',
      [detailsDiscountTotal.toFixed(), userId, invoiceId]);
  }
  if (incoming.length === 0) return;

  const mergedSubtotals = incoming.map((item, index) => {
    const known = existing[index]?.adjusted_subtotal;
    if (!known || !item.adjustedSubtotal) return known || item.adjustedSubtotal;
    return Decimal.min(known, item.adjustedSubtotal).toFixed();
  });
  const mergedDiscount = incoming.reduce((sum, item, index) => {
    const gross = item.subtotal || existing[index]?.subtotal;
    const adjusted = mergedSubtotals[index];
    return gross && adjusted ? sum.plus(new Decimal(gross).minus(adjusted)) : sum;
  }, new Decimal(0));
  // Preserve acquired item links across incomplete responses without applying more than the receipt's known discount.
  const canCombineDiscounts = mergedDiscount.lte(detailsDiscountTotal);
  for (const [position, item] of incoming.entries()) {
    const current = existing[position];
    const adjustedSubtotal = canCombineDiscounts
      ? mergedSubtotals[position]
      : current?.adjusted_subtotal || item.subtotal;
    if (!current) {
      db.run(`
        INSERT INTO expense_invoice_items (
          id, user_id, invoice_id, position, name, quantity, unit_price, subtotal, adjusted_subtotal
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      `, [uid(), userId, invoiceId, position, item.name, item.quantity, item.unitPrice, item.subtotal, adjustedSubtotal]);
      continue;
    }
    const quantity = current.quantity ?? item.quantity;
    const unitPrice = current.unit_price ?? item.unitPrice;
    const subtotal = current.subtotal || item.subtotal;
    if (quantity === current.quantity && unitPrice === current.unit_price
      && subtotal === current.subtotal && adjustedSubtotal === current.adjusted_subtotal) continue;
    db.run(`
      UPDATE expense_invoice_items SET quantity = ?, unit_price = ?, subtotal = ?, adjusted_subtotal = ?
      WHERE user_id = ? AND id = ?
    `, [quantity, unitPrice, subtotal, adjustedSubtotal, userId, current.id]);
  }
}

export function importInvoices(userId: string, period: string, source: InvosInvoice[]) {
  const db = getDB();
  const allocationMethod = getInvoiceAllocationMethod(userId);
  let imported = 0;
  for (const invoice of source) {
    const id = uid();
    db.run(`
      INSERT INTO expense_invoices
        (id, user_id, invoice_number, issue_date, issued_at, period, seller_name, seller_id, invoice_total, allocation_method)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT (user_id, invoice_number, issue_date) DO NOTHING
    `, [
      id, userId, invoice.invoiceNumber, invoice.issueDate, invoice.issuedAt,
      period, invoice.sellerName, invoice.sellerId, invoice.invoiceTotal, allocationMethod,
    ]);
    const inserted = db.getRowsModified() > 0;
    if (inserted) imported += 1;
    if (invoice.items.length === 0 && invoice.detailsDiscountTotal === '0') continue;

    // Backfill only a matching prefix of supplied lines. Existing edits stay on their original item IDs.
    const target = inserted ? { id, details_discount_total: '0' } : queryOne(`
      SELECT id, details_discount_total FROM expense_invoices
      WHERE user_id = ? AND invoice_number = ? AND issue_date = ? AND invoice_total = ?
    `, [userId, invoice.invoiceNumber, invoice.issueDate, invoice.invoiceTotal]);
    if (target?.id) mergeInvoiceItems(userId, String(target.id), String(target.details_discount_total), invoice);
  }
  const matched = Number(queryOne('SELECT match_expense_invoices(?) AS count', [userId])?.count ?? 0);
  return { period, imported, alreadyImported: source.length - imported, matched };
}

export function getInvoiceCandidates(userId: string, invoiceId: string, date?: string) {
  return readPostgresSnapshot(() => {
    const invoice = getInvoiceRow(userId, invoiceId);
    if (invoice.fully_voucher_covered) return [];
    const rows = queryAll(`
      SELECT t.id, t.date, t.amount, t.note, a.name AS account_name
      FROM transactions t
      LEFT JOIN accounts a ON a.id = t.account_id AND a.user_id = t.user_id
      WHERE t.user_id = ? AND t.type = 'expense' AND t.currency = 'TWD'
        AND COALESCE(t.is_fx_fee, 0) = 0 AND t.date = ?
        AND t.amount > 0 AND t.amount <= 9007199254740991 AND t.amount = TRUNC(t.amount)
        AND NOT EXISTS (SELECT 1 FROM expense_invoices linked WHERE linked.transaction_id = t.id AND linked.id <> ?)
      ORDER BY (t.amount = ?) DESC, t.created_at DESC, t.id DESC
    `, [userId, date ?? invoice.issue_date, invoiceId, Number(invoice.invoice_total)]);
    return rows.map((row) => ({
      id: String(row.id), date: String(row.date), amount: Number(row.amount),
      note: String(row.note ?? ''), accountName: String(row.account_name ?? ''),
    }));
  });
}

export type InvoiceCandidate = ReturnType<typeof getInvoiceCandidates>[number];

export function setInvoiceBinding(userId: string, invoiceId: string, transactionId: string | null) {
  writeInvoices(userId, () => {
    const invoice = getInvoiceRow(userId, invoiceId);
    let paidAmount: number | null = null;
    if (transactionId !== null) {
      if (invoice.fully_voucher_covered) {
        throw new InvoiceError('請先取消全額禮券折抵，再綁定支出', 409, 'InvoiceFullyVoucherCovered');
      }
      const transaction = queryOne(`
        SELECT amount FROM transactions
        WHERE user_id = ? AND id = ? AND type = 'expense' AND currency = 'TWD' AND COALESCE(is_fx_fee, 0) = 0
        FOR UPDATE SKIP LOCKED
      `, [userId, transactionId]);
      const amount = transaction ? Number(transaction.amount) : null;
      if (!isTwdAmount(amount) || amount === 0) throw new InvoiceError('找不到這筆新台幣支出', 404, 'NotFound');
      const linked = queryOne('SELECT id FROM expense_invoices WHERE transaction_id = ? AND id <> ?', [transactionId, invoiceId]);
      if (linked) throw new InvoiceError('這筆支出已綁定另一張發票', 409, 'InvoiceAlreadyLinked');
      paidAmount = amount;
    }
    getDB().run(`
      UPDATE expense_invoices SET transaction_id = ?, bound_amount = ?, auto_match_blocked = TRUE, retry_match_at = NULL
      WHERE id = ? AND user_id = ?
    `, [transactionId, paidAmount, invoiceId, userId]);
    queryOne('SELECT match_expense_invoices(?) AS count', [userId]);
  });
  return getInvoiceDetail(userId, invoiceId);
}

function assertExpenseCategories(userId: string, categoryIds: Iterable<string | null>): void {
  for (const id of new Set(categoryIds)) {
    if (id && !queryOne("SELECT id FROM categories WHERE user_id = ? AND id = ? AND type = 'expense'", [userId, id])) {
      throw new InvoiceError('請選擇這本帳本的支出分類');
    }
  }
}

export type InvoiceAllocationEdit = {
  allocationMethod: InvoiceAllocationMethod;
  voucherAmount: number | null;
  fullyVoucherCovered?: boolean;
  items: Array<{ id: string; categoryId: string | null; manualAmount: number | null }>;
};

export function updateInvoiceAllocation(userId: string, invoiceId: string, edit: InvoiceAllocationEdit) {
  writeInvoices(userId, () => {
    const invoice = getInvoiceRow(userId, invoiceId);
    const originalItems = getItemRows(userId, invoiceId);
    const byId = new Map(edit.items.map((item) => [item.id, item]));
    if (byId.size !== edit.items.length || byId.size !== originalItems.length
      || originalItems.some((item) => !byId.has(item.id))) {
      throw new InvoiceError('品項明細已變更，請重新開啟發票', 409, 'InvoiceItemsChanged');
    }

    const fullyVoucherCovered = edit.fullyVoucherCovered ?? invoice.fully_voucher_covered;
    const invoiceTotal = Number(invoice.invoice_total);
    if (fullyVoucherCovered && (invoice.transaction_id || invoiceTotal <= 0 || edit.voucherAmount !== invoiceTotal)) {
      throw new InvoiceError('請確認這張發票尚未綁定，且禮券折抵等於發票總額');
    }
    const paidAmount = nullableAmount(invoice.paid_amount);
    const manualAmounts = edit.items.map((item) => item.manualAmount);
    const hasManualAmounts = manualAmounts.some((amount) => amount !== null);
    const retainedAmounts = paidAmount === null
      && originalItems.every((item) => byId.get(item.id)?.manualAmount === nullableAmount(item.manual_amount));
    if (edit.allocationMethod === 'manual' && hasManualAmounts && !retainedAmounts
      && (!isTwdAmount(paidAmount) || !manualAmounts.every(isTwdAmount)
        || manualAmounts.reduce((sum, amount) => sum + amount, 0) !== paidAmount)) {
      throw new InvoiceError('請填寫每個品項，並確認合計等於記帳實付', 400, 'InvoiceAllocationTotal');
    }

    const db = getDB();
    assertExpenseCategories(userId, edit.items.map((item) => item.categoryId));
    for (const item of edit.items) {
      db.run(`
        UPDATE expense_invoice_items SET category_id = ?, manual_amount = ?
        WHERE id = ? AND user_id = ? AND invoice_id = ?
      `, [item.categoryId, item.manualAmount, item.id, userId, invoiceId]);
    }
    db.run(`
      UPDATE expense_invoices SET allocation_method = ?, voucher_amount = ?, bound_amount = ?, fully_voucher_covered = ?
      WHERE id = ? AND user_id = ?
    `, [edit.allocationMethod, edit.voucherAmount, paidAmount, fullyVoucherCovered ? 1 : 0, invoiceId, userId]);
    if (fullyVoucherCovered !== invoice.fully_voucher_covered) {
      queryOne('SELECT match_expense_invoices(?, ?, ?) AS count', [userId, invoice.issue_date, invoiceTotal]);
    }
  });
  return getInvoiceDetail(userId, invoiceId);
}

export type InvoiceItemCategoryEdit = { id: string; categoryId: string | null };

/**
 * Adjust only the named items' categories. Allocation method, voucher amount,
 * bound amount and manual amounts stay exactly as they are, so changing one
 * item's category from a transaction never silently re-accepts a changed
 * payment amount or rewrites the rest of the allocation.
 */
export function updateInvoiceItemCategories(
  userId: string,
  invoiceId: string,
  edits: InvoiceItemCategoryEdit[],
) {
  writeInvoices(userId, () => {
    getInvoiceRow(userId, invoiceId);
    const itemIds = new Set(getItemRows(userId, invoiceId).map((item) => item.id));
    if (edits.some((edit) => !itemIds.has(edit.id))) {
      throw new InvoiceError('品項明細已變更，請重新開啟發票', 409, 'InvoiceItemsChanged');
    }
    assertExpenseCategories(userId, edits.map((edit) => edit.categoryId));
    const db = getDB();
    for (const edit of edits) {
      db.run(`
        UPDATE expense_invoice_items SET category_id = ?
        WHERE id = ? AND user_id = ? AND invoice_id = ?
      `, [edit.categoryId, edit.id, userId, invoiceId]);
    }
  });
  return getInvoiceDetail(userId, invoiceId);
}

type CategoryShare = { categoryId: string | null; amount: number };

export function getInvoiceCategoryShares(userId: string, from: string, to: string): Map<string, CategoryShare[]> {
  type AllocationRow = ItemRow & AllocationInput & { expense_category_id: string | null };
  const rows = queryAll(`
    SELECT item.*, i.transaction_id, i.bound_amount, i.allocation_method, i.invoice_total, i.details_discount_total,
           t.amount AS paid_amount,
           c.id AS expense_category_id
    FROM expense_invoices i
    JOIN transactions t ON t.id = i.transaction_id AND t.user_id = i.user_id
    JOIN expense_invoice_items item ON item.invoice_id = i.id AND item.user_id = i.user_id
    LEFT JOIN categories c ON c.id = item.category_id AND c.user_id = i.user_id AND c.type = 'expense'
    WHERE i.user_id = ? AND t.type = 'expense' AND t.currency = 'TWD'
      AND COALESCE(t.is_fx_fee, 0) = 0 AND t.exclude_from_stats = 0
      ${from ? 'AND t.date >= ?' : ''} ${to ? 'AND t.date <= ?' : ''}
      AND i.bound_amount = t.amount
    ORDER BY i.id, item.position
  `, [userId, ...[from, to].filter(Boolean)]) as unknown as AllocationRow[];
  const byTransaction = new Map<string, AllocationRow[]>();
  for (const row of rows) {
    if (!row.transaction_id) continue;
    const items = byTransaction.get(row.transaction_id) ?? [];
    items.push(row);
    byTransaction.set(row.transaction_id, items);
  }

  const result = new Map<string, CategoryShare[]>();
  for (const [transactionId, items] of byTransaction) {
    const allocation = effectiveAllocation(items[0], items);
    if (allocation.status !== 'ready') continue;
    const shares = items.map((item, index) => ({ categoryId: item.expense_category_id, amount: allocation.itemAmounts[index] }));
    result.set(transactionId, shares);
  }
  return result;
}
