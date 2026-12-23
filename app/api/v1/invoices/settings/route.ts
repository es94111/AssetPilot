import type { NextRequest } from 'next/server';
import { disconnectInvoiceResponse, invoiceSettingsResponse, invoiceToken, saveInvoiceSettingsResponse } from '@/lib/invoiceRoutes';
import { withTokenLedgerAudit } from '@/lib/ledgerScope';

export function GET(request: NextRequest) {
  return invoiceToken(request, 'invoices:read', invoiceSettingsResponse);
}

function handlePUT(request: NextRequest) {
  return invoiceToken(request, 'invoices:settings:write', saveInvoiceSettingsResponse);
}

function handleDELETE(request: NextRequest) {
  return invoiceToken(request, 'invoices:settings:write', disconnectInvoiceResponse);
}

export const PUT = withTokenLedgerAudit(handlePUT);
export const DELETE = withTokenLedgerAudit(handleDELETE);
