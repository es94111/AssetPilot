package servertime

import (
	"context"
	"encoding/binary"
	"encoding/json"
	"errors"
	"net"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

var now = time.UnixMilli(1_798_000_000_000)

// ahead 是比本機快 d 的伺服器回應。
func ahead(d time.Duration) []byte {
	b := make([]byte, packetSize)
	b[0], b[1] = 0x1c, 2
	at := now.Add(d)
	for _, i := range []int{32, 40} {
		binary.BigEndian.PutUint32(b[i:], uint32(at.Unix()+epochSeconds))
	}
	return b
}

func TestSync(t *testing.T) {
	db := testdb.New(t)
	network := &fakeNetwork{addresses: []string{"8.8.4.4"}, reply: ahead(2 * time.Second)}
	s := New(&core.Deps{Store: db, Now: func() time.Time { return now }, Env: config.FromMap(nil)})
	s.net = network
	do := func(body string) (int, string) {
		resp, err := s.sync(httptest.NewRequestWithContext(t.Context(), "POST", "/", strings.NewReader(body)), auth.Identity{OwnerID: "root"})
		if reject, ok := errors.AsType[*httpapi.RejectError](err); ok {
			resp, err = reject.Response, nil
		}
		if err != nil {
			t.Fatal(err)
		}
		return resp.Status, string(resp.Body)
	}
	offset := func() int64 {
		v, err := s.Offset(t.Context())
		if err != nil {
			t.Fatal(err)
		}
		return v
	}
	check := func(body string, dryRun bool, shown int64) {
		t.Helper()
		status, text := do(body)
		var got struct {
			Success          bool   `json:"success"`
			DryRun           bool   `json:"dryRun"`
			Host             string `json:"host"`
			ResolvedIP       string `json:"resolvedIp"`
			NTPTime          int64  `json:"ntpTime"`
			OffsetMS         int64  `json:"offsetMs"`
			EffectiveNow     int64  `json:"effectiveNow"`
			RealNow          int64  `json:"realNow"`
			RoundTripDelayMS *int64 `json:"roundTripDelayMs"`
			Stratum          int    `json:"stratum"`
		}
		if err := json.Unmarshal([]byte(text), &got); err != nil || status != 200 {
			t.Fatalf("%d %s", status, text)
		}
		if !got.Success || got.DryRun != dryRun || got.Host != "clock.example.test" || got.ResolvedIP != "8.8.4.4" || got.NTPTime != now.UnixMilli()+2000 || got.OffsetMS != shown ||
			got.EffectiveNow != got.RealNow+shown || got.RoundTripDelayMS == nil || got.Stratum != 2 {
			t.Errorf("%s 得到 %s", body, text)
		}
	}
	// 試算不寫入，顯示的 offsetMs 是目前生效的值。
	check(`{"host":"Clock.Example.test","dryRun":true}`, true, 0)
	if offset() != 0 {
		t.Error("試算改了偏移")
	}
	check(`{"host":"Clock.Example.test"}`, false, 2000)
	if got := testdb.One[string](t, db, "SELECT server_time_offset || ' ' || updated_by FROM system_settings"); got != "2000 root" {
		t.Errorf("資料庫是 %s", got)
	}
	// 沒有指定主機時依序嘗試預設的四台。
	network.lookups, network.err = nil, errors.New("失敗")
	status, text := do("")
	if status != 502 || !slices.Equal(network.lookups, defaultHosts) || !strings.Contains(text, "tw.pool.ntp.org: 失敗；pool.ntp.org: 失敗；") || offset() != 2000 {
		t.Errorf("%d %s %v", status, text, network.lookups)
	}
	network.err, network.reply = nil, ahead(20*366*24*time.Hour)
	if status, text := do(`{"host":"clock.example.test"}`); status != 502 || !strings.Contains(text, errTooFar.Error()) || offset() != 2000 {
		t.Errorf("超過 10 年應拒絕：%d %s", status, text)
	}
}

// 用本機的 UDP 驗證真正的收送、逾時，以及使用者離開時立刻停止。
func TestExchange(t *testing.T) {
	server, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = server.Close() }()
	go func() {
		b := make([]byte, 512)
		for {
			n, from, err := server.ReadFrom(b)
			if err != nil {
				return
			}
			if n == packetSize {
				_, _ = server.WriteTo(ahead(0), from)
			}
		}
	}()
	send := func(ctx context.Context, packet []byte) ([]byte, error) {
		conn, err := net.Dial("udp4", server.LocalAddr().String())
		if err != nil {
			t.Fatal(err)
		}
		defer func() { _ = conn.Close() }()
		return exchange(ctx, conn, packet)
	}
	if reply, err := send(t.Context(), make([]byte, packetSize)); err != nil || !slices.Equal(reply, ahead(0)) {
		t.Errorf("得到 %x、%v", reply, err)
	}
	short, cancel := context.WithTimeout(t.Context(), 50*time.Millisecond)
	defer cancel()
	if _, err := send(short, []byte("沒有回應")); !errors.Is(err, context.DeadlineExceeded) {
		t.Errorf("應逾時：%v", err)
	}
	gone, leave := context.WithCancel(t.Context())
	time.AfterFunc(50*time.Millisecond, leave)
	began := time.Now()
	if _, err := send(gone, []byte("沒有回應")); err == nil || time.Since(began) > 5*time.Second {
		t.Errorf("使用者離開後仍在等待：%v", err)
	}
}
