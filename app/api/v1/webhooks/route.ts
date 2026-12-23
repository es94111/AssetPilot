// app/api/v1/webhooks/route.ts — 公開 API Webhook 訂閱清單／建立（需 webhooks:manage）
// 與站內 /api/user/webhooks 共用 lib/webhookHelpers.ts：目標須為公開 HTTPS
// （SSRF 防護）、簽章密鑰僅建立時回傳一次、列表只回 secretPrefix。
// 訂閱屬於 Token 所屬使用者本人（憑證不隨帳本轉移），不接受 ledgerId。
import { NextRequest, NextResponse } from 'next/server';
import { auditSensitiveAction } from '../../../../lib/auditHelpers';
import {
  createWebhookSubscription,
  listWebhookSubscriptions,
  serializeWebhookSubscription,
  ApiTokenError,
} from '../../../../lib/webhookHelpers';
import {
  rejectRevokedToken,
  requireApiToken,
  jsonNoStore,
  readJsonBody,
} from '../../../../lib/apiTokenRequestAuth';

export async function GET(request: NextRequest) {
  const auth = requireApiToken(request, 'webhooks:manage');
  if (auth instanceof NextResponse) return auth;

  return jsonNoStore({
    subscriptions: listWebhookSubscriptions(auth.userId).map(serializeWebhookSubscription),
  });
}

export async function POST(request: NextRequest) {
  const auth = requireApiToken(request, 'webhooks:manage');
  if (auth instanceof NextResponse) return auth;

  const parsed = await readJsonBody<{ url?: unknown; events?: unknown }>(request);
  if (!parsed.ok) return parsed.response;
  const revoked = rejectRevokedToken(auth);
  if (revoked) return revoked;

  try {
    const created = createWebhookSubscription(auth.userId, parsed.body.url, parsed.body.events);
    auditSensitiveAction(request, auth, {
      action: 'webhook_subscription_create',
      metadata: {
        webhook_subscription_id: created.subscription.id,
        webhook_url: created.subscription.url,
        webhook_events: created.subscription.events.join(' '),
        via: 'api_token',
      },
    });
    return jsonNoStore(
      {
        subscription: serializeWebhookSubscription(created.subscription),
        // 簽章密鑰僅在此回應出現一次，之後無法再取得。
        secret: created.secret,
      },
      { status: 201 },
    );
  } catch (e) {
    if (e instanceof ApiTokenError) {
      return jsonNoStore({ error: e.message, code: e.code }, { status: e.status });
    }
    throw e;
  }
}
