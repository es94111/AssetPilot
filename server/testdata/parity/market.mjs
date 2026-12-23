import { recurringMarket } from './stock-recurring.mjs';
// Small provider responses shared by both isolated servers. Never forward requests.
export function marketResponse(url, record) {
  const respond = (name, data) => {
    record('market-' + name);
    return Response.json(data);
  };
  switch (url.origin + url.pathname) {
    case 'https://openapi.twse.com.tw/v1/exchangeReport/STOCK_DAY_ALL':
      return respond('twse', [{ Code: '2881', Name: '合成持股', Date: '20260112', ClosingPrice: '42.75' }]);
    case 'https://www.tpex.org.tw/openapi/v1/tpex_mainboard_daily_close_quotes':
      return respond('tpex', [{ SecuritiesCompanyCode: '9999', CompanyName: '合成櫃買', Close: '80' }]);
    case 'https://mis.twse.com.tw/stock/api/getStockInfo.jsp':
      if (url.searchParams.get('ex_ch') !== 'tse_2881.tw') return;
      return respond('quote', { msgArray: [{ c: '2881', n: '合成持股', z: '43.25', y: '42.75', d: '20260112', t: '13:00:00' }] });
    case 'https://www.twse.com.tw/exchangeReport/STOCK_DAY': {
      const symbol = url.searchParams.get('stockNo');
      if (!['2881', '0050'].includes(symbol) || !url.searchParams.get('date')?.startsWith('202601')) return recurringMarket(url, respond);
      const date = url.searchParams.get('date') ?? '';
      // 資訊看板用月底的日期查 0050 今年每個已結束月份的收盤價，歷史股價則用每月 1 日。
      if (symbol === '0050' && /^\d{6}(28|29|30|31)$/.test(date)) {
        const day = `${Number(date.slice(0, 4)) - 1911}/${date.slice(4, 6)}/${date.slice(6)}`;
        return respond(symbol, { stat: 'OK', data: [[day, '10,000', '100,000', '120', '126', '119', '1,0' + date.slice(4, 6) + '.5']] });
      }
      if (!['2881', '0050'].includes(symbol) || !url.searchParams.get('date')?.startsWith('202601')) return;
      const base = symbol === '2881' ? 40 : 120;
      return respond(symbol, { stat: 'OK', data: [9, 12, 13, 14, 15].map((day, index) =>
        ['115/01/' + day, '10,000', '100000', base, base + 6, base - 1, base + index]) });
    }
    case 'https://www.twse.com.tw/rwd/zh/exRight/TWT49U':
      return respond('dividends', { stat: 'OK', data: [['115年07月15日', '2330', '合成持股', '', '', '2', '息']] });
    case 'https://v6.exchangerate-api.com/v6/free/latest/TWD':
      return respond('fx', { conversion_rates: { TWD: 1, USD: 0.03125 } });
    default:
      return recurringMarket(url, respond);
  }
}
