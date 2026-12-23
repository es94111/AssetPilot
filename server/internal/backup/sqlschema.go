package backup

import (
	"strconv"
	"strings"
)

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
	// 括號前面可以出現的函式。都是內建、不讀寫檔案或資料表，結果也不會比輸入長很多的函式，
	// 所以沒有 replace、repeat、lpad、format 與 string_agg。AssetPilot 自己的結構從 5.0 起都沒有用到函式，
	// 這些是給部署者另外加的資料表使用。
	safeFunctions = words(`now clock_timestamp statement_timestamp transaction_timestamp date_trunc date_part to_timestamp
		gen_random_uuid lower upper length char_length octet_length btrim ltrim rtrim left right substr strpos
		coalesce nullif greatest least abs round floor ceil trunc mod md5 jsonb_typeof json_typeof jsonb_array_length`)
	// 運算式裡的關鍵字。SELECT、FROM、TABLE 這類可以帶出查詢的都不在內。
	expressionWords = words(`and or not is null true false any all array in like ilike collate case when then else end at time zone
		current_timestamp current_date current_time localtimestamp unknown isnull notnull`)
	safeOperators = words(`= <> != < > <= >= + - * / % || ~ ~* !~ !~* ~~ !~~ ~~* !~~* @> <@ && -> ->> #> #>> ? ?| ?& & | #`)
	// 輸入時只解析文字的型別。regclass 會查詢名稱，aclitem 會查詢角色，xml 會處理外部實體，都不在內。
	safeTypes = words(`bigint integer smallint int2 int4 int8 numeric decimal real float4 float8 boolean bool text varchar char bpchar name
		uuid json jsonb bytea date timestamptz timetz interval inet cidr macaddr tsvector money bit varbit oid
		int4range int8range numrange tsrange tstzrange daterange point`)
	indexMethods = words("btree hash gin gist brin spgist")
	indexOptions = words("fillfactor deduplicate_items buffering fastupdate gin_pending_list_limit pages_per_range autosummarize")
)

// schemaRules 檢查陳述式，並記住這份備份建立了哪些資料表和欄位。
type schemaRules struct {
	created []string
	columns map[string]map[string]bool
	total   int // 所有資料表的欄位數
	indexes map[string]int
	head    insertHead
	// needed 是刪除過或外部鍵指向的資料表。結束時都要由這份備份建立，不能動到備份以外的資料表。
	needed map[string]bool
}

// kind 是陳述式的種類。
type kind int

const (
	kindTable kind = iota
	kindForeignKey
	kindInsert
	kindOther
)

// statement 是檢查過的一句。
type statement struct {
	kind  kind
	text  []byte
	names []unqualified
	row   int // 資料列的左括號在哪裡，只有 kindInsert 才有
}

// qualified 補上所有名稱的 schema。運算子類別可能來自裝在 public 的擴充功能，publicOps 是它們的名稱。
func (st statement) qualified(publicOps map[string]bool) []byte {
	out, last := make([]byte, 0, len(st.text)+len(st.names)*len("public.")), 0
	for _, n := range st.names {
		if n.opclass != "" && !publicOps[n.opclass] {
			continue
		}
		out = append(append(out, st.text[last:n.at]...), "public."...)
		last = n.at
	}
	return append(out, st.text[last:]...)
}

func (s *schemaRules) check(text []byte) (statement, error) {
	if isInsert(text) {
		return s.insert(text)
	}
	s.head = insertHead{} // 資料表的欄位可能改變
	p, st := newParser(text), statement{kind: kindOther, text: text}
	switch {
	case p.accept("DROP", "TABLE", "IF", "EXISTS"):
		s.need(p.table())
		p.expect("CASCADE")
	case p.accept("ALTER", "TABLE"):
		table := p.table()
		columns := s.columns[table]
		if columns == nil {
			p.fail()
		}
		p.expect("ADD", "CONSTRAINT")
		p.quoted()
		if p.peek.is("FOREIGN") {
			st.kind = kindForeignKey
		}
		if p.peek.is("UNIQUE") {
			s.countIndex(p, table)
		}
		s.constraint(p, columns)
	case p.accept("CREATE"):
		if !p.accept("TABLE") {
			p.accept("UNIQUE")
			s.index(p)
			break
		}
		st.kind = kindTable
		table := p.table()
		columns := p.columns()
		if s.total += len(columns); s.total > maxAllColumns || len(s.columns) >= maxTables {
			p.fail()
		}
		if p.done() == nil {
			s.add(table, columns)
		}
	default:
		p.fail()
	}
	st.names = p.names
	return st, p.done()
}

func (s *schemaRules) need(table string) {
	if s.needed == nil {
		s.needed = map[string]bool{}
	}
	if len(s.needed) < maxTables+1 { // 比資料表的上限多，一定有一張不是備份建立的
		s.needed[table] = true
	}
}

func (s *schemaRules) countIndex(p *parser, table string) {
	if s.indexes == nil {
		s.indexes = map[string]int{}
	}
	if s.indexes[table]++; s.indexes[table] > maxIndexes {
		p.fail()
	}
}

