import Decimal from 'decimal.js';

export type InvoiceAllocationMethod = 'proportional' | 'manual';
export type InvoiceBindingStatus = 'unlinked' | 'linked';
export type InvoiceMatchReason = 'no_match' | 'multiple_matches' | 'released' | 'pending' | 'fully_covered';
export type InvoiceAllocationStatus = 'unlinked' | 'no_items' | 'pending' | 'ready';

export type LinkedInvoiceSummary = {
  id: string;
  invoiceNumber: string;
  sellerName: string;
};

export function canUsePersonalInvoices(dataOwnerId: string, actorUserId: string, isSharedLedger?: boolean): boolean {
  return !isSharedLedger && dataOwnerId === actorUserId;
}

export class InvoiceError extends Error {
  constructor(
    message: string,
    public readonly status = 400,
    public readonly code = 'ValidationError',
  ) {
    super(message);
    this.name = 'InvoiceError';
  }
}

export function isInvoiceAllocationMethod(value: unknown): value is InvoiceAllocationMethod {
  return value === 'proportional' || value === 'manual';
}

export function isInvoicePeriod(value: unknown): value is string {
  return typeof value === 'string' && /^\d{3}(02|04|06|08|10|12)$/.test(value);
}

export function isTwdAmount(value: unknown): value is number {
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= 0;
}

const Money = Decimal.clone({ precision: 48 });

export function invoiceItemsCoverTotal(
  subtotals: readonly string[],
  invoiceTotal: number,
  detailsDiscountTotal: string,
): boolean {
  const gross = subtotals.reduce((sum, subtotal) => sum.plus(subtotal || 0), new Money(0));
  return gross.minus(detailsDiscountTotal).toDecimalPlaces(0, Decimal.ROUND_HALF_UP).gte(invoiceTotal);
}

export function allocateInvoiceAmounts(
  items: ReadonlyArray<{ subtotal: string; adjustedSubtotal: string }>,
  paidAmount: number,
  invoiceTotal: number,
  detailsDiscountTotal = '0',
) {
  const weights = items.map((item) => Money.max(0, new Money(item.adjustedSubtotal || 0)));
  const subtotal = weights.reduce((sum, weight) => sum.plus(weight), new Money(0));
  // Compare reported purchase lines net of known discounts to the invoice total.
  // Voucher redemptions and any extra payment only affect the allocation target.
  if (paidAmount === 0 || subtotal.isZero()
    || !invoiceItemsCoverTotal(items.map((item) => item.subtotal), invoiceTotal, detailsDiscountTotal)) {
    return { itemAmounts: weights.map(() => 0), unallocatedAmount: paidAmount };
  }

  const shares = weights.map((weight, index) => {
    const exact = weight.mul(paidAmount).div(subtotal);
    const amount = exact.floor().toNumber();
    return { index, amount, remainder: exact.minus(amount) };
  });
  const itemAmounts = shares.map((share) => share.amount);
  const remaining = paidAmount - itemAmounts.reduce((sum, amount) => sum + amount, 0);
  shares.sort((left, right) => right.remainder.comparedTo(left.remainder) || left.index - right.index);
  for (const share of shares.slice(0, remaining)) itemAmounts[share.index] += 1;
  return { itemAmounts, unallocatedAmount: 0 };
}
