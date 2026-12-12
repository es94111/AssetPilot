import assert from 'node:assert/strict';
import test from 'node:test';
import { allocateInvoiceAmounts } from '../../lib/invoiceCore.ts';

const itemsWithSubtotals = (...amounts: string[]) => amounts.map((subtotal) => ({ subtotal, adjustedSubtotal: subtotal }));

test('invoice allocation uses the recorded payment and preserves all NT dollars', () => {
  assert.deepEqual(allocateInvoiceAmounts(itemsWithSubtotals('100', '50'), 120, 150), {
    itemAmounts: [80, 40],
    unallocatedAmount: 0,
  });
  assert.deepEqual(allocateInvoiceAmounts(itemsWithSubtotals('100', '50'), 151, 150), {
    itemAmounts: [101, 50],
    unallocatedAmount: 0,
  });
  assert.deepEqual(allocateInvoiceAmounts(itemsWithSubtotals('1', '1', '1'), 2, 3), {
    itemAmounts: [1, 1, 0],
    unallocatedAmount: 0,
  });
  assert.deepEqual(allocateInvoiceAmounts(itemsWithSubtotals('120'), 120, 150), {
    itemAmounts: [0],
    unallocatedAmount: 120,
  });
  assert.deepEqual(allocateInvoiceAmounts(itemsWithSubtotals('100', '50'), 0, 150), {
    itemAmounts: [0, 0],
    unallocatedAmount: 0,
  });
});

test('invoice provider applies a discount to the referenced item before an order-wide split', async () => {
  const { normalizeInvoicePage } = await import('../../lib/invosProvider.ts');
  const page = normalizeInvoicePage({
    invoices: [{
      invoice_number: 'AB12345678',
      issued_at: '2026-12-12T17:45:00Z',
      total_amount: 120,
      currency: 'TWD',
      seller: { name: '測試店家', tax_id: '12345678' },
      items: [
        { id: 'first', name: '餐點', quantity: 1, unit_price: 100, subtotal: 100 },
        { id: 'second', name: '日用品', quantity: 1, unit_price: 50, subtotal: 50 },
        { name: '指定品項折扣', subtotal: -10, applies_to_item_id: 'first' },
        { name: '整單折扣', subtotal: -20 },
      ],
    }],
    paging: { current_page: 1, total_pages: 1, total_count: 1 },
  }, 1);
  assert.equal(page.invoices[0].issueDate, '2026-12-13');
  assert.deepEqual(page.invoices[0].items.map((item) => item.adjustedSubtotal), ['90', '50']);
  assert.equal(page.invoices[0].detailsDiscountTotal, '30');
  assert.deepEqual(allocateInvoiceAmounts(page.invoices[0].items, 120, 120, '30').itemAmounts, [77, 43]);
  assert.equal(allocateInvoiceAmounts(page.invoices[0].items, 120, 150, '30').unallocatedAmount, 120);
});
