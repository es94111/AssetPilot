import type { NextRequest } from 'next/server';
import { jsonNoStore } from '@/lib/apiTokenRequestAuth';
import { invoiceSession, saveInvoiceSettingsResponse } from '@/lib/invoiceRoutes';
import { disconnectInvoiceProvider, getInvoiceSettings } from '@/lib/invoiceSync';

export function GET(request: NextRequest) {
  return invoiceSession(request, (userId) => jsonNoStore(getInvoiceSettings(userId)));
}

export function PUT(request: NextRequest) {
  return invoiceSession(request, (userId) => saveInvoiceSettingsResponse(userId, request));
}

export function DELETE(request: NextRequest) {
  return invoiceSession(request, (userId) => jsonNoStore(disconnectInvoiceProvider(userId)));
}
