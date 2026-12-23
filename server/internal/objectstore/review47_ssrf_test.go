package objectstore

import (
	"net/netip"
	"testing"
)

// 同 mcpauth 的 TestReview47EmbeddedIPv4：S3 端點也沒有檢查 6to4 裡面的 IPv4。
func TestReview47EmbeddedIPv4(t *testing.T) {
	for address, inside := range map[string]string{"2002:7f00:1::1": "127.0.0.1", "2002:a9fe:a9fe::1": "169.254.169.254"} {
		if !internal(netip.MustParseAddr(address)) {
			t.Errorf("%s 裡面是 %s，不能當成公開位址", address, inside)
		}
	}
}
