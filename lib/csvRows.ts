// 網頁匯入 CSV 時的解析。匯出在 lib/auditHelpers.ts 的 buildCsv。

export interface CsvRecord {
  cells: string[];
  /** 第幾列，和試算表左邊的數字相同：空白列也算，一格裡換行不算。 */
  row: number;
  /** 這一列有引號沒有關好，後面的內容可能被併進來，分不清楚哪裡才是下一列。 */
  broken: boolean;
}

/**
 * 把文字切成一列一列，空白列不留。只有在一格最前面的引號才算開頭，`24" 螢幕` 的引號就是普通的字。
 * 伺服器讀對帳檔的規則相同（server/internal/imports/csv_fields.go 的 parseDelimited）。
 */
export function splitRecords(text: string, delimiter: string, most = Infinity): CsvRecord[] {
  const source = text.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n');
  const records: CsvRecord[] = [];
  let cells: string[] = [];
  let field = '';
  let row = 1;
  /** 引號裡面；這一格的引號裡換過行；引號已經關了。 */
  let quoted = false;
  let wrapped = false;
  let closed = false;
  let broken = false;
  const endField = () => { cells.push(field.trim()); field = ''; closed = false; wrapped = false; };
  const endRow = () => {
    endField();
    if (cells.length > 1 || cells[0] || broken) records.push({ cells, row, broken });
    cells = [];
    broken = false;
    row += 1;
  };
  for (let i = 0; i < source.length; i += 1) {
    const char = source[i];
    if (quoted) {
      if (char === '\n') wrapped = true;
      if (char !== '"') field += char;
      else if (source[i + 1] === '"') { field += '"'; i += 1; }
      else { quoted = false; closed = true; }
    } else if (char === '"' && !closed && !field.trim()) { quoted = true; field = ''; }
    else if (char === delimiter) endField();
    else if (char === '\n') { endRow(); if (records.length >= most) return records; }
    else {
      // 跨了好幾列的引號後面不是接著分隔符號：它關到的是別列的引號，中間幾列都被併進來了。
      if (closed && wrapped && char.trim()) broken = true;
      field += char;
    }
  }
  if (quoted) broken = true;
  if (field || cells.length || broken) endRow();
  return records;
}

/** 有些地區的試算表用分號或 Tab。只看標題那一列，分得出最多欄的就是，沒有就是逗號。 */
function delimiterOf(text: string): string {
  const width = (delimiter: string) => splitRecords(text, delimiter, 1)[0]?.cells.length ?? 0;
  return [';', '\t'].reduce((best, mark) => (width(mark) > width(best) ? mark : best), ',');
}

/** 匯出時加在 = + - @ 前面的單引號要拿掉一個，匯出的檔案才能原樣匯入。內容本來就有的單引號會留下。 */
export const plain = (cell: string) => cell.replace(/^'(?='*[\t\r\n]*[=+\-@])/, '');

/** 比標題多出來的那幾格有內容。 */
export const hasExtra = (cells: readonly string[], width: number) => cells.slice(width).some(Boolean);
/** 一半以上的列都比標題寬時，是標題少寫了，不是哪一列出錯。 */
export function widthOf(header: readonly string[], body: readonly (readonly string[])[]): number {
  const wider = body.filter((cells) => hasExtra(cells, header.length));
  return wider.length * 2 > body.length ? Math.max(...wider.map((cells) => cells.findLastIndex(Boolean) + 1)) : header.length;
}
/** 每一欄都有自己的名字：沒有名字的是 #5（第 5 欄），同名的後面加上 (2)、(3)。 */
export function uniqueNames(header: readonly string[], width = header.length): string[] {
  const names: string[] = [];
  const taken = new Set(header.filter(Boolean));
  for (let index = 0; index < width; index += 1) {
    const name = header[index] || `#${index + 1}`;
    let unique = name;
    for (let count = 2; names.includes(unique) || (count > 2 && taken.has(unique)); count += 1) unique = `${name} (${count})`;
    names.push(unique);
  }
  return names;
}

export interface CsvFile {
  /** 檔案裡原本的標題。 */
  header: string[];
  /** 用來對應欄位的名稱，不會重複。 */
  names: string[];
  /** 因為同名而改了名字的欄位。 */
  renamed: string[];
  rows: Record<string, string>[];
  /** 和 rows 一一對應：檔案的第幾列、原本的每一格。 */
  records: CsvRecord[];
  /** 沒有標題的地方有內容，多半是內容裡的逗號沒有加引號，這時後面的欄位都錯開了。 */
  extra: number[];
  /** 比標題少了幾格的列，少的當成空白。 */
  short: number[];
  /** 引號沒有關好的第一列，沒有時是 0。 */
  broken: number;
}

/** 第一列是標題，其餘每一列轉成「標題 → 內容」，並記下哪幾列有問題。內容前後的空白會去掉。 */
export function readCsv(text: string): CsvFile {
  const [first, ...records] = splitRecords(text, delimiterOf(text));
  const header = first?.cells.map(plain) ?? [];
  const filled: number[] = [];
  for (const { cells } of records) cells.forEach((cell, index) => { if (cell) filled[index] = (filled[index] ?? 0) + 1; });
  // 沒有標題的欄，一半以上的列都有內容才算一欄，否則是那幾列自己錯開了。
  const real = (index: number) => !!header[index] || (filled[index] ?? 0) * 2 > records.length;
  const names = uniqueNames(header, Math.max(header.length, filled.length)).map((name, index) => (real(index) ? name : ''));
  const last = header.findLastIndex(Boolean) + 1;
  const at = (test: (cells: string[]) => boolean) => records.filter(({ cells }) => test(cells)).map(({ row }) => row);
  return {
    header, records,
    rows: records.map(({ cells }) => {
      const row: Record<string, string> = {};
      names.forEach((name, index) => { if (name) row[name] = plain(cells[index] ?? ''); });
      return row;
    }),
    names: names.filter(Boolean),
    renamed: names.filter((name, index) => name && header[index] && name !== header[index]),
    extra: at((cells) => cells.some((cell, index) => !!cell && !real(index))),
    short: at((cells) => cells.length < last),
    broken: [first, ...records].find((record) => record?.broken)?.row ?? 0,
  };
}

/** 只要內容時用這個。 */
export const parseCsv = (text: string): Array<Record<string, string>> => readCsv(text).rows;
