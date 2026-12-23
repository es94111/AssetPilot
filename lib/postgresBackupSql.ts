// Statement grammar for restoring uploaded backups. The Go server has the same
// rules in server/internal/backup/sqllex.go and sqlschema.go; keep them in step.
//
// Every token is read the way PostgreSQL reads it with
// standard_conforming_strings = on (the restore transaction sets it first).
// Anything this module does not recognise is rejected instead of guessed at.

type TokenKind = 'end' | 'word' | 'name' | 'string' | 'number' | 'symbol';
interface Token { kind: TokenKind; text: string }

class BackupSyntaxError extends Error {}

const isWordStart = (c: string) => /[a-zA-Z_\u0080-\uffff]/.test(c);
const isDigit = (c: string) => c >= '0' && c <= '9';
const OPERATOR_CHARS = '+-*/<>=~!@#%^&|`?:';

const words = (list: string) => new Set(list.trim().split(/\s+/));
// Built-in functions that read neither files nor tables.
const SAFE_FUNCTIONS = words(`now clock_timestamp statement_timestamp transaction_timestamp date_trunc date_part to_timestamp
  gen_random_uuid lower upper length char_length octet_length btrim ltrim rtrim replace left right substr strpos
  coalesce nullif greatest least abs round floor ceil trunc mod md5 jsonb_typeof json_typeof jsonb_array_length`);
// SELECT, FROM and TABLE are absent, so an expression cannot contain a query.
const EXPRESSION_WORDS = words(`and or not is null true false any all array in like ilike collate case when then else end at time zone
  current_timestamp current_date current_time localtimestamp unknown isnull notnull`);
const SAFE_OPERATORS = words('= <> != < > <= >= + - * / % || ~ ~* !~ !~* ~~ !~~ ~~* !~~* @> <@ && -> ->> #> #>> ? ?| ?& & | # ^');
const SAFE_TYPES = words(`bigint integer smallint int2 int4 int8 numeric decimal real float4 float8 boolean bool text varchar char bpchar name
  uuid json jsonb bytea date timestamptz timetz interval inet cidr macaddr tsvector xml money bit varbit oid
  int4range int8range numrange tsrange tstzrange daterange point`);
const INDEX_METHODS = words('btree hash gin gist brin spgist');
const NO_COLUMNS: ReadonlySet<string> = new Set();

function fail(): never {
  throw new BackupSyntaxError('unsupported SQL');
}

class Parser {
  private position = 0;
  peek: Token;

  constructor(private readonly sql: string) {
    this.peek = this.read();
  }

  private at(index: number): string {
    return this.sql.charAt(index);
  }

  /** E'…', B'…' and U&"…" follow other rules than plain literals, so a word or number may not touch a quote. */
  private read(): Token {
    while (/[ \n\t\r]/.test(this.at(this.position))) this.position += 1;
    const start = this.position;
    const c = this.at(start);
    const take = (kind: TokenKind): Token => ({ kind, text: this.sql.slice(start, this.position) });
    if (!c) return { kind: 'end', text: '' };
    if (c === "'" || c === '"') {
      let from = start + 1;
      for (;;) {
        const end = this.sql.indexOf(c, from);
        if (end < 0) fail();
        if (this.at(end + 1) !== c) { this.position = end + 1; break; }
        from = end + 2;
      }
      const next = this.at(this.position);
      if (next === "'" || next === '"' || (next && (isWordStart(next) || isDigit(next)))) fail();
      return take(c === '"' ? 'name' : 'string');
    }
    if (isWordStart(c)) {
      while (this.at(this.position) && (isWordStart(this.at(this.position)) || isDigit(this.at(this.position)))) this.position += 1;
      if (["'", '"', '$'].includes(this.at(this.position))) fail();
      return take('word');
    }
    if (isDigit(c)) {
      const number = /\d+(?:\.\d+)?(?:[eE][+-]?\d+)?/y;
      number.lastIndex = start;
      number.test(this.sql);
      this.position = number.lastIndex;
      const next = this.at(this.position);
      if (next && (['.', "'", '"'].includes(next) || isWordStart(next))) fail();
      return take('number');
    }
    if ('(),[].'.includes(c)) {
      this.position += 1;
      return take('symbol');
    }
    if (OPERATOR_CHARS.includes(c)) {
      while (this.at(this.position) && OPERATOR_CHARS.includes(this.at(this.position))) this.position += 1;
      return take('symbol');
    }
    return fail();
  }

  advance(): Token {
    const current = this.peek;
    this.peek = this.read();
    return current;
  }

