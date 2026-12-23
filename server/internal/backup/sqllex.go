package backup

import (
	"bytes"
	"errors"
	"strings"
)

// 上限都遠大於實際的資料庫，只用來擋住刻意做得很大、很深的內容。
const (
	maxDepth      = 100     // 括號的層數
	maxColumns    = 1600    // 一張表的欄位數，和 PostgreSQL 相同
	maxTables     = 5_000   // 一份備份的資料表數
	maxAllColumns = 200_000 // 一份備份的欄位總數
	maxIndexes    = 64      // 一張表的索引與唯一限制，每一個都會再占一份空間
	maxConcats    = 16      // 一句裡的 ||，避免把內容接成好幾倍
	maxPadding    = 1_000   // char(n) 與 bit(n) 會補滿長度
	maxDefinition = 1 << 20 // 資料列以外的一句。PostgreSQL 解析時會放大上百倍，太長會用光資料庫的記憶體
)

// 逐字讀取一句 SQL。規則和 PostgreSQL 在 standard_conforming_strings = on 時相同，
// 還原的交易一開始就會設定成 on。看不懂的寫法一律拒絕，不猜。

type tokenKind int

const (
	tokenEnd    tokenKind = iota
	tokenWord             // 沒有引號的名稱或關鍵字
	tokenName             // 有雙引號的名稱
	tokenString           // 一般的單引號字串
	tokenNumber
	tokenSymbol // 括號、逗號與運算子
)

type token struct {
	kind  tokenKind
	text  []byte
	start int // 在陳述式裡的位置
}

// is 比對符號，或不分大小寫比對關鍵字。
func (t token) is(text string) bool {
	return t.kind == tokenSymbol && string(t.text) == text || t.kind == tokenWord && strings.EqualFold(string(t.text), text)
}

// name 是名稱真正的內容。沒有引號時 PostgreSQL 會轉成小寫。
func (t token) name() string {
	switch t.kind {
	case tokenWord:
		return strings.ToLower(string(t.text))
	case tokenName:
		return strings.ReplaceAll(string(t.text[1:len(t.text)-1]), `""`, `"`)
	}
	return ""
}

var errSyntax = errors.New("備份檔包含不支援的 SQL 寫法")

type lexer struct {
	b   []byte
	pos int
}

func isWordStart(c byte) bool {
	return c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c == '_' || c >= 0x80
}
func isDigit(c byte) bool { return c >= '0' && c <= '9' }
func isBlank(c byte) bool { return c == ' ' || c == '\n' || c == '\t' || c == '\r' }

const operatorChars = "+-*/<>=~!@#%^&|`?:"

func (l *lexer) at(i int) byte {
	if i < len(l.b) {
		return l.b[i]
	}
	return 0
}

// next 讀下一個詞。名稱或數字緊接著引號時拒絕：E'…'、B'…'、U&"…" 這些寫法的規則和一般字串不同。
func (l *lexer) next() (token, error) {
	for isBlank(l.at(l.pos)) {
		l.pos++
	}
	if l.pos == len(l.b) {
		return token{}, nil
	}
	start, c := l.pos, l.b[l.pos]
	take := func(kind tokenKind) (token, error) { return token{kind, l.b[start:l.pos], start}, nil }
	switch {
	case c == '\'' || c == '"':
		for l.pos++; ; l.pos++ {
			end := bytes.IndexByte(l.b[l.pos:], c)
			if end < 0 {
				return token{}, errSyntax
			}
			if l.pos += end + 1; l.at(l.pos) != c {
				break
			}
		}
		if next := l.at(l.pos); next == '\'' || next == '"' || isWordStart(next) || isDigit(next) {
			return token{}, errSyntax
		}
		if c == '"' {
			return take(tokenName)
		}
		return take(tokenString)
	case isWordStart(c):
		for isWordStart(l.at(l.pos)) || isDigit(l.at(l.pos)) {
			l.pos++
		}
		if next := l.at(l.pos); next == '\'' || next == '"' || next == '$' {
			return token{}, errSyntax
		}
		return take(tokenWord)
	case isDigit(c):
		l.number()
		if next := l.at(l.pos); next == '\'' || next == '"' || next == '.' || isWordStart(next) || isDigit(next) {
			return token{}, errSyntax
		}
		return take(tokenNumber)
	case bytes.IndexByte([]byte("(),[]."), c) >= 0:
		l.pos++
		return take(tokenSymbol)
	case strings.IndexByte(operatorChars, c) >= 0:
		for l.pos < len(l.b) && strings.IndexByte(operatorChars, l.b[l.pos]) >= 0 {
			l.pos++
		}
		return take(tokenSymbol)
	}
	return token{}, errSyntax
}

// number 讀整數、小數與指數，例如 1、0.5、1e+21。
func (l *lexer) number() {
	digits := func() {
		for isDigit(l.at(l.pos)) {
			l.pos++
		}
	}
	digits()
	if l.at(l.pos) == '.' && isDigit(l.at(l.pos+1)) {
		l.pos++
		digits()
	}
	if c := l.at(l.pos); c == 'e' || c == 'E' {
		exponent := l.pos + 1
		if s := l.at(exponent); s == '+' || s == '-' {
			exponent++
		}
		if isDigit(l.at(exponent)) {
			l.pos = exponent
			digits()
		}
	}
}

