//go:build parity

package ids

// Observe 收到每個新識別碼（含連字號），雙站比對才能把兩站的識別碼對起來。
// 對應 offline.mjs 對 crypto.randomUUID 的包裝。只有 parity 標籤的測試版有這個變數。
var Observe func(uuid string)

func issued(compact string) {
	if Observe != nil {
		Observe(hyphenate(compact))
	}
}
