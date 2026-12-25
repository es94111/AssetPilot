// Package ids 產生資料列識別碼。
package ids

import (
	"crypto/rand"
	"crypto/sha256"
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

// FromRef 由 clientRef 算出識別碼，同一本帳本的同一個 clientRef 一定相同，重送時才認得出是同一次。
//
// 主鍵是整個資料庫共用的，所以要加上擁有者：別人用了相同的 clientRef 也不會撞在一起，
// 更不能拿來試探別人有沒有這筆資料。kind 是資料的種類，不同種類也不會相同。
func FromRef(kind, ownerID, clientRef string) string {
	sum := sha256.Sum256([]byte(kind + "\x00" + ownerID + "\x00" + clientRef))
	return hex.EncodeToString(sum[:16])
}

// UUID 對應 crypto.randomUUID()，保留連字號。
func UUID() string { return hyphenate(New()) }

func hyphenate(s string) string {
	return s[:8] + "-" + s[8:12] + "-" + s[12:16] + "-" + s[16:20] + "-" + s[20:]
}