  is(text: string): boolean {
    return (this.peek.kind === 'symbol' && this.peek.text === text)
      || (this.peek.kind === 'word' && this.peek.text.toLowerCase() === text.toLowerCase());
  }

  expect(...texts: string[]): void {
    for (const text of texts) {
      if (!this.is(text)) fail();
      this.advance();
    }
  }

  /** Consumes the sequence when its first word matches; the rest is then mandatory. */
  accept(...texts: string[]): boolean {
    if (!this.is(texts[0])) return false;
    this.expect(...texts);
    return true;
  }

  static nameOf(token: Token): string {
    return token.kind === 'name' ? token.text.slice(1, -1).replaceAll('""', '"') : token.text.toLowerCase();
  }

  quoted(): string {
    if (this.peek.kind !== 'name') fail();
    return Parser.nameOf(this.advance());
  }

  name(): string {
    if (this.peek.kind !== 'name' && this.peek.kind !== 'word') fail();
    return Parser.nameOf(this.advance());
  }

  list(item: () => void): number {
    let count = 0;
    this.expect('(');
    do { item(); count += 1; } while (this.accept(','));
    this.expect(')');
    return count;
  }

  done(): void {
    if (this.peek.kind !== 'end') fail();
  }

  value(): void {
    if (this.accept('-')) {
      if (this.peek.kind !== 'number') fail();
    } else if (this.peek.kind !== 'string' && this.peek.kind !== 'number' && !this.is('NULL') && !this.is('TRUE') && !this.is('FALSE')) {
      fail();
    }
    this.advance();
  }

  typeName(): void {
    const sized = () => {
      if (this.is('(')) this.list(() => { if (this.advance().kind !== 'number') fail(); });
    };
    if (this.accept('double', 'precision')) {
      // no modifiers
    } else if (this.accept('character') || this.accept('bit')) {
      this.accept('varying');
      sized();
    } else if (this.accept('timestamp') || this.accept('time')) {
      sized();
      if (!this.accept('with', 'time', 'zone')) this.accept('without', 'time', 'zone');
    } else if (this.peek.kind === 'word' && SAFE_TYPES.has(this.peek.text.toLowerCase())) {
      this.advance();
      sized();
    } else {
      fail();
    }
    while (this.accept('[', ']')) { /* array dimensions */ }
  }

  /** Reads up to the closing parenthesis of the current level, or to a comma when commas is false. */
  expression(columns: ReadonlySet<string>, commas: boolean): void {
    const open: string[] = [];
    for (let count = 0; ; count += 1) {
      if (open.length === 0 && (this.is(')') || this.peek.kind === 'end' || (!commas && this.is(',')))) {
        if (count === 0) fail();
        return;
      }
      const token = this.advance();
      if (token.kind === 'end') fail();
      if (token.kind === 'string' || token.kind === 'number') continue;
      if (token.kind === 'name') {
        if (!columns.has(Parser.nameOf(token)) || this.is('(')) fail();
      } else if (token.kind === 'word') {
        this.expressionWord(token.text.toLowerCase(), columns);
      } else if (token.text === '(' || token.text === '[') {
        open.push(token.text === '(' ? ')' : ']');
      } else if (token.text === ')' || token.text === ']') {
        if (open.pop() !== token.text) fail();
      } else if (token.text === '::') {
        this.typeName();
      } else if (token.text !== ',' && !SAFE_OPERATORS.has(token.text)) {
        fail();
      }
    }
  }

  private expressionWord(word: string, columns: ReadonlySet<string>): void {
    if (word === 'extract' && this.is('(')) {
      this.expect('(');
      this.name();
      this.expect('FROM');
      this.expression(columns, true);
      this.expect(')');
    } else if (word === 'is') {
      this.accept('NOT');
      this.accept('DISTINCT', 'FROM');
    } else if (word === 'collate') {
      this.collation();
    } else if (EXPRESSION_WORDS.has(word)) {
      // keyword
    } else if (this.is('(')) {
      if (!SAFE_FUNCTIONS.has(word)) fail();
    } else if (!columns.has(word)) {
      fail();
    }
  }

  collation(): void {
    this.name();
    if (this.accept('.')) this.name();
  }

  parenthesized(columns: ReadonlySet<string>): void {
    this.expect('(');
    this.expression(columns, true);
    this.expect(')');
  }

  /** Name of a table in the public schema. */
  relation(): string {
    const name = this.name();
    if (!this.accept('.')) return name;
    if (name !== 'public') fail();
    return this.name();
  }
}

