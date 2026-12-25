/**
 * 記一筆的金額算式。全程用整數分數計算，沒有浮點誤差。規則和手機 App 相同：
 * - 先乘除後加減。
 * - 最後才四捨五入一次，中間不捨去：台幣 100÷3 是 33，100÷3×3 仍是 100。
 * - 台幣、日圓、韓元算到整數，其他幣別算到小數兩位。
 * - 只有加減時照原樣保留小數：看到多少就存多少。
 * - 結尾的運算符號先忽略：85＋ 就是 85。
 */
export type AmountStatus = 'empty' | 'ok' | 'notPositive' | 'divideByZero' | 'tooBig';

export interface AmountResult {
  status: AmountStatus;
  /** 要送出的十進位文字，沒有千分位。status 不是 ok 時是空字串。 */
  text: string;
  /** 最後有四捨五入，畫面上會寫 ≈。 */
  rounded: boolean;
}

/** 一個數字最多幾位整數、幾位小數，一條算式最多幾個運算。 */
const MAX_DIGITS = 12;
const MAX_DECIMALS = 8;
const MAX_OPERATORS = 20;

const WHOLE_CURRENCIES = new Set(['TWD', 'JPY', 'KRW']);
export const currencyDecimals = (currency: string) => (WHOLE_CURRENCIES.has(currency.trim().toUpperCase()) ? 0 : 2);

const OPERATORS: Record<string, string> = {
  '+': '+', '＋': '+', '-': '−', '－': '−', '−': '−', '–': '−',
  '*': '×', '＊': '×', x: '×', X: '×', '×': '×', '/': '÷', '／': '÷', '÷': '÷',
};
const isOperator = (char: string) => char === '+' || char === '−' || char === '×' || char === '÷';

/** 全形數字與標點換成半形，其他文字去掉。 */
function readChar(char: string): string {
  if (char >= '０' && char <= '９') return String.fromCharCode(char.charCodeAt(0) - 0xfee0);
  if (char === '．' || char === '。') return '.';
  return /[0-9.]/.test(char) ? char : OPERATORS[char] ?? '';
}

/**
 * 整理使用者打的內容，結果是沒有千分位的算式，例如 `1200+350`。
 * 連按兩個符號時用後面那個；超過位數的數字不收，不會悄悄變成別的金額。
 */
export function normalizeAmount(input: string): string {
  let out = '';
  let number = '';
  let operators = 0;
  for (const raw of input) {
    const char = readChar(raw);
    if (!char) continue;
    if (isOperator(char)) {
      if (!out && !number) continue;
      if (number) {
        if (operators >= MAX_OPERATORS) break;
        out += (number.endsWith('.') ? number.slice(0, -1) : number) + char;
        operators += 1;
        number = '';
      } else {
        out = out.slice(0, -1) + char;
      }
    } else if (char === '.') {
      if (!number.includes('.')) number = `${number || '0'}.`;
    } else if (number === '0') {
      number = char;
    } else {
      const point = number.indexOf('.');
      const full = point < 0 ? number.length >= MAX_DIGITS : number.length - point > MAX_DECIMALS;
      if (!full) number += char;
    }
  }
  return out + number;
}

/** 加千分位，小數不動。 */
export const groupDigits = (number: string) => number.replace(/^\d+/, (whole) => whole.replace(/\B(?=(\d{3})+$)/g, ','));

/** 畫面上的算式：`1,200 + 350`。 */
export function formatAmount(expression: string): string {
  return expression.split(/([+−×÷])/).filter(Boolean)
    .map((part) => (isOperator(part) ? ` ${part} ` : groupDigits(part))).join('').trimEnd();
}

export const hasOperator = (expression: string) => /[+−×÷]/.test(expression);

/** 排版只加逗號與空格，算游標位置時跳過它們。 */
const significant = (text: string) => text.replace(/[,\s]/g, '').length;

/**
 * 使用者在輸入框裡改了字之後，新的算式、畫面文字與游標位置。
 * 游標前面有幾個字，整理後仍然停在那幾個字後面。
 */
export function editAmount(typed: string, caret: number): { expression: string; text: string; caret: number } {
  const expression = normalizeAmount(typed);
  const text = formatAmount(expression);
  const before = Math.min(significant(formatAmount(normalizeAmount(typed.slice(0, caret)))), significant(text));
  let position = 0;
  for (let seen = 0; position < text.length && seen < before; position += 1) {
    if (!/[,\s]/.test(text[position]!)) seen += 1;
  }
  return { expression, text, caret: caret >= typed.length ? text.length : position };
}

