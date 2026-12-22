// The admin tests exercise the real NTP encoder/decoder with in-memory I/O.
// No DNS query, UDP socket or system clock adjustment is performed.
import dgram from 'node:dgram';
import dns from 'node:dns/promises';
import { EventEmitter } from 'node:events';
import { syncBuiltinESMExports } from 'node:module';
import { mock } from 'node:test';

export function installTestClock(now, record, reject) {
  if (!Number.isSafeInteger(now) || Math.abs(now - Date.now()) > 120000) throw new Error('Invalid fixture clock');
  mock.timers.enable({ apis: ['Date'], now });
  process.uptime = () => 60;
  const lookup = dns.lookup;
  dns.lookup = async (host, options) => {
    if (host === '127.0.0.1') return lookup(host, options);
    if (host !== 'clock.example.test' || !options?.all) return reject();
    return [{ family: 4, address: '192.0.1.1' }];
  };
  dgram.createSocket = (kind) => {
    if (kind !== 'udp4') return reject();
    const socket = new EventEmitter();
    socket.close = socket.unref = () => {};
    socket.send = (packet, offset, length, port, host, done) => {
      if (port !== 123 || host !== '192.0.1.1' || offset || length !== 48 || packet[0] !== 0x1b) return reject();
      record('ntp');
      const reply = Buffer.alloc(48);
      reply[0] = 0x1c;
      reply[1] = 2;
      const seconds = Math.trunc(now / 1000) + 2208988800 + 2;
      for (const position of [32, 40]) reply.writeUInt32BE(seconds, position);
      done(null);
      queueMicrotask(() => socket.emit('message', reply));
    };
    return socket;
  };
  syncBuiltinESMExports();
}
