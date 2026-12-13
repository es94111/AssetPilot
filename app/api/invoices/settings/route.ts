import type { NextRequest } from 'next/server';
import { disconnectInvoiceResponse, invoiceSession, invoiceSettingsResponse, saveInvoiceSettingsResponse } from '@/lib/invoiceRoutes';

export function GET(request: NextRequest) {
  return invoiceSession(request, invoiceSettingsResponse);
}

export function PUT(request: NextRequest) {
  return invoiceSession(request, saveInvoiceSettingsResponse);
}

export function DELETE(request: NextRequest) {
  return invoiceSession(request, disconnectInvoiceResponse);
}
