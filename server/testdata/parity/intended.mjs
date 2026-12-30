// 新介面刻意和 Node 不同的寫入結果，見 server/PARITY.md。只還原確定是這個原因的，其他仍算差異。
const cents = (value) => String(Math.round(value * 100) / 100);
const rowsOf = (tables, name) => tables.get('public.' + name)?.rows ?? [];

// 外幣固定收支的 amount 存「原幣 × 匯率」不取整的結果，Node 存台幣整數。
// 入帳的原幣金額由它換算，所以 Go 是 9.99，Node 是 10。入帳的台幣金額相同，照樣逐列比對。
export function settleRecurring(tables) {
  for (const row of rowsOf(tables, 'recurring')) {
    const exact = Number(row.amount);
    if (!row.currency || row.currency === 'TWD' || Number.isInteger(exact)) continue;
    const whole = Math.round(exact);
    row.amount = String(whole);
    for (const posted of rowsOf(tables, 'transactions')) {
      if (posted.source_recurring_id === row.id && posted.original_amount === cents(exact / Number(row.fx_rate))) {
        posted.original_amount = cents(whole / Number(row.fx_rate));
      }
    }
  }
}

// Node 連還沒買的月份也抓收盤價，Go 只抓月底有持股的。從 Node 拿掉月底沒有任何人持有的那幾列。
export function settleCloses(tables) {
  const closes = tables.get('public.stock_month_close_prices');
  if (!closes) return;
  const held = ({ symbol, year_month: month }) => rowsOf(tables, 'stocks').some((stock) => stock.symbol === symbol &&
    rowsOf(tables, 'stock_transactions').filter((trade) => trade.stock_id === stock.id && trade.date.slice(0, 7) <= month)
      .reduce((sum, trade) => sum + (trade.type === 'buy' ? 1 : -1) * Number(trade.shares), 0) > 0);
  closes.rows = closes.rows.filter(held);
}

// 新共用帳本一開始就有預設分類與「現金」帳戶，Node 的是空的。剛好是一整組才拿掉，多一筆少一筆都仍算差異。
// 信箱證明的時間 Node 不會寫，只核對是時間。
export function settleReadyLedgers(tables) {
  const starters = {
    categories: [(row) => row.is_default === '1', 58],
    accounts: [(row) => row.name === '現金' && row.initial_balance === '0', 1],
  };
  for (const { data_owner_id: owner, is_shared: shared } of rowsOf(tables, 'financial_ledgers')) {
    if (shared !== '1') continue;
    const ours = Object.entries(starters).map(([name, [starter, size]]) => {
      const rows = rowsOf(tables, name).filter((row) => row.user_id === owner && starter(row));
      return { table: tables.get('public.' + name), rows, whole: rows.length === size };
    });
    if (!ours.every((part) => part.whole)) continue;
    for (const { table, rows } of ours) table.rows = table.rows.filter((row) => !rows.includes(row));
  }
  for (const user of rowsOf(tables, 'users')) {
    if (/^\d{13}$/.test(user.email_verified_at)) user.email_verified_at = '0';
  }
}
