//go:build parity

package servertime

import (
	"context"
	"encoding/binary"
	"errors"
	"os"
	"path/filepath"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
)

// 雙站比對的 Go 站不能連外網，NTP 又不經過 d.HTTP，所以在這裡放一份和 clock.mjs
// 相同的 DNS 與 UDP 替身，運行秒數也固定為 60。網域檢查、封包解析與寫入仍是正式程式。
// 用建置標籤切換，正式執行檔裡沒有這條路。
func substitute(s *Service) {
	s.uptime = func() time.Duration { return time.Minute }
	s.net = clockServer{s.d}
}

type clockServer struct{ d *core.Deps }

func (clockServer) LookupIPv4(_ context.Context, host string) ([]string, error) {
	if host != "clock.example.test" {
		return nil, errors.New("雙站比對沒有準備這個網域")
	}
	return []string{"192.0.1.1"}, nil
}

func (c clockServer) Exchange(_ context.Context, ip string, packet []byte) ([]byte, error) {
	if ip != "192.0.1.1" || len(packet) != packetSize || packet[0] != 0x1b {
		return nil, errors.New("雙站比對沒有準備這個請求")
	}
	if err := record(c.d.Env); err != nil {
		return nil, err
	}
	reply := make([]byte, packetSize)
	reply[0], reply[1] = 0x1c, 2
	seconds := uint32(c.d.Now().Unix() + epochSeconds + 2)
	for _, at := range []int{32, 40} {
		binary.BigEndian.PutUint32(reply[at:], seconds)
	}
	return reply, nil
}

// record 和 clock.mjs 一樣，在呼叫紀錄留下 ntp，twins.mjs 會核對次數。
func record(env config.Env) error {
	f, err := os.OpenFile(filepath.Join(env.Get("HOME"), env.Get("PARITY_LOG")+".calls"), os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	_, err = f.WriteString("ntp\n")
	return errors.Join(err, f.Close())
}
