// lib/textFile.ts — 讀取使用者選的文字檔
const MISSING = /\ufffd/g;
const broken = (text: string) => text.match(MISSING)?.length ?? 0;

/**
 * 把檔案內容轉成文字。台灣的試算表與銀行常把 CSV 存成 Big5，用 UTF-8 讀會變成亂碼，每一列都匯入失敗。
 * 有 UTF-16 記號時照記號，其他先當成 UTF-8；有無法解讀的字時和 Big5 比較，用看得懂比較多的那一個。
 */
export function decodeText(bytes: Uint8Array): string {
  if (bytes[0] === 0xff && bytes[1] === 0xfe) return new TextDecoder('utf-16le').decode(bytes);
  if (bytes[0] === 0xfe && bytes[1] === 0xff) return new TextDecoder('utf-16be').decode(bytes);
  const utf8 = new TextDecoder().decode(bytes);
  if (broken(utf8) === 0) return utf8;
  const big5 = new TextDecoder('big5').decode(bytes);
  return broken(big5) < broken(utf8) ? big5 : utf8;
}

export async function readTextFile(file: Blob): Promise<string> {
  return decodeText(new Uint8Array(await file.arrayBuffer()));
}
