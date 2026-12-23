import { decodeStatement } from './csv-cases.mjs';

// The HTTP API accepts text. Retain the original Big5 bytes for decoder tests.
function bankBig5() {
  const bytes = Buffer.concat([
    Buffer.from(`OFXHEADER:100
DATA:OFXSGML
VERSION:102

<OFX><STMTRS><CURDEF>USD
<BANKTRANLIST>
<STMTTRN><DTPOSTED>20240229120000<TRNAMT>-$1,234.50<NAME>`),
    Buffer.from('a4a4a4e5', 'hex'), // 中文
    Buffer.from(`</STMTTRN>
<STMTTRN><DTPOSTED>20240230<TRNAMT>5</STMTTRN>
<STMTTRN><DTPOSTED>20240301<TRNAMT>bad</STMTTRN>
<STMTTRN><DTPOSTED>20240301<TRNAMT>.5<NAME>interest</STMTTRN>
</BANKTRANLIST></STMTRS></OFX>`),
  ]);
  const encoding = 'big5';
  return { scenario: 'bank-big5', encoding, bytes: bytes.toString('base64'), content: decodeStatement({ encoding, bytes }) };
}

const card = `\uFEFF<?xml version="1.0" encoding="UTF-8"?>
<ofx:OFX xmlns:ofx="http://ofx.net/types/2003/04">
  <ofx:CCSTMTRS><ofx:CURDEF>TWD</ofx:CURDEF>
    <ofx:BANKTRANLIST>
      <ofx:DTSTART>20260901000000</ofx:DTSTART><ofx:DTEND>20260930</ofx:DTEND>
      <ofx:STMTTRN>
        <ofx:DTPOSTED>20260908</ofx:DTPOSTED><ofx:FITID>card-1</ofx:FITID>
        <ofx:TRNAMT>880</ofx:TRNAMT><ofx:NAME>購物</ofx:NAME><ofx:MEMO>餐飲</ofx:MEMO>
      </ofx:STMTTRN>
      <ofx:STMTTRN>
        <ofx:DTPOSTED>20260910</ofx:DTPOSTED><ofx:FITID>card-2</ofx:FITID>
        <ofx:TRNAMT>-120</ofx:TRNAMT><ofx:MEMO>退款 &amp; 折讓</ofx:MEMO>
      </ofx:STMTTRN>
    </ofx:BANKTRANLIST>
  </ofx:CCSTMTRS>
</ofx:OFX>`;

const broker = `<?xml version="1.0"?>
<OFX><INVSTMTRS><CURDEF>TWD</CURDEF><INVTRANLIST>
  <BUYSTOCK><INVBUY>
    <INVTRAN><DTTRADE>20260911</DTTRADE></INVTRAN>
    <SECID><UNIQUEID>A</UNIQUEID></SECID><UNITS>5</UNITS><TOTAL>-500</TOTAL>
  </INVBUY></BUYSTOCK>
  <SELLSTOCK><INVSELL>
    <INVTRAN><DTTRADE>20260912</DTTRADE></INVTRAN>
    <SECID><TICKER>A</TICKER></SECID><UNITS>2</UNITS><TOTAL>220</TOTAL>
  </INVSELL></SELLSTOCK>
  <TRANSFER/><MARGININTEREST/>
  <INCOME><DTTRADE>20260913</DTTRADE><TRNAMT>-10</TRNAMT></INCOME>
  <INVEXPENSE><DTTRADE>20260914</DTTRADE><TRNAMT>2</TRNAMT></INVEXPENSE>
  <INVBANKTRAN><STMTTRN>
    <TRNTYPE>DEBIT</TRNTYPE><DTPOSTED>20260915</DTPOSTED><TRNAMT>-3</TRNAMT>
  </STMTTRN></INVBANKTRAN>
  <TRANSFER/><CLOSUREOPT/>
</INVTRANLIST></INVSTMTRS></OFX>`;

const xml = (body) => '<?xml version="1.0"?><OFX>' + body + '</OFX>';
const row = (amount) => '<STMTTRN><DTPOSTED>20260921</DTPOSTED><TRNAMT>' + amount + '</TRNAMT></STMTTRN>';
const list = (rows) => '<BANKTRANLIST>' + rows + '</BANKTRANLIST>';
const bank = (rows) => xml('<STMTRS>' + list(rows) + '</STMTRS>');

export function ofxImports() {
  // Identical signs on the same day have different meanings per statement.
  const signs = list(row(1) + row(-1) + row(0));
  const mixed = '\uFEFF' + xml(
    '<STMTRS><BANKACCTFROM><ACCTID>bank-test</ACCTID></BANKACCTFROM>' + signs + '</STMTRS>' +
    '<CCSTMTRS><CCACCTFROM><ACCTID>card-test</ACCTID></CCACCTFROM>' + signs + '</CCSTMTRS>',
  );
  return [
    bankBig5(),
    { scenario: 'card-bom', content: card },
    { scenario: 'broker', content: broker },
    { scenario: 'mixed', content: mixed },
    { scenario: 'bad-rows', content: bank(row('bad')) },
    { scenario: 'missing-statement', content: '<OFX></OFX>' },
  ];
}

export function ofxBoundaryCases() {
  const full = Array.from({ length: 20000 }, (_, i) => row(i + 1)).join('');
  const edge = (n) => '文'.repeat(n - 1) + '😀';
  const widths = xml(
    '<INVSTMTRS><INVACCTFROM><ACCTID>' + edge(64) + '</ACCTID></INVACCTFROM><INVTRANLIST>' +
    '<BUYSTOCK><INVBUY><INVTRAN><FITID>' + edge(128) + '</FITID><DTTRADE>20240229</DTTRADE>' +
    '<MEMO>' + edge(500) + '</MEMO></INVTRAN><SECID><UNIQUEID>' + edge(64) + '</UNIQUEID></SECID>' +
    '<TOTAL>-1</TOTAL></INVBUY></BUYSTOCK></INVTRANLIST></INVSTMTRS>',
  );
  return [
    ...ofxImports(),
    { scenario: 'extremes', content: bank(row('0.000001') + row('1000000000000')) },
    { scenario: 'empty', content: '' },
    { scenario: 'missing-root', content: '<STMTRS></STMTRS>' },
    { scenario: 'at-limit', content: bank(full) },
    { scenario: 'over-limit', content: bank(full + row(20001)) },
    { scenario: 'utf16-limits', content: widths },
  ];
}
