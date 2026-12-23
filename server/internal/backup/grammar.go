package backup

import (
	"bytes"
	"regexp"
	"slices"
	"strings"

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
				s.buf = append(s.buf, p...)
				return n, nil
			}
			s.buf = append(s.buf, p[:end+1]...)
			p, s.state = p[end+1:], afterQuote
			continue
		case inComment:
			end := bytes.IndexByte(p, '\n')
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
				s.buf = s.buf[:0]
				p = p[1:]
				continue
			}
		}
		s.buf = append(s.buf, c)
		p = p[1:]
	}
	return n, nil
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

// dangerousSQL 對應 DANGEROUS_SQL_SUBSTRINGS：匯出的結構定義不會出現的內容。
var dangerousSQL = []string{
	"pg_read_file", "pg_read_binary_file", "pg_ls_dir", "pg_ls_logdir", "pg_ls_waldir", "pg_stat_file",
	"pg_reload_conf", "pg_rotate_logfile", "pg_terminate_backend", "pg_cancel_backend",
	"lo_import", "lo_export", "dblink", "copy ", "\\copy", "pg_sleep", "current_setting", "set_config",
	"create function", "create procedure", "create extension", "create role", "create user",
	"alter role", "alter user", "alter system", "grant ", "revoke ", "do $", "do  $", "execute ", "copy(",
}

var (
	schemaStatements = []*regexp.Regexp{
		regexp.MustCompile(`(?i)^DROP TABLE IF EXISTS "(?:[^"]|"")+" CASCADE$`),
		regexp.MustCompile(`(?is)^CREATE TABLE "(?:[^"]|"")+" \(.*\)$`),
		regexp.MustCompile(`(?is)^ALTER TABLE "(?:[^"]|"")+" ADD CONSTRAINT "(?:[^"]|"")+" .+$`),
		regexp.MustCompile(`(?is)^CREATE (?:UNIQUE )?INDEX\s+.+\s+ON\s+.+$`),
	}
	createTable = regexp.MustCompile(`(?i)^CREATE TABLE "((?:[^"]|"")+)" \(`)
	insertInto  = regexp.MustCompile(`(?i)^INSERT INTO "(?:[^"]|"")+" \(`)
	valuesWord  = regexp.MustCompile(`(?i)\) VALUES \(`)
)

// isInsert 等於 /^INSERT INTO "…" \([\s\S]*?\) VALUES \([\s\S]*\)$/i。
// 資料可能很長，先用位元組比對，避免整份都跑正規表示式。
func isInsert(stmt []byte) bool {
	head := insertInto.FindIndex(stmt)
	if head == nil {
		return false
	}
	rest := stmt[head[1]:]
	if end := bytes.Index(rest, []byte(") VALUES (")); end >= 0 {
		rest = rest[end+len(") VALUES ("):]
	} else if found := valuesWord.FindIndex(rest); found != nil {
		rest = rest[found[1]:]
	} else {
		return false
	}
	return bytes.HasSuffix(rest, []byte(")"))
}

// grammar 對應 readRestorableTransaction：只接受匯出程式自己會產生的陳述式，而且要在同一個交易裡。
type grammar struct {
	count        int
	begun, ended bool
	created      []string
	seen         map[string]bool
	body         func(statement []byte) error // 交易裡的每一句，nil 代表只檢查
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
	if !isInsert(stmt) {
		if err := g.schemaStatement(stmt); err != nil {
			return err
		}
	}
	if g.body != nil {
		return g.body(stmt)
	}
	return nil
}

func (g *grammar) schemaStatement(stmt []byte) error {
	if !slices.ContainsFunc(schemaStatements, func(p *regexp.Regexp) bool { return p.Match(stmt) }) {
		return &ValidationError{"備份檔包含不符合預期格式的 SQL 陳述式，已拒絕還原"}
	}
	if m := createTable.FindSubmatch(stmt); m != nil {
		name := strings.ReplaceAll(string(m[1]), `""`, `"`)
		if !g.seen[name] {
			if g.seen == nil {
				g.seen = map[string]bool{}
			}
			g.seen[name] = true
			g.created = append(g.created, name)
		}
	}
	// 資料列只有字串，不會被執行，使用者的備註也可能剛好有這些字，所以只檢查結構定義。
	lower := strings.ToLower(string(stmt))
	if slices.ContainsFunc(dangerousSQL, func(s string) bool { return strings.Contains(lower, s) }) {
		return &ValidationError{"備份檔包含不允許的 SQL 內容"}
	}
	return nil
}

func (g *grammar) finish() error {
	if !g.begun || !g.ended {
		return &ValidationError{"備份檔缺少完整的 SQL 交易"}
	}
	return nil
}

// checker 把匯出或上傳的內容邊讀邊檢查，超過大小上限時停止。
type checker struct {
	grammar
	scan  scanner
	bytes int64
}

func newChecker(body func([]byte) error) *checker {
	c := &checker{grammar: grammar{body: body}}
	c.scan.emit = c.statement
	return c
}

func (c *checker) Write(p []byte) (int, error) {
	if c.bytes += int64(len(p)); c.bytes > maxRestoreBytes {
		return 0, &LimitError{"bytes"}
	}
	return c.scan.Write(p)
}

func (c *checker) finish() error {
	if err := c.scan.finish(); err != nil {
		return err
	}
	return c.grammar.finish()
}