/** 在畫面文字的游標處按退格：逗號與空格不算一個字，要刪掉它前面的字。 */
export function eraseBefore(text: string, start: number, end: number): { text: string; caret: number } {
  if (start !== end) return { text: text.slice(0, start) + text.slice(end), caret: start };
  let from = start;
  while (from > 0 && /[,\s]/.test(text[from - 1]!)) from -= 1;
  from = Math.max(0, from - 1);
  return { text: text.slice(0, from) + text.slice(start), caret: from };
}

/** 伺服器給的金額轉成算式。1e-7 這種寫法不能直接拿來整理，會變成 17。 */
export function amountFromNumber(value: number | string | null | undefined): string {
  const number = Number(value);
  if (!Number.isFinite(number) || number <= 0) return '';
  const text = /e/i.test(String(number)) ? number.toFixed(MAX_DECIMALS) : String(number);
  return normalizeAmount(text.includes('.') ? text.replace(/\.?0+$/, '') : text);
}

// 專案的 TypeScript 目標不能寫 10n 這種字面值。
const [ZERO, ONE, TWO, TEN] = [0, 1, 2, 10].map(BigInt) as [bigint, bigint, bigint, bigint];

interface Fraction { top: bigint; bottom: bigint }

const gcd = (a: bigint, b: bigint): bigint => {
  let [x, y] = [a < ZERO ? -a : a, b];
  while (y) [x, y] = [y, x % y];
  return x || ONE;
};
const reduce = (top: bigint, bottom: bigint): Fraction => {
  const common = gcd(top, bottom);
  return { top: top / common, bottom: bottom / common };
};
const places = (number: string) => (number.includes('.') ? number.length - number.indexOf('.') - 1 : 0);
const parse = (number: string) => reduce(BigInt(number.replace('.', '')), TEN ** BigInt(places(number)));
const add = (a: Fraction, b: Fraction) => reduce(a.top * b.bottom + b.top * a.bottom, a.bottom * b.bottom);

/** 算出金額。decimals 是幣別的小數位數。 */
export function evaluateAmount(expression: string, decimals: number): AmountResult {
  const fail = (status: AmountStatus): AmountResult => ({ status, text: '', rounded: false });
  const parts = normalizeAmount(expression).split(/([+−×÷])/).filter(Boolean);
  if (parts.length && isOperator(parts.at(-1)!)) parts.pop();
  if (parts.length === 0) return fail('empty');

  // 每一項是加減之間的一段乘除。
  let sum: Fraction = { top: ZERO, bottom: ONE };
  let term = parse(parts[0]!);
  let typed = places(parts[0]!);
  let scaled = false;
  for (let index = 1; index < parts.length; index += 2) {
    const operator = parts[index]!;
    const value = parse(parts[index + 1]!);
    typed = Math.max(typed, places(parts[index + 1]!));
    if (operator === '+' || operator === '−') {
      sum = add(sum, term);
      term = operator === '+' ? value : { top: -value.top, bottom: value.bottom };
      continue;
    }
    scaled = true;
    if (operator === '×') {
      term = reduce(term.top * value.top, term.bottom * value.bottom);
    } else {
      if (value.top === ZERO) return fail('divideByZero');
      term = reduce(term.top * value.bottom, term.bottom * value.top);
    }
  }
  sum = add(sum, term);

  const digits = scaled ? decimals : Math.max(typed, decimals);
  const unit = TEN ** BigInt(digits);
  const exact = sum.top * unit;
  if (sum.top <= ZERO) return fail('notPositive');
  const minor = (exact * TWO + sum.bottom) / (sum.bottom * TWO); // 四捨五入：加半個單位再捨去
  if (minor <= ZERO) return fail('notPositive');
  if (minor >= TEN ** BigInt(MAX_DIGITS) * unit) return fail('tooBig');
  const written = minor.toString().padStart(digits + 1, '0');
  const whole = written.slice(0, written.length - digits);
  const fraction = written.slice(written.length - digits);
  return {
    status: 'ok',
    text: /[1-9]/.test(fraction) ? `${whole}.${fraction}` : whole,
    rounded: minor * sum.bottom !== exact,
  };
}

/** 餘額減掉這次的金額。餘額來自伺服器，是一般的十進位數字。 */
export function subtractAmount(balance: number, amount: string): number {
  const text = Number.isFinite(balance) ? balance.toFixed(MAX_DECIMALS) : '0';
  const value = parse(amount);
  const rest = add({ top: BigInt(text.replace('.', '')), bottom: TEN ** BigInt(MAX_DECIMALS) }, { top: -value.top, bottom: value.bottom });
  const minor = (rest.top * TEN ** BigInt(MAX_DECIMALS)) / rest.bottom;
  return Number(minor) / 10 ** MAX_DECIMALS;
}
