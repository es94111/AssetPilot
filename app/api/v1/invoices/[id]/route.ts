import type { NextRequest } from 'next/server';
import { InvoiceError } from '@/lib/invoiceCore';
import { changeInvoiceResponse, invoiceDetailResponse, invoiceToken } from '@/lib/invoiceRoutes';
import { withTokenLedgerAudit } from '@/lib/ledgerScope';

type Context = { params: Promise<{ id: string }> };

export function GET(request: NextRequest, { params }: Context) {
  return invoiceToken(request, 'invoices:read', async (userId) => invoiceDetailResponse(userId, (await params).id));
}

function handlePATCH(request: NextRequest, { params }: Context) {
  return invoiceToken(request, 'invoices:write', async (userId, body) => {
    if (Object.hasOwn(body, 'transactionId')
      && ['allocationMethod', 'voucherAmount', 'fullyVoucherCovered', 'items', 'itemCategories'].some((key) => Object.hasOwn(body, key))) {
      throw new InvoiceError('請分開更新發票綁定與品項設定');
    }
    return changeInvoiceResponse(userId, (await params).id, body);
  });
}

export const PATCH = withTokenLedgerAudit(handlePATCH);
