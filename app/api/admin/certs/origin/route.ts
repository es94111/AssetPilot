// @ts-nocheck
import { NextResponse } from 'next/server';
import { requireAdmin } from '../../../../../lib/apiHelpers';
import { auditSensitiveAction } from '../../../../../lib/auditHelpers';
import { deleteOriginCertTarget, resolveOriginCertDeleteTarget } from '../../../../../lib/originCertDelete';
import fs from 'fs';
import crypto from 'crypto';
import path from 'path';

const SSL_BASE_DIR = process.env.SSL_PATH || path.join(process.cwd(), 'SSL');
const SSL_ORIGIN_DIR = path.join(SSL_BASE_DIR, 'Origin Certificates');
const SSL_ORIGIN_CERT = path.join(SSL_ORIGIN_DIR, 'server.pem');
const SSL_ORIGIN_KEY = path.join(SSL_ORIGIN_DIR, 'server.key');

function getCertInfo(certPath) {
  try {
    if (!fs.existsSync(certPath)) return null;
    const pem = fs.readFileSync(certPath, 'utf-8');
    const cert = new crypto.X509Certificate(pem);
    return { subject: cert.subject, issuer: cert.issuer, validFrom: cert.validFrom, validTo: cert.validTo, fingerprint256: cert.fingerprint256 };
  } catch (e) {
    return { error: '憑證格式錯誤：' + e.message };
  }
}

function validatePemCert(pem) {
  return typeof pem === 'string' && pem.includes('-----BEGIN CERTIFICATE-----') && pem.includes('-----END CERTIFICATE-----');
}

function validatePemKey(pem) {
  return typeof pem === 'string' && pem.includes('-----BEGIN') && pem.includes('PRIVATE KEY-----');
}

export async function POST(request) {
  const auth = await requireAdmin(request);
  if (auth instanceof NextResponse) return auth;

  const body = await request.json().catch(() => ({}));
  const cert = typeof body?.cert === 'string' ? body.cert : undefined;
  const key = typeof body?.key === 'string' ? body.key : undefined;

  if (cert !== undefined) {
    if (!validatePemCert(cert)) return NextResponse.json({ error: '憑證格式錯誤' }, { status: 400 });
    try { new crypto.X509Certificate(cert); } catch (e) {
      return NextResponse.json({ error: '憑證解析失敗：' + e.message }, { status: 400 });
    }
    if (!fs.existsSync(SSL_ORIGIN_DIR)) fs.mkdirSync(SSL_ORIGIN_DIR, { recursive: true });
    fs.writeFileSync(SSL_ORIGIN_CERT, cert.trim() + '\n', 'utf-8');
  }
  if (key !== undefined) {
    if (!validatePemKey(key)) return NextResponse.json({ error: '私鑰格式錯誤' }, { status: 400 });
    if (!fs.existsSync(SSL_ORIGIN_DIR)) fs.mkdirSync(SSL_ORIGIN_DIR, { recursive: true });
    fs.writeFileSync(SSL_ORIGIN_KEY, key.trim() + '\n', 'utf-8');
  }
  // 敏感操作：部署 Origin 憑證／私鑰。
  auditSensitiveAction(request, auth, {
    action: 'admin.cert.deploy',
    metadata: { cert_type: [cert !== undefined ? 'cert' : null, key !== undefined ? 'key' : null].filter(Boolean).join('+') || 'none' },
  });
  return NextResponse.json({ ok: true, cert: getCertInfo(SSL_ORIGIN_CERT), keyExists: fs.existsSync(SSL_ORIGIN_KEY), requiresRestart: true });
}

// 預設（target 省略或 target=cert）只刪 Origin 憑證 server.pem，絕不連帶刪除
// 私鑰或 CA（CA 有獨立端點 DELETE /origin/ca）。
// 私鑰刪除必須獨立明確操作：target=key 且帶 confirm=DELETE_ORIGIN_KEY，只刪私鑰。
export async function DELETE(request) {
  const auth = await requireAdmin(request);
  if (auth instanceof NextResponse) return auth;

  const { searchParams } = new URL(request.url);
  const resolution = resolveOriginCertDeleteTarget(searchParams.get('target'), searchParams.get('confirm'));
  if (!resolution.ok) {
    return NextResponse.json({ error: resolution.error }, { status: 400 });
  }

  const sslBaseDir = process.env.SSL_PATH || path.join(process.cwd(), 'SSL');
  deleteOriginCertTarget(sslBaseDir, resolution.target);
  // 敏感操作：刪除 Origin 憑證或私鑰（metadata 區分 origin_cert / origin_key）。
  auditSensitiveAction(request, auth, {
    action: 'admin.cert.delete',
    metadata: { cert_type: resolution.target === 'key' ? 'origin_key' : 'origin_cert' },
  });
  return NextResponse.json({ ok: true, target: resolution.target, requiresRestart: true });
}
