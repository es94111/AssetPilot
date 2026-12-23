package backup

import "strings"

// 結構定義的允許清單。備份裡的預設值、檢查條件和索引運算式會被執行，所以只接受 PostgreSQL 自己
// 印出來、而且只用到欄位、常數、內建型別與下列函式的內容。匯出時也用同一份規則檢查，
// 部署者自己加的資料表若用到清單以外的寫法，匯出時就會說明，不會等到還原才失敗。

func words(list string) map[string]bool {
	set := map[string]bool{}
	for _, w := range strings.Fields(list) {
		set[w] = true
	}
	return set
}

var (
	// 括號前面可以出現的函式。都是內建、不讀寫檔案或資料表的函式。
	safeFunctions = words(`now clock_timestamp statement_timestamp transaction_timestamp date_trunc date_part to_timestamp
		gen_random_uuid lower upper length char_length octet_length btrim ltrim rtrim replace left right substr strpos
		coalesce nullif greatest least abs round floor ceil trunc mod md5 jsonb_typeof json_typeof jsonb_array_length`)
	// 運算式裡的關鍵字。SELECT、FROM、TABLE 這類可以帶出查詢的都不在內。
	expressionWords = words(`and or not is null true false any all array in like ilike collate case when then else end at time zone
		current_timestamp current_date current_time localtimestamp unknown isnull notnull`)
	safeOperators = words(`= <> != < > <= >= + - * / % || ~ ~* !~ !~* ~~ !~~ ~~* !~~* @> <@ && -> ->> #> #>> ? ?| ?& & | # ^`)
	safeTypes     = words(`bigint integer smallint int2 int4 int8 numeric decimal real float4 float8 boolean bool text varchar char bpchar name
		uuid json jsonb bytea date timestamptz timetz interval inet cidr macaddr tsvector xml money bit varbit oid
		int4range int8range numrange tsrange tstzrange daterange point`)
	indexMethods = words("btree hash gin gist brin spgist")
)

// schemaRules 檢查結構定義，並記住這份備份建立了哪些資料表和欄位。
type schemaRules struct {
	created []string
	columns map[string]map[string]bool
}

// kind 是陳述式的種類。
type kind int

const (
	kindTable kind = iota
	kindForeignKey
	kindInsert
	kindOther
)

func (s *schemaRules) check(statement []byte) (kind, error) {
	p := newParser(statement)
	result := kindOther
	switch {
	case p.accept("DROP", "TABLE", "IF", "EXISTS"):
		p.quoted()
		p.expect("CASCADE")
	case p.accept("ALTER", "TABLE"):
		table := p.quoted()
		p.expect("ADD", "CONSTRAINT")
		p.quoted()
		if p.peek.is("FOREIGN") {
			result = kindForeignKey
		}
		p.constraint(s.columns[table])
	case p.accept("CREATE"):
		if !p.accept("TABLE") {
			p.accept("UNIQUE")
			p.index(s.columns)
			break
		}
		result = kindTable
		table := p.quoted()
		if columns := p.table(); p.done() == nil {
			s.add(table, columns)
		}
	default:
		p.fail()
	}
	return result, p.done()
}

func (s *schemaRules) add(table string, columns map[string]bool) {
	if s.columns == nil {
		s.columns = map[string]map[string]bool{}
	}
	if s.columns[table] == nil {
		s.created = append(s.created, table)
	}
	s.columns[table] = columns
}

// table 讀 CREATE TABLE 的欄位與主鍵。
func (p *parser) table() map[string]bool {
	columns := map[string]bool{}
	p.expect("(")
	for p.err == nil {
		if p.accept("PRIMARY", "KEY") {
			p.names(p.quoted)
		} else {
			columns[p.quoted()] = true
			p.typeName()
			p.accept("NOT", "NULL")
			if p.accept("DEFAULT") {
				p.expression(nil, false)
			}
		}
		if !p.accept(",") {
			break
		}
	}
	p.expect(")")
	return columns
}

// typeName 讀一個內建型別，例如 numeric(10,2)、character varying(20)、text[]。
func (p *parser) typeName() {
	sized := func() {
		if p.accept("(") {
			for p.err == nil {
				if p.advance().kind != tokenNumber {
					p.fail()
				}
				if !p.accept(",") {
					break
				}
			}
			p.expect(")")
		}
	}
	switch {
	case p.accept("double", "precision"):
	case p.accept("character"), p.accept("bit"):
		p.accept("varying")
		sized()
	case p.accept("timestamp"), p.accept("time"):
		sized()
		if !p.accept("with", "time", "zone") {
			p.accept("without", "time", "zone")
		}
	case p.peek.kind == tokenWord && safeTypes[p.peek.name()]:
		p.advance()
		sized()
	default:
		p.fail()
	}
	for p.accept("[", "]") {
	}
}

