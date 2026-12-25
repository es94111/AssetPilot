import { groupCategories, isTransfer, type Meta, type Tx } from './model';

/** 和伺服器的「匯出交易」相同的欄位與寫法（server/internal/export/ledger.go），匯出的檔案可以再匯入。 */
const COLUMNS = ['日期', '類型', '分類', '金額', '幣別', '原始金額', '匯率', '台幣金額', '匯兌手續費', '帳戶', '轉入帳戶', '排除統計', '標籤', '備註', '手續費原交易'];
const TYPES = { income: '收入', expense: '支出', transfer_out: '轉出', transfer_in: '轉入' };

/** 試算表會把 = + - @ 開頭的內容當成公式，前面加上單引號。數字不用。 */
function cell(value: string | number) {
  const text = typeof value === 'string' && /^'*[\t\r\n]*[=+\-@]/.test(value) ? `'${value}` : String(value);
  return /[",\r\n]/.test(text) ? `"${text.replaceAll('"', '""')}"` : text;
}

export function transactionsCsv(rows: readonly Tx[], meta: Meta) {
  const accounts = new Map(meta.accounts.map(({ id, name }) => [id, name]));
  const categories = new Map(groupCategories(meta.categories).flatMap(({ parent, children }) => [
    [parent.id, parent.name] as const, ...children.map((child) => [child.id, `${parent.name} > ${child.name}`] as const),
  ]));
  const byId = new Map(rows.map((tx) => [tx.id, tx]));
  const lines = rows.map((tx) => {
    const main = tx.isFxFee && tx.linkedId ? byId.get(tx.linkedId) : undefined;
    const fee = !tx.isFxFee ? '' : main ? `${main.currency || 'TWD'} ${main.originalAmount || main.amount}` : '是';
    return [
      tx.date, TYPES[tx.type] ?? tx.type, (!isTransfer(tx) && tx.categoryId && categories.get(tx.categoryId)) || '',
      Number(tx.amount), tx.currency || 'TWD', Number(tx.originalAmount || tx.amount), tx.fxRate || '1', Number(tx.amount), Number(tx.fxFee) || 0,
      (tx.accountId && accounts.get(tx.accountId)) || '', (tx.toAccountId && accounts.get(tx.toAccountId)) || '',
      tx.excludeFromStats ? '是' : '否', tx.tags?.map((tag) => tag.name).sort().join('|') || '[]', tx.note || '', fee,
    ];
  });
  return `\ufeff${[COLUMNS, ...lines].map((line) => `${line.map(cell).join(',')}\r\n`).join('')}`;
}

export function downloadCsv(text: string, filename: string) {
  const href = URL.createObjectURL(new Blob([text], { type: 'text/csv;charset=utf-8' }));
  const link = document.createElement('a');
  link.href = href;
  link.download = filename;
  document.body.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(href), 1000);
}
