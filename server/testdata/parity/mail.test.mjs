import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createInterface } from 'node:readline';
import { connect } from 'node:tls';
import { localMail } from './mail.mjs';

test('local SMTP verifies TLS and captures only a synthetic recipient', { timeout: 15000 }, async (t) => {
  const directory = await mkdtemp(join(tmpdir(), 'parity-smtp-'));
  t.after(() => rm(directory, { recursive: true, force: true }));
  const mail = await localMail(directory);
  t.after(() => new Promise((resolve) => mail.close(resolve)));
  assert.equal(mail.env.SMTP_SECURE, 'true');
  const address = { host: mail.env.SMTP_HOST, port: Number(mail.env.SMTP_PORT) };
  const untrusted = connect(address);
  await assert.rejects(once(untrusted, 'secureConnect'), (error) => /SELF_SIGNED/.test(error.code));
  untrusted.destroy();

  const socket = connect({ ...address, ca: await readFile(mail.env.NODE_EXTRA_CA_CERTS) });
  t.after(() => socket.destroy());
  const reader = createInterface({ input: socket, crlfDelay: Infinity });
  const lines = reader[Symbol.asyncIterator]();
  await once(socket, 'secureConnect');
  assert.equal(socket.authorized, true);
  assert.match((await lines.next()).value, /^220 /);
  for (const [command, expected] of [
    ['EHLO localhost', /^250 /],
    ['MAIL FROM:<test@example.test>', /^250 /],
    ['RCPT TO:<admin@example.test>', /^250 /],
    ['DATA', /^354 /],
    ['Subject: fixture\r\n\r\nSynthetic content\r\n.', /^250 /],
    ['QUIT', /^221 /],
  ]) {
    socket.write(command + '\r\n');
    assert.match((await lines.next()).value, expected);
  }
  assert.deepEqual(mail.recipients(), ['admin@example.test']);
  assert.deepEqual(mail.invitations, []);
});