// constraint 讀 ADD CONSTRAINT 名稱後面的定義，格式和 pg_get_constraintdef 相同。
func (p *parser) constraint(columns map[string]bool) {
	switch {
	case p.accept("CHECK"):
		p.parenthesized(columns)
		p.accept("NO", "INHERIT")
	case p.accept("UNIQUE"):
		p.accept("NULLS", "NOT", "DISTINCT")
		p.names(p.name)
		if p.accept("INCLUDE") {
			p.names(p.name)
		}
	case p.accept("FOREIGN", "KEY"):
		p.names(p.name)
		p.expect("REFERENCES")
		p.relation()
		p.names(p.name)
		p.accept("MATCH", "FULL")
		for p.accept("ON") {
			if !p.accept("UPDATE") {
				p.expect("DELETE")
			}
			switch {
			case p.accept("NO", "ACTION"), p.accept("CASCADE"), p.accept("RESTRICT"):
			case p.accept("SET"):
				if !p.accept("NULL") {
					p.expect("DEFAULT")
				}
				if p.peek.is("(") {
					p.names(p.name)
				}
			default:
				p.fail()
			}
		}
	case p.accept("NOT", "NULL"): // PostgreSQL 18 起，Node 會把 NOT NULL 也寫成限制
		p.name()
	default:
		p.fail()
	}
	if p.accept("DEFERRABLE") {
		p.accept("INITIALLY", "DEFERRED")
	}
	p.accept("NOT", "VALID")
}

// relation 讀 public 裡的資料表名稱。
func (p *parser) relation() string {
	name := p.name()
	if p.accept(".") {
		if name != "public" {
			p.fail()
		}
		name = p.name()
	}
	return name
}

// index 讀 CREATE [UNIQUE] 後面的索引定義，格式和 pg_get_indexdef 相同。
func (p *parser) index(tables map[string]map[string]bool) {
	p.expect("INDEX")
	p.name()
	p.expect("ON")
	columns := tables[p.relation()]
	p.expect("USING")
	if !indexMethods[p.name()] {
		p.fail()
	}
	p.expect("(")
	for p.err == nil {
		p.indexColumn(columns)
		if !p.accept(",") {
			break
		}
	}
	p.expect(")")
	if p.accept("INCLUDE") {
		p.names(p.name)
	}
	p.accept("NULLS", "NOT", "DISTINCT")
	if p.accept("WITH", "(") { // 例如 fillfactor='70'
		for p.err == nil {
			p.name()
			p.expect("=")
			if k := p.advance().kind; k != tokenString && k != tokenNumber {
				p.fail()
			}
			if !p.accept(",") {
				break
			}
		}
		p.expect(")")
	}
	if p.accept("WHERE") {
		p.parenthesized(columns)
	}
}

func (p *parser) indexColumn(columns map[string]bool) {
	switch {
	case p.peek.is("("):
		p.parenthesized(columns)
	case p.peek.kind == tokenWord && safeFunctions[p.peek.name()]:
		if function := p.advance(); p.peek.is("(") {
			p.parenthesized(columns)
		} else if !columns[function.name()] {
			p.fail()
		}
	default:
		if !columns[p.name()] {
			p.fail()
		}
	}
	if p.accept("COLLATE") {
		p.collation()
	}
	if p.peek.kind == tokenWord && strings.HasSuffix(p.peek.name(), "_ops") {
		p.advance()
	}
	if !p.accept("DESC") {
		p.accept("ASC")
	}
	if p.accept("NULLS") && !p.accept("FIRST") {
		p.expect("LAST")
	}
}

func (p *parser) collation() {
	if p.name(); p.accept(".") {
		p.name()
	}
}

// parenthesized 讀一組括號裡的運算式。
func (p *parser) parenthesized(columns map[string]bool) {
	p.expect("(")
	p.expression(columns, true)
	p.expect(")")
}

// expression 讀到同一層的右括號為止，不含右括號。commas 為 false 時，遇到同一層的逗號也停止。
// columns 是可以引用的欄位，預設值不能引用欄位，所以是 nil。
func (p *parser) expression(columns map[string]bool, commas bool) {
	var open []string
	for count := 0; p.err == nil; count++ {
		if len(open) == 0 && (p.peek.is(")") || p.peek.kind == tokenEnd || p.peek.is(",") && !commas) {
			if count == 0 {
				p.fail()
			}
			return
		}
		t := p.advance()
		switch t.kind {
		case tokenEnd:
			p.fail()
		case tokenString, tokenNumber:
		case tokenName:
			if !columns[t.name()] || p.peek.is("(") {
				p.fail()
			}
		case tokenWord:
			p.word(t.name(), columns)
		case tokenSymbol:
			switch text := string(t.text); text {
			case "(", "[":
				open = append(open, map[string]string{"(": ")", "[": "]"}[text])
			case ")", "]":
				if len(open) == 0 || open[len(open)-1] != text {
					p.fail()
					return
				}
				open = open[:len(open)-1]
			case ",":
			case "::":
				p.typeName()
			default:
				if !safeOperators[text] {
					p.fail()
				}
			}
		}
	}
}

// word 檢查運算式裡沒有引號的詞：關鍵字、函式或欄位，已經讀掉。
func (p *parser) word(name string, columns map[string]bool) {
	switch {
	case name == "extract" && p.peek.is("("): // EXTRACT(epoch FROM …)，FROM 只能出現在這裡
		p.expect("(")
		p.name()
		p.expect("FROM")
		p.expression(columns, true)
		p.expect(")")
	case name == "is" && p.accept("DISTINCT", "FROM"):
	case name == "is" && p.peek.is("NOT"):
		if p.advance(); p.accept("DISTINCT") {
			p.expect("FROM")
		}
	case name == "collate":
		p.collation()
	case expressionWords[name]:
	case p.peek.is("("):
		if !safeFunctions[name] {
			p.fail()
		}
	case !columns[name]:
		p.fail()
	}
}
