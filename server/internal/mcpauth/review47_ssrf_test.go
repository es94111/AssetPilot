package mcpauth

import "testing"

// INT-06：6to4 位址（2002::/16）裡面藏著 IPv4，webhooks.IsBlockedIPAddress 會檢查，這裡沒有。
// 只有走得通 6to4 的主機才連得到，但兩處的規則應該相同。
func TestReview47EmbeddedIPv4(t *testing.T) {
	for address, inside := range map[string]string{
		"2002:7f00:1::1": "127.0.0.1", "2002:a9fe:a9fe::1": "169.254.169.254", "2002:c0a8:101::1": "192.168.1.1",
	} {
		if isPublicIP(address) {
			t.Errorf("%s 裡面是 %s，不能當成公開位址", address, inside)
		}
	}
	for _, address := range []string{"::1", "::ffff:127.0.0.1", "64:ff9b::7f00:1", "fc00::1", "fe80::1", "127.0.0.1", "169.254.169.254"} {
		if isPublicIP(address) {
			t.Errorf("%s 應該擋下", address)
		}
	}
}
