package webhooks

import "testing"

func TestReviewPublicTargetsStillWork(t *testing.T) {
	for _, u := range []string{
		"https://hooks.slack.com/services/T0/B0/x", "https://discord.com/api/webhooks/1/x?wait=true", "https://example.com:8443/hook",
		"https://8.8.8.8/hook", "https://[2606:4700:4700::1111]/hook", "https://[2606:4700:4700::1111]:8443/hook", "https://[::ffff:8.8.8.8]/hook",
		"https://[64:ff9b::808:808]/hook", "https://測試.example.com/hook", "https://user-host.ts.net/hook",
	} {
		if got, err := ValidateURL(u); err != nil {
			t.Errorf("%s 應可使用：%v（%s）", u, err, got)
		}
	}
	for ip, blocked := range map[string]bool{
		"8.8.8.8": false, "1.1.1.1": false, "2606:4700:4700::1111": false, "2404:6800:4008::200e": false, "2a03:2880::1": false,
		"::ffff:8.8.8.8": false, "::8.8.8.8": false, "::ffff:0:8.8.8.8": false, "64:ff9b::8.8.8.8": false, "2002:808:808::1": false,
		"::ffff:10.0.0.1": true, "::10.0.0.1": true, "::ffff:0:127.0.0.1": true, "64:ff9b::a9fe:a9fe": true, "2002:7f00:1::": true,
		"::1234:8.8.8.8": true, "::1:8.8.8.8": true, "fd00::1": true, "fe80::1": true, "ff02::1": true, "2001:db8::1": true, "::1": true, "::": true,
		"100.100.100.200": true, "169.254.169.254": true, "0.0.0.0": true, "fe80::1%eth0": true,
	} {
		if got := IsBlockedIPAddress(ip); got != blocked {
			t.Errorf("%s 擋下 %v，預期 %v", ip, got, blocked)
		}
	}
}
