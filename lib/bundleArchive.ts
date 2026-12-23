// lib/bundleArchive.ts — 安全地讀取使用者上傳的完整備份 ZIP
//
// 幾十 KB 的 ZIP 可以解壓縮成好幾 GB，JSON 解析成物件後又會再放大好幾倍。
// 所以解壓縮前先看宣告的大小，解壓縮時以宣告的大小為硬上限，解析前再檢查列數。
// 規則與錯誤文字和 server/internal/userdata 相同，上限依 Node 能承受的量設定得比較小。
import crypto from "node:crypto";
import zlib from "node:zlib";
import JSZip from "jszip";

export class BundleError extends Error {}

const MB = 1024 * 1024;

/**
 * 以 --max-old-space-size=512 實測：10 萬筆交易（JSON 53 MB）還原約 1 分鐘，堆積最高 206 MiB。
 * 資料庫呼叫是同步的，還原期間整個網站都會停住，所以列數主要是由時間決定，不是記憶體。
 */
export const BUNDLE_LIMITS = {
  files: 20_000,
  photoBytes: 50 * MB,
  photosBytes: 512 * MB,
  manifestBytes: 64 * 1024,
  dataBytes: 128 * MB, // data/*.json 解開後的總量
  tableBytes: 64 * MB, // 單一資料表
  manyRows: 100_000,
  rows: 50_000,
  totalRows: 150_000,
  values: 4_000_000, // 欄位總數，10 萬筆交易約 270 萬
  rowBytes: 1 * MB,
  depth: 16,
  names: 200, // 不同的欄位名稱，最多的資料表有 27 個
};

/** 筆數會隨交易增加的表，上限是 manyRows。 */
const MANY_ROWS = new Set(["transactions", "transaction_tag_links"]);

const PHOTO_FOLDER = "attachments/";
const zipError = () =>
  new BundleError("無法讀取 ZIP 檔，請確認上傳的是未損毀的備份檔");

interface StoredEntry {
  compressedContent: Uint8Array;
  compression: { magic: string };
  uncompressedSize: number;
  crc32: number;
}

/**
 * JSZip 沒有公開宣告的大小，也不能限制解壓縮的量，所以直接取用它解析好的項目。
 * 資料夾與宣告為空的檔案沒有這份資料，回傳 null。
 */
function storedEntry(entry: JSZip.JSZipObject): StoredEntry | null {
  const data = (entry as unknown as { _data?: Partial<StoredEntry> })._data;
  return data?.compressedContent ? (data as StoredEntry) : null;
}

/** 解壓縮一個檔案。輸出以宣告的大小為上限，超過、不足或 CRC 不符都視為損毀。 */
function inflate(entry: JSZip.JSZipObject): Buffer {
  const stored = storedEntry(entry);
  if (!stored) return Buffer.alloc(0);
  let body: Buffer;
  try {
    body =
      stored.compression.magic === "\x00\x00"
        ? Buffer.from(stored.compressedContent)
        : zlib.inflateRawSync(stored.compressedContent, {
            maxOutputLength: stored.uncompressedSize,
          });
  } catch {
    throw zipError();
  }
  if (
    body.length !== stored.uncompressedSize ||
    zlib.crc32(body) !== stored.crc32 >>> 0
  )
    throw zipError();
  return body;
}

/** 對應 JSZip.loadAsync(buffer, { checkCRC32: true })，先確認每個檔案都沒有損毀、沒有超過上限。 */
export async function openBundle(buffer: Buffer): Promise<JSZip> {
  // 目錄裡每個檔案都以這四個位元組開頭。標頭裡的檔案數可以造假，實際出現的次數不行。
  let files = 0;
  for (let at = buffer.indexOf("PK\x01\x02"); at >= 0; at = buffer.indexOf("PK\x01\x02", at + 4)) {
    if (++files > BUNDLE_LIMITS.files)
      throw new BundleError(
        `備份檔裡的檔案超過 ${BUNDLE_LIMITS.files} 個，無法還原`,
      );
  }
  let zip: JSZip;
  try {
    zip = await JSZip.loadAsync(buffer);
  } catch {
    throw zipError();
  }
  const entries = Object.values(zip.files);
  let data = 0;
  let photos = 0;
  for (const entry of entries) {
    const size = storedEntry(entry)?.uncompressedSize ?? 0;
    if (!entry.name.startsWith(PHOTO_FOLDER)) data += size;
    else if (size > BUNDLE_LIMITS.photoBytes)
      throw new BundleError(
        `備份檔裡的照片有一個超過 ${BUNDLE_LIMITS.photoBytes / MB} MB，無法還原`,
      );
    else photos += size;
  }
  if (data > BUNDLE_LIMITS.dataBytes)
    throw new BundleError("備份檔裡的資料解開後太大，無法還原");
  if (photos > BUNDLE_LIMITS.photosBytes)
    throw new BundleError("備份檔裡的照片解開後太大，無法還原");
  for (const entry of entries) inflate(entry);
  return zip;
}

