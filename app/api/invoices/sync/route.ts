import type { NextRequest } from 'next/server';
import { readJsonBody } from '@/lib/apiTokenRequestAuth';
import { invoiceSession, invoiceSyncResponse } from '@/lib/invoiceRoutes';

export function POST(request: NextRequest) {
  return invoiceSession(request, async (userId) => {
    const parsed = await readJsonBody(request);
    return parsed.ok ? invoiceSyncResponse(userId, parsed.body) : parsed.response;
  });
}
