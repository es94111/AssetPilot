package backup

import (
	"bufio"
	"bytes"
	"compress/gzip"
	"errors"
	"hash"
	"io"
	"strconv"
	"unicode/utf16"
	"unicode/utf8"
)

// 搬遷包的 SQL 是 JSON 裡的一個字串，可能有好幾百 MB。標準庫會把整個字串放進記憶體，
// 所以這個欄位自己邊讀邊處理，其餘欄位仍交給標準庫。

// jsonText 把寫入的內容編碼成 JSON 字串，同時計算檢查碼與長度。
type jsonText struct {
	w   *bufio.Writer
	sum hash.Hash
	n   int64
}

func (t *jsonText) Write(p []byte) (int, error) {
	t.sum.Write(p)
	t.n += int64(len(p))
	start := 0
	for i, c := range p {
		if c >= 0x20 && c != '"' && c != '\\' {
			continue
		}
		_, _ = t.w.Write(p[start:i])
		start = i + 1
		switch c {
		case '"', '\\':
			_, _ = t.w.Write([]byte{'\\', c})
		case '\n':
			_, _ = t.w.WriteString(`\n`)
		default:
			_, _ = t.w.WriteString(`\u00`)
			_, _ = t.w.Write([]byte{"0123456789abcdef"[c>>4], "0123456789abcdef"[c&15]})
		}
	}
	if _, err := t.w.Write(p[start:]); err != nil {
		return 0, err
	}
	return len(p), nil
}

type countedHash struct {
	hash.Hash
	n int64
}

func (h *countedHash) Write(p []byte) (int, error) {
	h.n += int64(len(p))
	return h.Hash.Write(p)
}

var errMigrationFormat = errors.New("搬遷包內容格式錯誤")

// splitMigration 把最外層的 sql 欄位解碼後寫到 sql，回傳其餘的 JSON，sql 的位置換成空字串。
func splitMigration(source SQLSource, sql io.Writer) (rest []byte, err error) {
	file, err := source()
	if err != nil {
		return nil, err
	}
	defer func() { _ = file.Close() }()
	zip, err := gzip.NewReader(file)
	if err != nil {
		return nil, errMigrationDecrypt
	}
	s := &jsonSplitter{r: bufio.NewReaderSize(zip, 64<<10), sql: bufio.NewWriterSize(sql, 64<<10)}
	if err := s.split(); err != nil {
		return nil, err
	}
	if !s.found {
		return nil, errMigrationFormat
	}
	return s.rest.Bytes(), s.sql.Flush()
}

type jsonSplitter struct {
	r     *bufio.Reader
	sql   *bufio.Writer
	rest  bytes.Buffer
	found bool
}

func (s *jsonSplitter) split() error {
	depth, key, last := 0, false, ""
	for {
		c, err := s.r.ReadByte()
		if errors.Is(err, io.EOF) {
			return nil
		}
		if err != nil {
			return errMigrationDecrypt
		}
		switch c {
		case '{', '[':
			depth++
			key = depth == 1
		case '}', ']':
			depth--
		case ',':
			key = depth == 1
		case ':':
			key = false
		case '"':
			if depth != 1 {
				if err := s.copyString(); err != nil {
					return err
				}
				continue
			}
			if !key && last == "sql" {
				if s.found {
					return errMigrationFormat
				}
				s.found = true
				s.rest.WriteString(`""`)
				if err := s.decode(); err != nil {
					return err
				}
				continue
			}
			start := s.rest.Len()
			if err := s.copyString(); err != nil {
				return err
			}
			if key {
				last = string(s.rest.Bytes()[start+1 : s.rest.Len()-1])
			}
			continue
		}
		s.rest.WriteByte(c)
	}
}

// copyString 原樣複製一個字串，開頭的引號已經讀掉。
func (s *jsonSplitter) copyString() error {
	s.rest.WriteByte('"')
	for escaped := false; ; {
		c, err := s.r.ReadByte()
		if err != nil {
			return errMigrationFormat
		}
		s.rest.WriteByte(c)
		if c == '"' && !escaped {
			return nil
		}
		escaped = c == '\\' && !escaped
	}
}

// decode 解碼一個字串寫到 sql，開頭的引號已經讀掉。
func (s *jsonSplitter) decode() error {
	for {
		c, err := s.r.ReadByte()
		if err != nil {
			return errMigrationFormat
		}
		switch c {
		case '"':
			return nil
		case '\\':
			if err := s.escape(); err != nil {
				return err
			}
		default:
			if c < 0x20 {
				return errMigrationFormat
			}
			if err := s.sql.WriteByte(c); err != nil {
				return err
			}
		}
	}
}

func (s *jsonSplitter) escape() error {
	c, err := s.r.ReadByte()
	if err != nil {
		return errMigrationFormat
	}
	switch c {
	case '"', '\\', '/':
		return s.sql.WriteByte(c)
	case 'b':
		return s.sql.WriteByte('\b')
	case 'f':
		return s.sql.WriteByte('\f')
	case 'n':
		return s.sql.WriteByte('\n')
	case 'r':
		return s.sql.WriteByte('\r')
	case 't':
		return s.sql.WriteByte('\t')
	case 'u':
	default:
		return errMigrationFormat
	}
	r, err := s.hex()
	if err != nil {
		return err
	}
	if utf16.IsSurrogate(r) {
		// 成對才是一個字。落單的代理字元寫成 U+FFFD，和 Node 轉成 UTF-8 時相同。
		pair := rune(utf8.RuneError)
		if next, _ := s.r.Peek(6); len(next) == 6 && next[0] == '\\' && next[1] == 'u' {
			if low, err := strconv.ParseUint(string(next[2:]), 16, 16); err == nil {
				pair = utf16.DecodeRune(r, rune(low))
			}
		}
		if pair != utf8.RuneError {
			_, _ = s.r.Discard(6)
		}
		r = pair
	}
	_, err = s.sql.WriteRune(r)
	return err
}

func (s *jsonSplitter) hex() (rune, error) {
	var digits [4]byte
	if _, err := io.ReadFull(s.r, digits[:]); err != nil {
		return 0, errMigrationFormat
	}
	n, err := strconv.ParseUint(string(digits[:]), 16, 16)
	if err != nil {
		return 0, errMigrationFormat
	}
	return rune(n), nil
}
