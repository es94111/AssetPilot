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

test('invoice provider uses valid fallback fields and applies referenced discounts before splitting', async () => {
  const { normalizeInvoicePage } = await import('../../lib/invosProvider.ts');
  for (const invalidTime of ['2026-12-13T99:99:99', '2026-12-12T17:45:00.' + '0'.repeat(41) + 'Z']) {
    const page = normalizeInvoicePage({
      invoices: [{
        invoice_number: 'AB12345678',
        invoice_datetime: invalidTime,
        issued_at: '2026-12-12T17:45:00Z',
        price: '1000000000000.00000001',
        total_amount: 120,
        currency: 'TWD',
        seller: { name: '測試店家', tax_id: '12345678' },
        items: [
          { id: 'first', name: '餐點', quantity: 1, unit_price: 110, subtotal: 100, total_price: '' },
          { id: 'second', name: '日用品', quantity: 1, unit_price: 50, subtotal: 50 },
          { name: '指定品項折扣', subtotal: -10, applies_to_item_id: 'first' },
          { name: '整單折扣', subtotal: -20 },
        ],
      }],
      paging: { current_page: 1, total_pages: 1, total_count: 1 },
    }, 1);
    const [invoice] = page.invoices;
    assert.equal(invoice.issueDate, '2026-12-13');
    assert.equal(invoice.issuedAt, '2026-12-12T17:45:00Z');
    assert.equal(invoice.invoiceTotal, 120);
    assert.deepEqual(invoice.items.map((item) => item.adjustedSubtotal), ['90', '50']);
    assert.equal(invoice.detailsDiscountTotal, '30');
    assert.deepEqual(allocateInvoiceAmounts(invoice.items, 120, 120, '30').itemAmounts, [77, 43]);
    assert.equal(allocateInvoiceAmounts(invoice.items, 120, 150, '30').unallocatedAmount, 120);
  }
});

test('invoice provider reads INVOS timestamps, receipt prices and line totals', async () => {
  const { normalizeInvoicePage } = await import('../../lib/invosProvider.ts');
  const page = normalizeInvoicePage({
    invoices: [{
      invoice_number: 'AB12345678',
      invoice_datetime: '2026-12-12 17:45:00 +0000',
      currency: 'TWD',
      price: '120.00',
      seller: { name: '測試店家', tax_id: '12345678' },
      items: [
        { id: 1, name: '餐點', quantity: '1.00', unit_price: '100.00', total_price: '90.00' },
        { id: 2, name: '日用品', quantity: '1.00', unit_price: '50.00', total_price: '50.00' },
        { id: 3, name: '整單折扣', quantity: '1.00', unit_price: '20.00', total_price: '-20.00' },
      ],
    }],
    paging: { current_page: 1, total_pages: 1, total_count: 1 },
  }, 1);

  const [invoice] = page.invoices;
  assert.equal(invoice.issueDate, '2026-12-13');
  assert.equal(invoice.invoiceTotal, 120);
  assert.deepEqual(invoice.items.map(({ name, subtotal }) => [name, subtotal]), [['餐點', '90'], ['日用品', '50']]);
  assert.equal(invoice.detailsDiscountTotal, '20');
  assert.deepEqual(allocateInvoiceAmounts(invoice.items, 120, invoice.invoiceTotal, invoice.detailsDiscountTotal).itemAmounts, [77, 43]);
});
