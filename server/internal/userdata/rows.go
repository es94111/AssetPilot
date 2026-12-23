package userdata

import (
	"bytes"
	"encoding/json/jsontext"
	"errors"
	"fmt"
	"io"
)

// 資料部分的上限。備份檔由使用者上傳，幾十 KB 就能解壓縮成好幾 GB，所以每一項都要有上限。
//
// 依大帳號推算：一筆交易匯出約 600 位元組，50 萬筆約 300 MB（每天 50 筆、連續記 27 年）。
// 其他表都比交易少很多，加上標籤連結、發票品項與股票後仍在 500 MB 以內，上限取兩倍。
const (
	maxDataBytes = 1 << 30 // data/*.json 與 manifest.json 解開後的總量
	maxManyRows  = 1_000_000
	maxRows      = 200_000
	maxRowBytes  = 1 << 20 // 最長的是備註與還款明細，一般不到 1 KB
	maxRowDepth  = 16      // 目前匯出的每一欄都是單一的值，沒有巢狀
	readAhead    = 64 << 10
)

// manyRows 是筆數會隨交易增加的表，上限是 maxManyRows，其他表是 maxRows。
var manyRows = map[string]bool{"transactions": true, tagLinksTable: true}

func rowLimit(table string) int {
	if manyRows[table] {
		return maxManyRows
	}
	return maxRows
}

// row 是備份檔裡的一列，只有資料表真正有的欄位。
// 值是 nil、string、float64、bool，或還沒解開的物件與陣列（jsontext.Value）。
type row map[string]any

var errRowTooLarge = errors.New("單一列超過上限")

// cappedReader 限制兩次 reset 之間最多讀出多少，解析器才不會為了很長的一列一直加大緩衝區。
type cappedReader struct {
	r    io.Reader
	left int
}

func (c *cappedReader) reset() { c.left = maxRowBytes + readAhead }

func (c *cappedReader) Read(p []byte) (int, error) {
	if c.left <= 0 {
		return 0, errRowTooLarge
	}
	n, err := c.r.Read(p[:min(len(p), c.left)])
	c.left -= n
	return n, err
}

// rowReader 逐列讀取一張表的 JSON 陣列，任何時候記憶體裡只有一列。
type rowReader struct {
	name    string // data/xxx.json，錯誤訊息用
	src     *cappedReader
	dec     *jsontext.Decoder
	columns map[string]bool
	limit   int
	count   int // 陣列裡的項目數，包含不是物件的
	list    bool
}

func newRowReader(r io.Reader, table string, columns map[string]bool) *rowReader {
	src := &cappedReader{r: r}
	src.reset()
	return &rowReader{
		name: dataFile(table), src: src, columns: columns, limit: rowLimit(table),
		// 重複的欄位以最後一個為準，壞字元換成 U+FFFD，和 JavaScript 相同。
		dec: jsontext.NewDecoder(src, jsontext.AllowDuplicateNames(true), jsontext.AllowInvalidUTF8(true)),
	}
}

func dataFile(table string) string { return "data/" + table + ".json" }

// next 讀出下一列，讀完時回傳 io.EOF。不是物件的項目會略過；整份不是陣列時當成沒有資料。
//
// 欄位名稱要和資料表完全相同，其他的一律忽略。資料庫不分大小寫，
// 若接受 TRANSACTION_ID，只看 transaction_id 的檢查就會漏掉。
func (r *rowReader) next() (row, error) {
	v, err := r.read()
	var syntax *jsontext.SyntacticError
	switch {
	case errors.Is(err, errRowTooLarge):
		return nil, bundleError(fmt.Sprintf("%s 有一列超過 %d MB，無法還原", r.name, maxRowBytes>>20))
	case errors.As(err, &syntax):
		return nil, r.malformed()
	}
	return v, err
}

func (r *rowReader) malformed() error {
	return bundleError(r.name + " 格式錯誤，備份檔可能已損毀")
}

func (r *rowReader) read() (row, error) {
	if !r.list {
		if r.dec.PeekKind() != '[' {
			if err := r.dec.SkipValue(); err != nil {
				return nil, r.unexpectedEnd(err)
			}
			return nil, r.end()
		}
		if _, err := r.dec.ReadToken(); err != nil {
			return nil, r.unexpectedEnd(err)
		}
		r.list = true
	}
	for {
		r.src.reset()
		kind := r.dec.PeekKind()
		if kind == ']' {
			if _, err := r.dec.ReadToken(); err != nil {
				return nil, err
			}
			return nil, r.end()
		}
		if r.count++; r.count > r.limit {
			return nil, bundleError(fmt.Sprintf("%s 超過 %d 列，無法還原", r.name, r.limit))
		}
		if kind == '{' {
			return r.object()
		}
		if err := r.dec.SkipValue(); err != nil {
			return nil, r.unexpectedEnd(err)
		}
	}
}

// end 確認後面沒有多餘的內容。
func (r *rowReader) end() error {
	_, err := r.dec.ReadToken()
	if err == nil {
		return r.malformed()
	}
	return err // 正常是 io.EOF
}

// unexpectedEnd 把還沒開始就結束的內容（空檔案）視為格式錯誤，不能當成正常讀完。
func (r *rowReader) unexpectedEnd(err error) error {
	if errors.Is(err, io.EOF) {
		return r.malformed()
	}
	return err
}

func (r *rowReader) object() (row, error) {
	if _, err := r.dec.ReadToken(); err != nil {
		return nil, err
	}
	out := row{}
	for r.dec.PeekKind() != '}' {
		token, err := r.dec.ReadToken()
		if err != nil {
			return nil, err
		}
		name := token.String()
		if !r.columns[name] {
			if err := r.dec.SkipValue(); err != nil {
				return nil, err
			}
			continue
		}
		if out[name], err = r.value(); err != nil {
			return nil, err
		}
	}
	_, err := r.dec.ReadToken()
	return out, err
}

func (r *rowReader) value() (any, error) {
	if kind := r.dec.PeekKind(); kind == '{' || kind == '[' {
		v, err := r.dec.ReadValue()
		if err != nil {
			return nil, err
		}
		if depth(v) > maxRowDepth {
			return nil, bundleError(fmt.Sprintf("%s 的巢狀超過 %d 層，無法還原", r.name, maxRowDepth))
		}
		return jsontext.Value(bytes.Clone(v)), nil
	}
	token, err := r.dec.ReadToken()
	if err != nil {
		return nil, err
	}
	switch token.Kind() {
	case '"':
		return token.String(), nil
	case '0':
		n, err := token.Float()
		if err != nil { // 超出範圍，例如 1e999
			return nil, r.malformed()
		}
		return n, nil
	case 't', 'f':
		return token.Bool(), nil
	}
	return nil, nil
}

// depth 計算物件與陣列的層數，v 已經是合法的 JSON。
func depth(v []byte) (deepest int) {
	level, text := 0, false
	for i := 0; i < len(v); i++ {
		switch c := v[i]; {
		case text && c == '\\':
			i++
		case c == '"':
			text = !text
		case text:
		case c == '{' || c == '[':
			level++
			deepest = max(deepest, level)
		case c == '}' || c == ']':
			level--
		}
	}
	return deepest
}
