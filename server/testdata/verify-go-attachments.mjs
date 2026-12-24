// 用現行 Node 程式讀寫 Go 的附件，由 internal/attachments/node_test.go 執行。
// 設定從環境變數傳入，工作內容從標準輸入傳入。S3 換成記憶體，不會連線。
import dns from 'node:dns/promises';
import { readFileSync } from 'node:fs';
import { syncBuiltinESMExports } from 'node:module';

const objects = new Map();
dns.lookup = async () => [{ address: '8.8.8.8', family: 4 }];
syncBuiltinESMExports();
globalThis.fetch = async (input, { method, body }) => {
  const { pathname } = new URL(input);
  if (method === 'PUT') objects.set(pathname, Buffer.from(body));
  const found = objects.get(pathname);
  return new Response(method === 'GET' ? found : null, { status: found ? 200 : 404 });
};

const { initDB, getDB, queryOne } = await import('../../lib/db.ts');
const attachments = await import('../../lib/transactionAttachments.ts');
const { encryptPhoto, decryptPhoto } = await import('../../lib/photoCrypto.ts');
const { initializeKeyring } = await import('../../lib/keyring.ts');

if (!/_test$/.test(new URL(process.env.DATABASE_URL).pathname)) throw new Error('只能使用測試資料庫');
const job = JSON.parse(readFileSync(0, 'utf8'));
await initDB();
initializeKeyring();
const row = (id) => queryOne('SELECT * FROM transaction_attachments WHERE id = ?', [id]);
const out = { read: [], saved: [], photos: [] };

for (const id of job.read ?? []) out.read.push((await attachments.readTransactionAttachment(row(id))).body.toString('base64'));
for (const { user, tx, filename, body } of job.save ?? []) {
  const file = new File([Buffer.from(body, 'base64')], filename, { type: 'image/png' });
  out.saved.push(row((await attachments.saveTransactionPhoto(user, tx, 'local', file)).id));
}

if (job.compress) {
  const sharp = (await import('sharp')).default;
  // 左上紅、右上綠、左下藍、右下白，方向錯了平均顏色就會不同。漸層讓檔案夠大。
  const scene = (w, h, channels = 3) => {
    const pixels = Buffer.alloc(w * h * channels);
    for (let y = 0, i = 0; y < h; y++) for (let x = 0; x < w; x++, i += channels) {
      const [right, low, shade] = [x * 2 >= w, y * 2 >= h, 40 * Math.sin(x / 9) * Math.cos(y / 7)];
      const on = (v) => Math.max(0, Math.min(255, (v ? 200 : 45) + shade));
      pixels[i] = on(!right && !low || right && low);
      if (channels > 1) {
        pixels[i + 1] = on(right);
        pixels[i + 2] = on(low);
      }
      if (channels === 4) pixels[i + 3] = right ? 255 : 90;
    }
    return sharp(pixels, { raw: { width: w, height: h, channels } });
  };
  const images = {
    small: scene(400, 300).jpeg({ quality: 100 }), wide: scene(3001, 301).jpeg({ quality: 97 }), tall: scene(301, 2222).jpeg({ quality: 97, progressive: true }),
    thin: scene(4000, 3).png({ compressionLevel: 0 }), edge: scene(200, 1601).jpeg({ quality: 97 }), full: scene(1700, 300).jpeg({ quality: 97, chromaSubsampling: '4:4:4' }),
    gray: scene(1800, 300, 1).toColourspace('b-w').jpeg({ quality: 97 }), cmyk: scene(500, 300).toColourspace('cmyk').jpeg({ quality: 97 }),
    alpha: scene(1900, 300, 4).png(), palette: scene(400, 200).png({ palette: true, compressionLevel: 0 }), deep: scene(400, 300).toColourspace('rgb16').png(),
    gif: scene(400, 250, 4).gif(), webp: scene(1700, 300).webp({ quality: 98 }), lossless: scene(1700, 200, 4).webp({ lossless: true }), tiff: scene(400, 300).tiff({ compression: 'lzw' }),
    p3: scene(500, 400).withIccProfile('p3').jpeg({ quality: 98 }), 'p3-png': scene(500, 400).withIccProfile('p3').png(),
    already: scene(400, 300).jpeg({ quality: 40 }), avif: scene(300, 200).avif({ quality: 50 }),
  };
  for (let o = 1; o <= 8; o++) images['turn' + o] = scene(1700, 200).withMetadata({ orientation: o }).jpeg({ quality: 97 });
  images['turn-png'] = scene(400, 200).withMetadata({ orientation: 6 }).png();
  images['turn-webp'] = scene(400, 200).withMetadata({ orientation: 8 }).webp({ lossless: true });
  images['turn-tiff'] = scene(400, 200).withMetadata({ orientation: 6 }).tiff({ compression: 'lzw' });
  const bodies = {};
  await Promise.all(Object.entries(images).map(async ([name, image]) => { bodies[name] = await image.toBuffer(); }));
  bodies.cut = bodies.small.subarray(0, bodies.small.length >> 1);
  bodies.broken = Buffer.concat([bodies.palette.subarray(0, 60), Buffer.alloc(4000, 7)]);
  bodies.heic = Buffer.concat([Buffer.from([0, 0, 0, 24]), Buffer.from('ftypheic\0\0\0\0mif1heic'), Buffer.alloc(500)]);
  bodies.text = Buffer.from('not an image');
  bodies.huge = Buffer.from(bodies.palette); // 只改標頭宣告的尺寸：16384 × 16384
  bodies.huge.writeUInt32BE(16384, 16);
  bodies.huge.writeUInt32BE(16384, 20);
  const { crc32 } = await import('node:zlib');
  bodies.huge.writeUInt32BE(crc32(bodies.huge.subarray(12, 29)), 29);

  const prefix = '/' + process.env.MEGA_S4_BUCKET + '/';
  let now = 0;
  for (const [name, body] of Object.entries(bodies)) {
    objects.set(prefix + name, encryptPhoto('u1', body));
    getDB().run('INSERT INTO transaction_attachments (id,user_id,transaction_id,storage,local_path,object_key,bucket,endpoint,filename,mime_type,byte_size,created_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
      [name, 'u1', 'tx', 's3', '', name, '', '', name, name === 'text' ? 'text/plain' : 'image/any', body.length, ++now]);
  }
  out.result = await attachments.compressExistingS3Photos();
  for (const [name, body] of Object.entries(bodies)) {
    const after = decryptPhoto('u1', objects.get(prefix + name));
    const { mime_type: mimeType, byte_size: byteSize } = row(name);
    out.photos.push({ name, before: body.toString('base64'), after: after.equals(body) ? '' : after.toString('base64'), mimeType, byteSize: Number(byteSize) });
  }
}
await getDB().close();
process.stdout.write(`\n${JSON.stringify(out)}\n`);