function tableColumns(p: Parser): Set<string> {
  const columns = new Set<string>();
  p.list(() => {
    if (p.accept('PRIMARY', 'KEY')) {
      p.list(() => p.quoted());
      return;
    }
    columns.add(p.quoted());
    p.typeName();
    p.accept('NOT', 'NULL');
    if (p.accept('DEFAULT')) p.expression(NO_COLUMNS, false);
  });
  return columns;
}

/** The text pg_get_constraintdef() prints. */
function constraint(p: Parser, columns: ReadonlySet<string>): void {
  const names = () => p.list(() => p.name());
  if (p.accept('CHECK')) {
    p.parenthesized(columns);
    p.accept('NO', 'INHERIT');
  } else if (p.accept('UNIQUE')) {
    p.accept('NULLS', 'NOT', 'DISTINCT');
    names();
    if (p.accept('INCLUDE')) names();
  } else if (p.accept('FOREIGN', 'KEY')) {
    names();
    p.expect('REFERENCES');
    p.relation();
    names();
    p.accept('MATCH', 'FULL');
    while (p.accept('ON')) {
      if (!p.accept('UPDATE')) p.expect('DELETE');
      if (p.accept('NO', 'ACTION') || p.accept('CASCADE') || p.accept('RESTRICT')) continue;
      p.expect('SET');
      if (!p.accept('NULL')) p.expect('DEFAULT');
      if (p.is('(')) names();
    }
  } else {
    // PostgreSQL 18 also lists NOT NULL as a constraint.
    p.expect('NOT', 'NULL');
    p.name();
  }
  if (p.accept('DEFERRABLE')) p.accept('INITIALLY', 'DEFERRED');
  p.accept('NOT', 'VALID');
}

/** The text pg_get_indexdef() prints, after CREATE [UNIQUE]. */
function index(p: Parser, tables: ReadonlyMap<string, ReadonlySet<string>>): void {
  p.expect('INDEX');
  p.name();
  p.expect('ON');
  const columns = tables.get(p.relation()) ?? NO_COLUMNS;
  p.expect('USING');
  if (!INDEX_METHODS.has(p.name())) fail();
  p.list(() => {
    if (p.is('(')) {
      p.parenthesized(columns);
    } else {
      const token = p.peek;
      const name = p.name();
      if (token.kind === 'word' && p.is('(')) {
        if (!SAFE_FUNCTIONS.has(name)) fail();
        p.parenthesized(columns);
      } else if (!columns.has(name)) {
        fail();
      }
    }
    if (p.accept('COLLATE')) p.collation();
    if (p.peek.kind === 'word' && p.peek.text.toLowerCase().endsWith('_ops')) p.advance();
    if (!p.accept('DESC')) p.accept('ASC');
    if (p.accept('NULLS') && !p.accept('FIRST')) p.expect('LAST');
  });
  if (p.accept('INCLUDE')) p.list(() => p.name());
  p.accept('NULLS', 'NOT', 'DISTINCT');
  if (p.accept('WITH')) {
    p.list(() => {
      p.name();
      p.expect('=');
      if (!['string', 'number'].includes(p.advance().kind)) fail();
    });
  }
  if (p.accept('WHERE')) p.parenthesized(columns);
}

/** Checks one statement at a time and remembers the tables the backup creates. */
export class BackupStatementChecker {
  private readonly tables = new Map<string, ReadonlySet<string>>();

  get createdTables(): string[] {
    return [...this.tables.keys()];
  }

  /** Returns false when the statement is not one the exporter writes. */
  accepts(statement: string): boolean {
    try {
      this.check(new Parser(statement));
      return true;
    } catch (error) {
      if (error instanceof BackupSyntaxError) return false;
      throw error;
    }
  }

  private check(p: Parser): void {
    if (p.accept('INSERT', 'INTO')) {
      p.quoted();
      const columns = p.list(() => p.quoted());
      p.expect('VALUES');
      if (p.list(() => p.value()) !== columns) fail();
    } else if (p.accept('DROP', 'TABLE', 'IF', 'EXISTS')) {
      p.quoted();
      p.expect('CASCADE');
    } else if (p.accept('ALTER', 'TABLE')) {
      const table = p.quoted();
      p.expect('ADD', 'CONSTRAINT');
      p.quoted();
      constraint(p, this.tables.get(table) ?? NO_COLUMNS);
    } else {
      p.expect('CREATE');
      if (p.accept('TABLE')) {
        const table = p.quoted();
        const columns = tableColumns(p);
        p.done();
        this.tables.set(table, columns);
      } else {
        p.accept('UNIQUE');
        index(p, this.tables);
      }
    }
    p.done();
  }
}
