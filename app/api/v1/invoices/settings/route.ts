import type { NextRequest } from 'next/server';
import { disconnectInvoiceResponse, invoiceSettingsResponse, invoiceToken, saveInvoiceSettingsResponse } from '@/lib/invoiceRoutes';

export function GET(request: NextRequest) {
  return invoiceToken(request, 'invoices:read', invoiceSettingsResponse);
}

export function PUT(request: NextRequest) {
  return invoiceToken(request, 'invoices:settings:write', saveInvoiceSettingsResponse);
}

export function DELETE(request: NextRequest) {
  return invoiceToken(request, 'invoices:settings:write', disconnectInvoiceResponse);
}
