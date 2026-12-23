package backup

// 預設值、檢查條件與索引裡的運算式。允許清單在 sqlschema.go。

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
			p.named(t, columns)
		case tokenWord:
			if p.word(t, columns) {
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
				if p.peek.is("(") || p.peek.kind == tokenString { // 只有呼叫函式或指定型別才會這樣寫
					p.fail()
				}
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
func (p *parser) word(t token, columns map[string]bool) (opened bool) {
	switch name := t.name(); {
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
	default:
		p.named(t, columns)
	}
	return false
}

// named 檢查運算式裡的名稱，由後面接的內容決定它是函式、型別還是欄位，和 PostgreSQL 相同。
// 有同名的欄位也一樣：regclass 'users' 是在指定型別，和 regclass 這個欄位無關。
func (p *parser) named(t token, columns map[string]bool) {
	switch {
	case p.peek.is("("):
		p.function(t)
	case p.peek.kind == tokenString:
		if !safeTypes[t.name()] {
			p.fail()
		}
	default:
		p.column(t, columns)
	}
}

func (p *parser) function(t token) {
	if !safeFunctions[t.name()] {
		p.fail()
	}
}

// column 確認 t 是欄位。沒有引號的關鍵字不會是欄位，PostgreSQL 印出這種欄位時一定加上引號。
func (p *parser) column(t token, columns map[string]bool) {
	if !columns[t.name()] || t.kind == tokenWord && keywords[t.name()] {
		p.fail()
	}
}
