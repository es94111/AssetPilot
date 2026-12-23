package servertime

import (
	"context"
	"errors"
	"net"
	"os"
	"time"
)

// Network 是校時需要的對外連線。NTP 走 UDP，不經過 core.Deps.HTTP，測試由這裡換成替身。
type Network interface {
	// LookupIPv4 查詢網域的 IPv4 位址。
	LookupIPv4(ctx context.Context, host string) ([]string, error)
	// Exchange 送出一個封包到 ip 的 NTP 連接埠，回傳收到的第一個封包。
	Exchange(ctx context.Context, ip string, packet []byte) ([]byte, error)
}

// system 使用真正的網路。
type system struct{}

func (system) LookupIPv4(ctx context.Context, host string) ([]string, error) {
	found, err := net.DefaultResolver.LookupNetIP(ctx, "ip4", host)
	if dns, ok := errors.AsType[*net.DNSError](err); ok && dns.IsNotFound {
		return nil, errors.New("getaddrinfo ENOTFOUND " + host) // 與 Node 的文字相同
	}
	out := make([]string, len(found))
	for i, ip := range found {
		out[i] = ip.Unmap().String()
	}
	return out, err
}

func (system) Exchange(ctx context.Context, ip string, packet []byte) ([]byte, error) {
	conn, err := (&net.Dialer{}).DialContext(ctx, "udp4", net.JoinHostPort(ip, "123")) // 只收這個位址的回應
	if err != nil {
		return nil, err
	}
	defer func() { _ = conn.Close() }()
	return exchange(ctx, conn, packet)
}

func exchange(ctx context.Context, conn net.Conn, packet []byte) ([]byte, error) {
	if deadline, ok := ctx.Deadline(); ok {
		if err := conn.SetDeadline(deadline); err != nil {
			return nil, err
		}
	}
	stop := context.AfterFunc(ctx, func() { _ = conn.SetDeadline(time.Unix(1, 0)) }) // 使用者離開時立刻停止等待
	defer stop()
	if _, err := conn.Write(packet); err != nil {
		return nil, err
	}
	reply := make([]byte, 512)
	n, err := conn.Read(reply)
	if errors.Is(err, os.ErrDeadlineExceeded) {
		return nil, context.DeadlineExceeded
	}
	return reply[:n], err
}
