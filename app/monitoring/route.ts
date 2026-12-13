// app/monitoring/route.ts — 瀏覽器 Sentry 事件同源 tunnel。
// 只轉送 payload 到部署者 SENTRY_DSN 對應專案，不轉送 IP／Cookie 標頭；
// 未設定 SENTRY_DSN 時回 404。遮蔽邏輯見 lib/sentryTunnel.ts。

import { getSentryDsn } from '@/lib/sentryRuntimeConfig';
import {
  SENTRY_TUNNEL_MAX_BYTES,
  buildSentryIngestUrl,
  buildSentryTunnelForwardHeaders,
  parseSentryEnvelopeDsn,
} from '@/lib/sentryTunnel';

export const dynamic = 'force-dynamic';

export async function POST(request: Request): Promise<Response> {
  const configuredDsn = getSentryDsn();
  if (!configuredDsn) {
    return new Response('Not found', { status: 404 });
  }

  const contentLength = Number(request.headers.get('content-length'));
  if (!contentLength) {
    return new Response('Length required', { status: 411 });
  }
  if (contentLength > SENTRY_TUNNEL_MAX_BYTES) {
    return new Response('Payload too large', { status: 413 });
  }

  const body = new Uint8Array(await request.arrayBuffer());
  if (body.length > SENTRY_TUNNEL_MAX_BYTES) {
    return new Response('Payload too large', { status: 413 });
  }
  if (parseSentryEnvelopeDsn(body) !== configuredDsn) {
    return new Response('DSN not allowed', { status: 403 });
  }

  const ingestUrl = buildSentryIngestUrl(configuredDsn);
  if (!ingestUrl) {
    return new Response('Tunnel not configured', { status: 500 });
  }

  try {
    const upstream = await fetch(ingestUrl, {
      method: 'POST',
      headers: buildSentryTunnelForwardHeaders(request.headers),
      body,
      signal: AbortSignal.timeout(30_000),
    });
    const headers = new Headers();
    for (const name of ['content-type', 'retry-after', 'x-sentry-rate-limits']) {
      const value = upstream.headers.get(name);
      if (value) headers.set(name, value);
    }
    return new Response(await upstream.arrayBuffer(), {
      status: upstream.status,
      headers,
    });
  } catch {
    return new Response('Failed to forward envelope', { status: 502 });
  }
}