// outside 回答有沒有用到這份備份沒有建立的資料表。
func (s *schemaRules) outside() bool {
	for table := range s.needed {
		if s.columns[table] == nil {
			return true
		}
	}
	return false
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

// columns 讀 CREATE TABLE 的欄位與主鍵。
func (p *parser) columns() map[string]bool {
	columns := map[string]bool{}
	p.expect("(")
	for p.err == nil {
		if p.accept("PRIMARY", "KEY") {
			p.list(p.quoted)
		} else {
			if columns[p.quoted()] = true; len(columns) > maxColumns {
				p.fail()
			}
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
	// padded 是會補滿長度的型別，長度要有上限。
	sized := func(padded bool) {
		if p.accept("(") {
			for p.err == nil {
				t := p.advance()
				if n, err := strconv.Atoi(string(t.text)); t.kind != tokenNumber || err != nil || padded && n > maxPadding {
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
		sized(!p.accept("varying"))
	case p.accept("timestamp"), p.accept("time"):
		sized(false)
		if !p.accept("with", "time", "zone") {
			p.accept("without", "time", "zone")
		}
	case p.peek.kind == tokenWord && safeTypes[p.peek.name()]:
		name := p.advance().name()
		sized(name == "char" || name == "bpchar")
	default:
		p.fail()
	}
	for dimensions := 0; p.accept("[", "]"); dimensions++ {
		if dimensions == 6 { // 和 PostgreSQL 相同
			p.fail()
		}
	}
}

// constraint 讀 ADD CONSTRAINT 名稱後面的定義，格式和 pg_get_constraintdef 相同。
func (s *schemaRules) constraint(p *parser, columns map[string]bool) {
	switch {
	case p.accept("CHECK"):
		p.parenthesized(columns)
		p.accept("NO", "INHERIT")
	case p.accept("UNIQUE"):
		p.accept("NULLS", "NOT", "DISTINCT")
		p.list(p.name)
		if p.accept("INCLUDE") {
			p.list(p.name)
		}
	case p.accept("FOREIGN", "KEY"):
		p.list(p.name)
		p.expect("REFERENCES")
		s.need(p.relation())
		p.list(p.name)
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
					p.list(p.name)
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
	at := p.peek.start
	name := p.name()
	if p.accept(".") {
		if name != "public" {
			p.fail()
		}
		name = p.name()
	} else {
		p.names = append(p.names, unqualified{at: at})
	}
	if !backupTable(name) {
		p.fail()
	}
	return name
}

// index 讀 CREATE [UNIQUE] 後面的索引定義，格式和 pg_get_indexdef 相同。
func (s *schemaRules) index(p *parser) {
	p.expect("INDEX")
	p.name()
	p.expect("ON")
	table := p.relation()
	columns := s.columns[table]
	if columns == nil {
		p.fail()
	}
	s.countIndex(p, table)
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
		p.list(p.name)
	}
	p.accept("NULLS", "NOT", "DISTINCT")
	if p.accept("WITH", "(") { // 例如 fillfactor='70'
		for p.err == nil {
			if !indexOptions[p.name()] {
				p.fail()
			}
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
		p.names = append(p.names, unqualified{p.peek.start, p.peek.name()})
		p.advance()
	}
	if !p.accept("DESC") {
		p.accept("ASC")
	}
	if p.accept("NULLS") && !p.accept("FIRST") {
		p.expect("LAST")
	}
}

// collation 讀定序名稱，只能是系統內建的。
func (p *parser) collation() {
	if first := p.name(); p.accept(".") {
		if first != "pg_catalog" {
			p.fail()
		}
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
//
// 括號記在 open，不用遞迴。Go 的堆疊用完時整個程式會直接結束，無法攔截。
func (p *parser) expression(columns map[string]bool, commas bool) {
	var open []byte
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
			if p.word(t.name(), columns) {
				open = append(open, ')')
			}
		case tokenSymbol:
			switch text := string(t.text); text {
			case "(":
				open = append(open, ')')
			case "[":
				open = append(open, ']')
			case ")", "]":
				if len(open) == 0 || open[len(open)-1] != text[0] {
					p.fail()
					return
				}
				open = open[:len(open)-1]
			case ",":
			case "::":
				p.typeName()
			default:
				if text == "||" {
					p.concats++
				}
				if !safeOperators[text] || p.concats > maxConcats {
					p.fail()
				}
			}
		}
		if len(open) > maxDepth {
			p.fail()
		}
	}
}

// word 檢查運算式裡沒有引號的詞：關鍵字、函式或欄位，已經讀掉。
// 連同左括號一起讀掉時回傳 true，由 expression 記住要有對應的右括號。
func (p *parser) word(name string, columns map[string]bool) (opened bool) {
	switch {
	case name == "extract" && p.peek.is("("): // EXTRACT(epoch FROM …)，FROM 只能出現在這裡
		p.expect("(")
		p.name()
		p.expect("FROM")
		return true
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
	return false
}
