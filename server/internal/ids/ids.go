// Package ids 產生資料列識別碼。
package ids

import (
	"crypto/rand"
	"encoding/hex"
)

// New 對應 Node 的 uid()：UUID v4 去掉連字號，共 32 個小寫十六進位字元。
func New() string {
	var b [16]byte
	rand.Read(b[:])
	b[6], b[8] = b[6]&0x0f|0x40, b[8]&0x3f|0x80
	s := hex.EncodeToString(b[:])
	issued(s)
	return s
}

// UUID 對應 crypto.randomUUID()，保留連字號。
func UUID() string { return hyphenate(New()) }

func hyphenate(s string) string {
	return s[:8] + "-" + s[8:12] + "-" + s[12:16] + "-" + s[16:20] + "-" + s[20:]
}
