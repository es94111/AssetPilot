//go:build !parity

package webhooks

import (
	"context"
	"net"
	"net/http"
	"net/netip"
	"time"

	"github.com/es94111/AssetPilot/server/internal/core"
)

func lookup(ctx context.Context, hostname string, timeout time.Duration) []netip.Addr {
	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	addrs, err := net.DefaultResolver.LookupNetIP(ctx, "ip", hostname)
	if err != nil {
		return nil
	}
	for i, addr := range addrs {
		addrs[i] = addr.Unmap() // 標準庫會把 IPv4 寫成 ::ffff:1.2.3.4
	}
	return addrs
}

func pinned(d *core.Deps, addr netip.Addr) http.RoundTripper {
	return newTransport(d.HTTP.Transport, addr, guardedDial(addr))
}
