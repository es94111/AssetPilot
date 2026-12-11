// app/api/v1/webhooks/deliveries/route.ts — 公開 API Webhook 投遞紀錄（需 webhooks:manage）
// 與站內 /api/user/webhooks/deliveries 共用查詢：可依 subscriptionId 過濾，
// 預設最近 50 筆、上限 200 筆；不回傳 payload 內容。
import { NextRequest, NextResponse } from 'next/server';
import {
  listWebhookDeliveries,
  serializeWebhookDelivery,
} from '../../../../../lib/webhookHelpers';
import { requireApiToken, jsonNoStore } from '../../../../../lib/apiTokenRequestAuth';

export async function GET(request: NextRequest) {
  const auth = requireApiToken(request, 'webhooks:manage');
  if (auth instanceof NextResponse) return auth;

  const { searchParams } = new URL(request.url);
  const subscriptionId = searchParams.get('subscriptionId') || undefined;
  const limitRaw = searchParams.get('limit');
  const limit = limitRaw == null ? undefined : Number(limitRaw);
  if (limit !== undefined && (!Number.isInteger(limit) || limit < 1)) {
    return jsonNoStore(
      { error: 'limit 必須為正整數', code: 'ValidationError', field: 'limit' },
      { status: 400 },
    );
  }
  const deliveries = listWebhookDeliveries(auth.userId, { subscriptionId, limit });
  return jsonNoStore({ deliveries: deliveries.map(serializeWebhookDelivery) });
}
