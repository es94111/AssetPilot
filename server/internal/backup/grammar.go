package backup

import (
	"bytes"
	"io"

	"github.com/es94111/AssetPilot/server/internal/textx"
)

const (
	backupHeader = "-- AssetPilot PostgreSQL backup"
	// 還原的上限，匯出時也檢查，才不會產生還原不回來的備份。
	maxRestoreBytes      = 200 << 20
	maxRestoreStatements = 500_000
)

// scanner 對應 readTopLevelStatements：以分號切開陳述式，認得字串與識別名稱，並去掉行註解。
// 用 Write 餵進內容，最後呼叫 finish。
type scanner struct {
	emit  func(statement []byte) error // 內容只在這次呼叫內有效
	buf   []byte
	state scanState
	quote byte
	// commas 是這一句在字串以外的逗號數，用來提早擋下欄位太多的資料列。
	commas int
}

type scanState int

const (
	inText scanState = iota
	inQuote
	afterQuote // 剛讀到引號，下一個也是引號才是跳脫
	afterDash
	afterSlash
	inComment
)

func (s *scanner) Write(p []byte) (int, error) {
	n := len(p)
	for len(p) > 0 {
		c := p[0]
		switch s.state {
		case inQuote:
			end := bytes.IndexByte(p, s.quote)
			if end < 0 {
				s.keep(p)
				return n, nil
			}
			s.keep(p[:end+1])
			p, s.state = p[end+1:], afterQuote
			continue
		case inComment:
			end := bytes.IndexAny(p, "\r\n") // PostgreSQL 的註解遇到 \r 也結束
			if end < 0 {
				return n, nil
			}
			p, s.state = p[end:], inText
			continue
		case afterQuote:
			if c == s.quote {
				s.state = inQuote
				break
			}
			s.state = inText
			continue
		case afterDash:
			if c == '-' {
				s.state = inComment
				p = p[1:]
				continue
			}
			s.buf, s.state = append(s.buf, '-'), inText
			continue
		case afterSlash:
			if c == '*' {
				return 0, &ValidationError{"備份檔包含不支援的區塊註解"}
			}
			s.buf, s.state = append(s.buf, '/'), inText
			continue
		case inText:
			switch c {
			case '\'', '"':
				s.quote, s.state = c, inQuote
			case ',':
				s.commas++
			case '-':
				s.state = afterDash
				p = p[1:]
				continue
			case '/':
				s.state = afterSlash
				p = p[1:]
				continue
			case '$':
				return 0, &ValidationError{"備份檔包含不支援的字元序列（$）"}
			case ';':
				if err := s.emit(s.buf); err != nil {
					return 0, err
				}
				s.buf, s.commas = s.buf[:0], 0
				p = p[1:]
				continue
			}
		}
		s.keep(p[:1])
		p = p[1:]
	}
	return n, nil
}

// keep 保留一段內容。很長的一句每次加倍，比 append 預設的四分之一少留下很多用過的緩衝區。
func (s *scanner) keep(p []byte) {
	if need := len(s.buf) + len(p); need > cap(s.buf) {
		s.buf = append(make([]byte, 0, max(need, 2*cap(s.buf))), s.buf...)
	}
	s.buf = append(s.buf, p...)
}

func (s *scanner) finish() error {
	switch s.state {
	case afterDash:
		s.buf = append(s.buf, '-')
	case afterSlash:
		s.buf = append(s.buf, '/')
	}
	if len(trim(s.buf)) > 0 {
		return &ValidationError{"備份檔包含未結束的 SQL 陳述式"}
	}
	return nil
}

func trim(b []byte) []byte { return bytes.TrimFunc(b, textx.IsSpace) }

// grammar 對應 readRestorableTransaction：只接受匯出程式自己會產生的陳述式，而且要在同一個交易裡。
//
// 比 Node 嚴格。Node 用正規表示式判斷，可以在資料列或檢查條件裡夾帶任意指令。
type grammar struct {
	count        int
	begun, ended bool
	schemaRules
	// body 收到交易裡的每一句，內容只在這次呼叫內有效。nil 代表只檢查。
	body func(statement) error
}

func (g *grammar) statement(raw []byte) error {
	g.count++
	if g.count > maxRestoreStatements {
		return &LimitError{"statements"}
	}
	stmt := trim(raw)
	switch {
	case len(stmt) == 0:
		return nil
	case g.ended:
		return &ValidationError{"備份檔必須使用單一 SQL 交易"}
	case !g.begun:
		if !bytes.EqualFold(stmt, []byte("BEGIN")) {
			return &ValidationError{"備份檔缺少完整的 SQL 交易"}
		}
		g.begun = true
		return nil
	case bytes.EqualFold(stmt, []byte("COMMIT")):
		g.ended = true
		return nil
	}
	st, err := g.check(stmt)
	if err != nil || len(stmt) > maxDefinition && st.kind != kindInsert {
		return errUnexpected
	}
	if g.body != nil {
		return g.body(st)
	}
	return nil
}

func isInsert(sql []byte) bool {
	const word = "INSERT"
	sql = trim(sql[:min(len(sql), maxDefinition)])
	return len(sql) > len(word) && bytes.EqualFold(sql[:len(word)], []byte(word))
}

var errUnexpected = &ValidationError{"備份檔包含不符合預期格式的 SQL 陳述式，已拒絕還原"}

func (g *grammar) finish() error {
	if !g.begun || !g.ended {
		return &ValidationError{"備份檔缺少完整的 SQL 交易"}
	}
	if g.outside() {
		return errUnexpected
	}
	return nil
}

// checker 把匯出或上傳的內容邊讀邊檢查，超過大小上限時停止。
type checker struct {
	grammar
	scan  scanner
	bytes int64
}

// plainReader 藏起 WriteTo。字串和位元組的 Reader 會用它一次交出整份內容，就不能邊讀邊停。
type plainReader struct{ io.Reader }

func newChecker(body func(statement) error) *checker {
	c := &checker{grammar: grammar{body: body}}
	c.scan.emit = c.statement
	return c
}

func (c *checker) Write(p []byte) (int, error) {
	if c.bytes += int64(len(p)); c.bytes > maxRestoreBytes {
		return 0, &LimitError{"bytes"}
	}
	n, err := c.scan.Write(p)
	// 不等整句讀完就停止，記憶體才不會被很長的一句用掉。資料列可以有很長的文字，但欄位數有上限。
	if long, wide := len(c.scan.buf) > maxDefinition, c.scan.commas > 2*maxColumns; err == nil && (long || wide) {
		if insert := isInsert(c.scan.buf); long && !insert || wide && insert {
			return n, errUnexpected
		}
	}
	return n, err
}

func (c *checker) finish() error {
	if err := c.scan.finish(); err != nil {
		return err
	}
	return c.grammar.finish()
}
