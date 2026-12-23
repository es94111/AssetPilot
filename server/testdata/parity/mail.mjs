// Loopback SMTP sink. Only acknowledge the synthetic recipient. Never relay or store mail.
import { createServer } from 'node:net';
import { once } from 'node:events';
import { createInterface } from 'node:readline';

export async function localMail() {
  const messages = [];
  const server = createServer((socket) => {
    socket.setTimeout(10000, () => socket.destroy());
    const lines = createInterface({ input: socket, crlfDelay: Infinity });
    let data = false;
    let recipient;
    socket.write('220 localhost ESMTP\r\n');
    lines.on('line', (line) => {
      if (data) {
        if (line !== '.') return;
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
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  return {
    env: {
      EMAIL_PROVIDER_PRIMARY: 'smtp', SMTP_HOST: '127.0.0.1', SMTP_PORT: String(server.address().port),
      SMTP_FROM: 'test@example.test', APP_URL: 'https://example.test',
    },
    recipients: () => messages,
    close: () => server.close(),
  };
}
