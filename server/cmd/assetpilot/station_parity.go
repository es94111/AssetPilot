//go:build parity

package main

import (
	"net"
	"net/http"
	"os"

	"github.com/es94111/AssetPilot/server/internal/app"
	"github.com/es94111/AssetPilot/server/internal/ids"
	"github.com/es94111/AssetPilot/server/internal/station"
)

// instrument 把時鐘、識別碼和對外連線換成雙站比對用的版本。
func instrument(o *app.Options) error {
	s, err := station.New(o.Env, os.NewFile(3, "parity-ids"))
	if err != nil {
		return err
	}
	o.Now = s.Now
	o.Jobs.NoHeartbeat = true // 左站是單獨的 Node，右站多一個執行個體會讓後台的清單對不上
	ids.Observe = s.Issued
	o.HTTP.Transport = s.Transport()
	// 套件自己開的連線同樣不能離開這台電腦。保留 *http.Transport 型別，
	// 呼叫 Clone 的程式才能照常運作。
	http.DefaultTransport = &http.Transport{DialContext: s.Dial}
	net.DefaultResolver = s.Resolver()
	return nil
}