// parser 在 lexer 上多看一個詞。
type parser struct {
	lex   lexer
	peek  token
	err   error
	names []unqualified
	// concats 是這一句用了幾次 ||。
	concats int
}

// unqualified 是沒有寫 schema 的名稱。執行時要補上，否則 PostgreSQL 會先找 pg_catalog，
// 寫入 "pg_proc" 就會寫進系統目錄。opclass 是索引運算子類別的名稱，資料表是空字串。
type unqualified struct {
	at      int
	opclass string
}

func newParser(statement []byte) *parser {
	p := &parser{lex: lexer{b: statement}}
	p.advance()
	return p
}

// advance 往前一個詞，回傳原本的那個。出錯之後一直停在結尾，錯誤留在 err。
func (p *parser) advance() token {
	current := p.peek
	if p.err == nil {
		p.peek, p.err = p.lex.next()
	}
	if p.err != nil {
		p.peek = token{}
	}
	return current
}

func (p *parser) fail() {
	if p.err == nil {
		p.err = errSyntax
	}
	p.peek = token{}
}

// accept 依序比對，全部符合才往前。只用在第一個詞就能決定的地方。
func (p *parser) accept(words ...string) bool {
	if !p.peek.is(words[0]) {
		return false
	}
	p.expect(words...)
	return true
}

func (p *parser) expect(words ...string) {
	for _, word := range words {
		if !p.peek.is(word) {
			p.fail()
			return
		}
		p.advance()
	}
}

// quoted 讀一個有雙引號的名稱。
func (p *parser) quoted() string {
	if p.peek.kind != tokenName {
		p.fail()
		return ""
	}
	return p.advance().name()
}

// name 讀一個名稱，有沒有引號都可以。
func (p *parser) name() string {
	if p.peek.kind != tokenName && p.peek.kind != tokenWord {
		p.fail()
		return ""
	}
	return p.advance().name()
}

// table 讀一個有雙引號、沒有寫 schema 的資料表名稱。
//
// pg_ 開頭的是系統目錄，assetpilot_migration_ 開頭的是這個資料庫自己的版本紀錄，備份都不能碰。
func (p *parser) table() string {
	at := p.peek.start
	name := p.quoted()
	if !backupTable(name) {
		p.fail()
	}
	p.names = append(p.names, unqualified{at: at})
	return name
}

func backupTable(name string) bool {
	return name != "" && !strings.HasPrefix(name, "pg_") && !strings.HasPrefix(name, "assetpilot_migration_")
}

// list 讀「(名稱, 名稱)」。
func (p *parser) list(one func() string) (names []string) {
	p.expect("(")
	for p.err == nil {
		if names = append(names, one()); len(names) > maxColumns {
			p.fail()
		}
		if !p.accept(",") {
			break
		}
	}
	p.expect(")")
	return names
}

// done 確認整句都讀完了。
func (p *parser) done() error {
	if p.err == nil && p.peek.kind != tokenEnd {
		p.fail()
	}
	return p.err
}

// insertHead 是上一句 INSERT 到 VALUES 為止的內容。同一張表的資料列開頭都相同，檢查一次就好。
type insertHead struct {
	text    []byte
	names   []unqualified
	columns int
}

// insert 只接受匯出程式寫出的一列資料：值只能是 NULL、TRUE、FALSE、數字或一般字串。
//
// 只能寫入這份備份自己建立的資料表，而且每個欄位都要寫出來，和匯出程式相同。漏掉的欄位會用預設值，
// 很長的預設值就能讓很小的檔案寫出很大的資料。重複的欄位由 PostgreSQL 拒絕。
func (s *schemaRules) insert(text []byte) (statement, error) {
	head := &s.head
	if len(head.text) == 0 || !bytes.HasPrefix(text, head.text) {
		p := newParser(text)
		p.expect("INSERT", "INTO")
		own := s.columns[p.table()]
		names := p.list(p.quoted)
		for _, name := range names {
			if !own[name] {
				p.fail()
			}
		}
		if len(names) != len(own) {
			p.fail()
		}
		p.expect("VALUES")
		if p.err != nil {
			return statement{}, p.err
		}
		*head = insertHead{bytes.Clone(text[:p.peek.start]), p.names, len(names)}
	}
	p := &parser{lex: lexer{b: text, pos: len(head.text)}}
	p.advance()
	p.expect("(")
	values := 0
	for p.err == nil {
		p.value()
		values++
		if !p.accept(",") {
			break
		}
	}
	p.expect(")")
	if head.columns != values {
		p.fail()
	}
	return statement{kind: kindInsert, text: text, names: head.names, row: len(head.text)}, p.done()
}

func (p *parser) value() {
	switch {
	case p.peek.kind == tokenString, p.peek.is("NULL"), p.peek.is("TRUE"), p.peek.is("FALSE"):
	case p.peek.is("-"):
		if p.advance(); p.peek.kind != tokenNumber {
			p.fail()
		}
	case p.peek.kind != tokenNumber:
		p.fail()
	}
	p.advance()
}
