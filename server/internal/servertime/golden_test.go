package servertime

import (
	"context"
	"encoding/hex"
	"fmt"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/golden"
)

func TestHostMatchesNode(t *testing.T) {
	for _, c := range golden.Load[struct{ Host, Out, Error string }](t, "ntp-host") {
		out, err := validateHost(c.Host)
		if text := message(err); out != c.Out || text != c.Error {
			t.Errorf("%q 得到 %q、%q，應為 %q、%q", c.Host, out, text, c.Out, c.Error)
		}
	}
}

func message(err error) string {
	if err == nil {
		return ""
	}
	return err.Error()
}

// fakeNetwork 用固定的位址與回應代替 DNS 和 UDP。
type fakeNetwork struct {
	addresses []string
	reply     []byte
	err       error
	lookups   []string
	sent      string
}

func (n *fakeNetwork) LookupIPv4(_ context.Context, host string) ([]string, error) {
	n.lookups = append(n.lookups, host)
	return n.addresses, n.err
}

func (n *fakeNetwork) Exchange(_ context.Context, ip string, packet []byte) ([]byte, error) {
	n.sent = fmt.Sprintf("%x 123 %s", packet, ip)
	return n.reply, n.err
}

func TestReplyMatchesNode(t *testing.T) {
	good := 0
	for i, c := range golden.Load[struct {
		Host, Reply, Sent, Error string
		Addresses                []string
		SentAt, ReceivedAt       int64
		Out                      reading
	}](t, "ntp-reply") {
		reply, err := hex.DecodeString(c.Reply)
		if err != nil {
			t.Fatal(err)
		}
		network := &fakeNetwork{addresses: c.Addresses, reply: reply}
		clock := []int64{c.SentAt, c.ReceivedAt}
		s := &Service{net: network, d: &core.Deps{Now: func() time.Time {
			now := time.UnixMilli(clock[0])
			clock = clock[1:]
			return now
		}}}
		got, err := s.query(t.Context(), c.Host)
		if message(err) != c.Error || network.sent != c.Sent || (err == nil && got != c.Out) {
			t.Fatalf("第 %d 筆 %s 得到 %+v、%v、%q，應為 %+v、%q、%q", i, c.Host, got, err, network.sent, c.Out, c.Error, c.Sent)
		}
		if err == nil {
			good++
		}
	}
	if good < 500 {
		t.Errorf("只有 %d 筆成功的回應", good)
	}
}

func TestDateMatchesNode(t *testing.T) {
	for _, c := range golden.Load[struct {
		Value string
		Out   *int64
	}](t, "js-date") {
		got, ok := parseDate(c.Value, time.UTC)
		if ok != (c.Out != nil) || (ok && got != *c.Out) {
			t.Errorf("parseDate(%q) = %d、%v，應為 %v", c.Value, got, ok, c.Out)
		}
	}
	newYork, err := time.LoadLocation("America/New_York")
	if err != nil {
		t.Fatal(err)
	}
	// 沒有時區的時刻用伺服器時區，只有日期時是 UTC。
	for text, want := range map[string]string{"2026-12-23T10:00": "2026-12-23T15:00:00Z", "2026-12-23": "2026-12-23T00:00:00Z", "2026-12-23 10:00:00Z": "2026-12-23T10:00:00Z"} {
		if ms, ok := parseDate(text, newYork); !ok || time.UnixMilli(ms).UTC().Format(time.RFC3339) != want {
			t.Errorf("%s 得到 %s，應為 %s", text, time.UnixMilli(ms).UTC(), want)
		}
	}
}
