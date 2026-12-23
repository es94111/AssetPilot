// app/api/v1/webhooks/[id]/route.ts — 公開 API Webhook 更新／刪除（需 webhooks:manage）
// 與站內 /api/user/webhooks/{id} 共用 lib/webhookHelpers.ts；
// 回應不含簽章密鑰（僅 secretPrefix），刪除連同投遞紀錄一併移除。
import { NextRequest, NextResponse } from 'next/server';
import { auditSensitiveAction } from '../../../../../lib/auditHelpers';
import {
  updateWebhookSubscription,
  deleteWebhookSubscription,
  serializeWebhookSubscription,
  ApiTokenError,
} from '../../../../../lib/webhookHelpers';
import {
  rejectRevokedToken,
  requireApiToken,
  jsonNoStore,
  readJsonBody,
} from '../../../../../lib/apiTokenRequestAuth';

type RouteContext = { params: Promise<{ id: string }> };

export async function PATCH(request: NextRequest, { params }: RouteContext) {
  const auth = requireApiToken(request, 'webhooks:manage');
  if (auth instanceof NextResponse) return auth;

  const parsed = await readJsonBody<{ url?: unknown; events?: unknown; active?: unknown }>(
    request,
  );
  if (!parsed.ok) return parsed.response;

  const { id } = await params;
  const revoked = rejectRevokedToken(auth);
  if (revoked) return revoked;
  try {
    const updated = updateWebhookSubscription(auth.userId, id, parsed.body || {});
    if (!updated) {
      return jsonNoStore(
        { error: '找不到此 Webhook 訂閱', code: 'NotFound' },
        { status: 404 },
      );
    }
    auditSensitiveAction(request, auth, {
      action: 'webhook_subscription_update',
      metadata: {
        webhook_subscription_id: updated.id,
        webhook_url: updated.url,
        webhook_events: updated.events.join(' '),
        via: 'api_token',
      },
    });
    return jsonNoStore({ subscription: serializeWebhookSubscription(updated) });
  } catch (e) {
    if (e instanceof ApiTokenError) {
      return jsonNoStore({ error: e.message, code: e.code }, { status: e.status });
    }
    throw e;
  }
}

export async function DELETE(request: NextRequest, { params }: RouteContext) {
  const auth = requireApiToken(request, 'webhooks:manage');
  if (auth instanceof NextResponse) return auth;

  const { id } = await params;
  const deleted = deleteWebhookSubscription(auth.userId, id);
  if (!deleted) {
    return jsonNoStore({ error: '找不到此 Webhook 訂閱', code: 'NotFound' }, { status: 404 });
  }
  auditSensitiveAction(request, auth, {
    action: 'webhook_subscription_delete',
    metadata: { webhook_subscription_id: id, via: 'api_token' },
  });
  return jsonNoStore({ ok: true });
}
