package servertime

import (
	"context"
	"encoding/binary"
	"errors"
	"net/netip"
	"slices"
	"strings"
	"time"

	"golang.org/x/text/cases"
	"golang.org/x/text/language"

	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/money"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const (
	packetSize   = 48
	epochSeconds = 2_208_988_800 // 1900 年到 1970 年的秒數
	ntpTimeout   = 3 * time.Second
	dnsTimeout   = 5 * time.Second
)

var defaultHosts = []string{"tw.pool.ntp.org", "pool.ntp.org", "time.google.com", "time.cloudflare.com"}

// reserved 對應 isPrivateOrReservedIpv4。管理員可以指定主機，擋下內部網路的位址，
// 才不會被用來探測伺服器所在的網路。
var reserved = func() []netip.Prefix {
	var out []netip.Prefix
	for _, v := range []string{
		"0.0.0.0/8", "10.0.0.0/8", "127.0.0.0/8", "100.64.0.0/10", "169.254.0.0/16", "172.16.0.0/12", "192.168.0.0/16",
		"192.0.0.0/24", "192.0.2.0/24", "198.18.0.0/15", "198.51.100.0/24", "203.0.113.0/24", "224.0.0.0/3",
	} {
		out = append(out, netip.MustParsePrefix(v))
	}
	return out
}()

func public(ip string) bool {
	addr, err := netip.ParseAddr(ip)
	return err == nil && addr.Is4() && !slices.ContainsFunc(reserved, func(p netip.Prefix) bool { return p.Contains(addr) })
}

func isIPv4(host string) bool {
	addr, err := netip.ParseAddr(host)
	return err == nil && addr.Is4()
}

// validateHost 對應 validateNtpHost。錯誤文字會直接顯示給管理員。
func validateHost(host string) (string, error) {
	host = cases.Lower(language.Und).String(jsin.Trim(host))
	switch {
	case host == "":
		return "", errors.New("NTP host 不可為空")
	case strings.ContainsAny(host, `:/\@`):
		return "", errors.New("NTP host 僅支援 IPv4 或 FQDN")
	case isIPv4(host):
		if !public(host) {
			return "", errors.New("NTP host 不可指向私有或保留 IPv4")
		}
	case !validName(host):
		return "", errors.New("NTP host 格式錯誤")
	}
	return host, nil
}

// validName 對應 isValidFqdn，host 已經是小寫。
func validName(host string) bool {
	if len(host) > 253 {
		return false
	}
	host = strings.TrimSuffix(host, ".")
	for _, local := range []string{".localhost", ".local", ".internal"} {
		if strings.HasSuffix(host, local) {
			return false
		}
	}
	labels := strings.Split(host, ".")
	return len(labels) >= 2 && !slices.ContainsFunc(labels, func(label string) bool {
		return label == "" || len(label) > 63 || label[0] == '-' || label[len(label)-1] == '-' ||
			strings.Trim(label, "abcdefghijklmnopqrstuvwxyz0123456789-") != ""
	})
}

// reading 對應 NtpQueryResult。
type reading struct {
	Host             string `json:"host"`
	ResolvedIP       string `json:"resolvedIp"`
	NTPTime          int64  `json:"ntpTime"`
	NTPTimeISO       string `json:"ntpTimeIso"`
	OffsetMS         int64  `json:"offsetMs"`
	RoundTripDelayMS int64  `json:"roundTripDelayMs"`
	Stratum          int    `json:"stratum"`
}

// queryAny 對應 queryAnyNtp：依序嘗試，全部失敗時列出每一台的原因。
func (s *Service) queryAny(ctx context.Context, hosts []string) (reading, error) {
	var problems []string
	for _, host := range hosts {
		r, err := s.query(ctx, host)
		if err == nil {
			return r, nil
		}
		problems = append(problems, host+": "+err.Error())
	}
	return reading{}, errors.New("所有 NTP 伺服器查詢失敗：" + strings.Join(problems, "；"))
}

// query 對應 queryNtp。連線到檢查過的位址，不會再查一次網域，避免檢查後位址被換掉。
func (s *Service) query(ctx context.Context, host string) (reading, error) {
	host, err := validateHost(host)
	if err != nil {
		return reading{}, err
	}
	ip, err := s.resolve(ctx, host)
	if err != nil {
		return reading{}, err
	}
	packet := make([]byte, packetSize)
	packet[0] = 0x1b // 第 3 版，用戶端模式
	ctx, cancel := context.WithTimeout(ctx, ntpTimeout)
	defer cancel()
	sent := s.d.NowMS()
	reply, err := s.net.Exchange(ctx, ip, packet)
	received := s.d.NowMS()
	if errors.Is(err, context.DeadlineExceeded) {
		return reading{}, errors.New("NTP 查詢逾時")
	}
	if err != nil {
		return reading{}, err
	}
	r, err := decode(reply, sent, received)
	r.Host, r.ResolvedIP = host, ip
	return r, err
}

func (s *Service) resolve(ctx context.Context, host string) (string, error) {
	if isIPv4(host) {
		return host, nil
	}
	ctx, cancel := context.WithTimeout(ctx, dnsTimeout)
	defer cancel()
	found, err := s.net.LookupIPv4(ctx, host)
	switch {
	case err != nil:
		return "", err
	case len(found) == 0:
		return "", errors.New("NTP host 無 IPv4 DNS 紀錄")
	case !slices.ContainsFunc(found, func(ip string) bool { return !public(ip) }):
		return found[0], nil
	}
	return "", errors.New("NTP host 解析到私有或保留 IPv4")
}

// decode 計算伺服器時間與本機的差距，sent 與 received 是本機的毫秒時間。
func decode(reply []byte, sent, received int64) (reading, error) {
	switch {
	case len(reply) < packetSize:
		return reading{}, errors.New("NTP 回應長度不足")
	case reply[0]&7 != 4:
		return reading{}, errors.New("NTP 回應模式錯誤")
	case reply[0]>>6 == 3 || reply[1] == 0: // 伺服器還沒校時
		return reading{}, errors.New("NTP 伺服器回應無效")
	}
	transmitted, ok := timestamp(reply[40:])
	if !ok {
		return reading{}, errors.New("NTP 回應缺少傳送時間")
	}
	arrived, ok := timestamp(reply[32:])
	if !ok {
		arrived = transmitted
	}
	from, to := float64(sent), float64(received)
	offset := int64(money.JSRound(((arrived - from) + (transmitted - to)) / 2))
	at := received + offset
	return reading{
		NTPTime: at, NTPTimeISO: usertime.ISOMillis(at), OffsetMS: offset,
		RoundTripDelayMS: int64(money.JSRound(max(0, (to-from)-(transmitted-arrived)))), Stratum: int(reply[1]),
	}, nil
}

// timestamp 對應 readNtpTimestamp，換算成 1970 年起的毫秒。float64(...) 避免 arm64 合併運算。
func timestamp(b []byte) (float64, bool) {
	seconds, fraction := binary.BigEndian.Uint32(b), binary.BigEndian.Uint32(b[4:])
	ms := float64((float64(seconds)-epochSeconds)*1000) + float64(float64(fraction)/(1<<32)*1000)
	return ms, seconds != 0 || fraction != 0
}