/** 讀出一張照片，沒有這個檔案時是 null。 */
export function readPhoto(zip: JSZip, id: string): Buffer | null {
  const entry = zip.file(PHOTO_FOLDER + id);
  return entry && !entry.dir ? inflate(entry) : null;
}

/** 讀出一份 JSON，沒有這個檔案時是 null。 */
export function readJson(zip: JSZip, name: string): unknown {
  const entry = zip.file(name);
  if (!entry || entry.dir) return null;
  const body = inflate(entry);
  if (name === "manifest.json") {
    if (body.length > BUNDLE_LIMITS.manifestBytes) throw malformed(name);
  } else {
    assertParsable(name, body);
  }
  try {
    return JSON.parse(body.toString("utf8"));
  } catch {
    throw malformed(name);
  }
}

const malformed = (name: string) =>
  new BundleError(`${name} 格式錯誤，備份檔可能已損毀`);

// 每次啟動都不同，才不能事先做出雜湊相同的一批名稱來躲過檢查。
const HASH_SEED = crypto.randomInt(2 ** 30) * 2 + 1;

/**
 * 解析前先看過一遍，避免很小的內容解析成大量物件。`{},` 只有 3 個位元組，解析後約 60 個位元組。
 * 這裡只計算數量，不檢查格式。
 */
function assertParsable(name: string, body: Buffer): void {
  const table = name.slice("data/".length, -".json".length);
  const maxRows = MANY_ROWS.has(table)
    ? BUNDLE_LIMITS.manyRows
    : BUNDLE_LIMITS.rows;
  const tooLarge = () => new BundleError(`${name} 解開後太大，無法還原`);
  if (body.length > BUNDLE_LIMITS.tableBytes) throw tooLarge();
  let depth = 0;
  let rows = 1;
  let values = 0;
  let start = 0; // 目前這一列的開頭
  let quoted = false;
  let hash = 0; // 最近一個字串的雜湊，後面接冒號時就是欄位名稱
  const names = new Set<number>();
  for (let i = 0; i <= body.length; i += 1) {
    const c = body[i];
    if (i - start > BUNDLE_LIMITS.rowBytes)
      throw new BundleError(
        `${name} 有一列超過 ${BUNDLE_LIMITS.rowBytes / MB} MB，無法還原`,
      );
    if (quoted) {
      if (c === 0x22) quoted = false;
      else hash = Math.imul(hash ^ c, HASH_SEED);
      if (c === 0x5c) {
        i += 1;
        hash = Math.imul(hash ^ body[i], HASH_SEED);
      }
    } else if (c === 0x22) {
      quoted = true;
      hash = 0;
    } else if (c === 0x3a) {
      // 欄位名稱都不同時，JSON.parse 每 10 萬列要跑 40 秒以上，期間整個網站都會停住。
      names.add(hash);
      if (names.size > BUNDLE_LIMITS.names)
        throw new BundleError(
          `${name} 有超過 ${BUNDLE_LIMITS.names} 種欄位名稱，無法還原`,
        );
    } else if (c === 0x7b || c === 0x5b) {
      depth += 1;
      // 最外層的陣列與每一列各占一層。
      if (depth > BUNDLE_LIMITS.depth + 2)
        throw new BundleError(
          `${name} 的巢狀超過 ${BUNDLE_LIMITS.depth} 層，無法還原`,
        );
    } else if (c === 0x7d || c === 0x5d) {
      depth -= 1;
    } else if (c === 0x2c) {
      if (depth > 1) {
        values += 1;
        if (values > BUNDLE_LIMITS.values) throw tooLarge();
      } else {
        start = i;
        rows += 1;
        if (rows > maxRows)
          throw new BundleError(`${name} 超過 ${maxRows} 列，無法還原`);
      }
    }
  }
}
