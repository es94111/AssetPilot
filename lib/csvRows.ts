// 網頁匯入 CSV 時的解析。匯出在 lib/auditHelpers.ts 的 buildCsv。

/**
 * 判斷分隔符號。有些地區的試算表用分號或 Tab。只看第一列（標題）引號以外的字，選出現最多次的，沒有就是逗號。
 */
function delimiterOf(text: string): string {
  const count: Record<string, number> = { ',': 0, ';': 0, '\t': 0 };
  let inQuotes = false;
  let started = false;
  for (const char of text) {
    if (char === '"') inQuotes = !inQuotes;
    else if (char === '\n' && !inQuotes && started) break;
    else if (!inQuotes && char in count) count[char] += 1;
    if (char.trim()) started = true;
  }
  return [';', '\t'].reduce((best, char) => (count[char] > count[best] ? char : best), ',');
}

function parseCsvLine(line: string, delimiter: string) {
  const cells: string[] = [];
  let current = '';
  let inQuotes = false;

  for (let i = 0; i < line.length; i += 1) {
    const char = line[i];
    const next = line[i + 1];
    if (char === '"') {
      if (inQuotes && next === '"') {
        current += '"';
        i += 1;
      } else {
        inQuotes = !inQuotes;
      }
      continue;
    }
    if (char === delimiter && !inQuotes) {
      cells.push(current);
      current = '';
      continue;
    }
    current += char;
  }

  cells.push(current);
  // 匯出時加在 = + - @ 前面的單引號要拿掉一個，匯出的檔案才能原樣匯入。內容本來就有的單引號會留下。
  return cells.map((cell) => cell.trim().replace(/^'(?='*[\t\r\n]*[=+\-@])/, ''));
}

/** 第一列是標題，其餘每一列轉成「標題 → 內容」。內容前後的空白會去掉。 */
export function parseCsv(text: string): Array<Record<string, string>> {
  const normalized = text.replace(/^\uFEFF/, '').replace(/\r\n/g, '\n').replace(/\r/g, '\n');
  const delimiter = delimiterOf(normalized);
  const rows: string[][] = [];
  let current = '';
  let inQuotes = false;

  for (let i = 0; i < normalized.length; i += 1) {
    const char = normalized[i];
    const next = normalized[i + 1];
    if (char === '"') {
      if (inQuotes && next === '"') {
        current += '""';
        i += 1;
      } else {
        inQuotes = !inQuotes;
        current += char;
      }
      continue;
    }
    if (char === '\n' && !inQuotes) {
      if (current.trim()) rows.push(parseCsvLine(current, delimiter));
      current = '';
      continue;
    }
    current += char;
  }

  if (current.trim()) rows.push(parseCsvLine(current, delimiter));
  if (rows.length === 0) return [];

  const headers = rows[0];
  return rows.slice(1).map((cells) => {
    const row: Record<string, string> = {};
    headers.forEach((header, index) => {
      row[header] = cells[index] ?? '';
    });
    return row;
  });
}
