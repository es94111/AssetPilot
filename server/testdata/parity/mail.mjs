// Loopback SMTP sink. Never relay mail. Keep only the synthetic recipient
// and the fingerprint of the single invitation in the local test.
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { mkdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { createServer } from 'node:tls';
import { once } from 'node:events';
import { createInterface } from 'node:readline';

/** 一封信的每一段文字，已經解碼。有純文字版與圖片的信是一層包一層的 multipart。 */
function* texts(lines) {
  const split = lines.indexOf('');
  if (split < 0) throw new Error('Invalid fixture mail');
  const headers = lines.slice(0, split).join('\n').replace(/\n[ \t]+/g, ' ');
  const boundary = /^Content-Type: multipart\/[^\n]*\bboundary="?([^";\n]+)/im.exec(headers)?.[1];
  if (boundary) {
    let part;
    for (const line of lines.slice(split + 1)) {
      if (line === '--' + boundary || line === '--' + boundary + '--') {
        if (part) yield* texts(part);
        part = line.endsWith(boundary + '--') ? undefined : [];
      } else part?.push(line);
    }
    return;
  }
  if (/^Content-Type: image\//im.test(headers)) return;
  let body = lines.slice(split + 1).join('\n');
  if (/^Content-Transfer-Encoding: base64$/im.test(headers)) body = Buffer.from(body, 'base64').toString('utf8');
  if (/^Content-Transfer-Encoding: quoted-printable$/im.test(headers)) body = body.replaceAll('=\n', '').replaceAll('=3D', '=');
  yield body;
}

/** 按鈕、備用網址與純文字版寫的必須是同一個連結。 */
export function invitationDigest(lines) {
  const links = new Set([...texts(lines)].flatMap((body) => [...body.matchAll(/https:\/\/example\.test\/settings\/ledgers\?invite=([0-9a-f]{64})(?![0-9a-f])/g)].map((m) => m[1])));
  if (links.size !== 1) throw new Error('Expected one local invitation link');
  return createHash('sha256').update([...links][0]).digest('hex');
}

export async function localMail(directory) {
  // Both stations run with production mail policy. Use real, verified TLS on
  // loopback instead of weakening that policy for the local SMTP sink.
  mkdirSync(directory, { recursive: true, mode: 0o700 });
  const key = join(directory, 'smtp.key');
  const cert = join(directory, 'smtp.pem');
  execFileSync('openssl', [
    'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1',
    '-keyout', key, '-out', cert, '-subj', '/CN=AssetPilot parity SMTP',
    '-addext', 'subjectAltName=IP:127.0.0.1',
  ], { stdio: 'ignore', timeout: 10000 });
  const messages = [];
  const invitations = [];
  const server = createServer({ key: readFileSync(key), cert: readFileSync(cert), minVersion: 'TLSv1.2' }, (socket) => {
    socket.setTimeout(10000, () => socket.destroy());
    const lines = createInterface({ input: socket, crlfDelay: Infinity });
    let data = false;
    const invitation = [];
    let recipient;
    socket.write('220 localhost ESMTP\r\n');
    lines.on('line', (line) => {
      if (data) {
        if (line !== '.') {
          // SMTP sends an extra dot when a line starts with one (RFC 5321 4.5.2).
          if (recipient === 'invitee@example.test') invitation.push(line.replace(/^\./, ''));
          return;
        }
        if (invitation.length) {
          invitations.push({ kind: 'invitation', digest: invitationDigest(invitation) });
          invitation.length = 0;
        }
        data = false;
        messages.push(recipient);
        recipient = undefined;
        socket.write('250 queued locally\r\n');
      } else if (/^(EHLO |HELO |MAIL FROM:)/i.test(line)) {
        socket.write('250 localhost\r\n');
      } else if (/^RCPT TO:<(invitee|admin)@example\.test>$/i.test(line)) {
        recipient = line.slice(9, -1).toLowerCase();
        socket.write('250 OK\r\n');
      } else if (line === 'DATA' && recipient) {
        data = true;
        socket.write('354 Start mail input\r\n');
      } else if (line === 'QUIT') {
        socket.end('221 Bye\r\n');
      } else {
        socket.write('550 Unrecognized test request\r\n');
      }
    });
  });
  server.on('tlsClientError', (_, socket) => socket.destroy());
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  return {
    env: {
      EMAIL_PROVIDER_PRIMARY: 'smtp', SMTP_HOST: '127.0.0.1', SMTP_PORT: String(server.address().port),
      SMTP_FROM: 'test@example.test', APP_URL: 'https://example.test',
      SMTP_SECURE: 'true', NODE_EXTRA_CA_CERTS: cert,
    },
    recipients: () => messages,
    invitations,
    close: (callback) => server.close(callback),
  };
}
