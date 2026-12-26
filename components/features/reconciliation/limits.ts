/** 伺服器一次最多收這麼多筆，和 server/internal/imports 的 MaxCSVRows、MaxOFXTransactions 相同。 */
export const MAX_ROWS = 20_000;
/** 整個請求的上限，和 server/internal/httpapi/body.go 的 maxBody 相同。 */
export const MAX_BODY = 10 * 1024 * 1024;

/** 送出去的內容有多大。Big5 的檔案換成 UTF-8 以後，中文會從兩個位元組變成三個。 */
export const bodySize = (body: unknown) => new TextEncoder().encode(JSON.stringify(body)).length;

/** 用 MB 寫，無條件進位到一位小數，才不會寫成「10 MB，最多 10 MB」。 */
export const megabytes = (bytes: number) => (Math.ceil(bytes / 1024 / 1024 * 10) / 10).toString();

/** OFX 至少有幾筆交易。伺服器會略過沒有日期或金額的，這裡只算兩個都有的，不會多算。 */
export function countOfx(text: string): number {
  return text.split(/<STMTTRN>/i).slice(1).filter((part) => /<DTPOSTED>\s*\d{8}/i.test(part) && /<TRNAMT>\s*[+-]?\d/i.test(part)).length;
}
