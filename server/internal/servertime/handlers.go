package servertime

import (
	"errors"
	"math"
	"net/http"
	"os"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/jsin"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/usertime"
)

const maxBody = 1 << 20

func (s *Service) get(r *http.Request, _ auth.Identity) (*httpapi.Response, error) {
	offset, err := s.Offset(r.Context())
	if err != nil {
		return nil, err
	}
	name, zone := s.zone()
	_, east := s.d.Now().In(zone).Zone()
	return httpapi.JSON(http.StatusOK, struct {
		Snapshot              `json:",inline"`
		Timezone              string `json:"timezone"`
		TimezoneOffsetMinutes int    `json:"timezoneOffsetMinutes"`
		UptimeSeconds         int64  `json:"uptimeSeconds"`
	}{s.snapshot(offset), name, -east / 60, int64(s.uptime() / time.Second)})
}

// zone 是伺服器程式使用的時區，對應 Intl.DateTimeFormat().resolvedOptions().timeZone：
// 先看 TZ，再看 /etc/localtime 指向的檔案，都沒有時是 UTC。UTC 的其他寫法統一顯示成 UTC。
// Node 另外會把 US/Pacific 這類舊名稱換成新的，這裡照設定的名稱顯示，時差相同。
func (s *Service) zone() (string, *time.Location) {
	name := strings.TrimPrefix(s.d.Env.Get("TZ"), ":")
	if name == "" {
		if target, err := os.Readlink("/etc/localtime"); err == nil {
			_, name, _ = strings.Cut(target, "zoneinfo/")
		}
	}
	if name != "" && !utcNames[name] {
		if loc, err := usertime.Location(name); err == nil {
			return name, loc
		}
	}
	return "UTC", time.UTC
}

var utcNames = map[string]bool{
	"UTC": true, "UCT": true, "Zulu": true, "Universal": true, "Etc/UTC": true, "Etc/UCT": true, "Etc/Zulu": true, "Etc/Universal": true, "Etc/GMT": true,
}

func badRequest(text string) error { return httpapi.Reject(http.StatusBadRequest, text) }

func (s *Service) put(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	mode := jsin.Trim(jsin.String(body["mode"]))
	var offset float64 // Node 比較上限與寫稽核時還沒去掉小數
	switch mode {
	case "reset":
	case "offset":
		value, ok := body["offsetMs"]
		if offset = math.Trunc(jsin.Number(value)); !ok || !finite(offset) {
			return nil, badRequest("offsetMs 必須為數字（毫秒）")
		}
	case "target":
		target := math.NaN()
		if value, ok := body["targetMs"]; ok {
			target = jsin.Number(value)
		} else if iso := body["targetIso"]; jsin.Truthy(iso) {
			_, zone := s.zone()
			if ms, ok := parseDate(jsin.String(iso), zone); ok {
				target = float64(ms)
			}
		}
		if !finite(target) {
			return nil, badRequest("目標時間格式錯誤")
		}
		offset = target - float64(s.d.NowMS())
	default:
		return nil, badRequest("mode 必須為 reset / offset / target 其中之一")
	}
	if math.Abs(offset) > maxOffsetMS {
		return nil, badRequest(errTooFar.Error())
	}
	if err := s.setOffset(r.Context(), int64(offset), id.OwnerID); err != nil {
		return nil, err
	}
	s.d.Audit.SensitiveAction(r, id, "admin.server_time.update", "success", struct {
		Setting string `json:"setting"`
	}{"mode=" + mode + "; offsetMs=" + string(store.JSNumber(offset))})
	return httpapi.JSON(http.StatusOK, struct {
		Success  bool `json:"success"`
		Snapshot `json:",inline"`
	}{true, s.snapshot(int64(offset))})
}

func finite(x float64) bool { return !math.IsNaN(x) && !math.IsInf(x, 0) }

// sync 不寫操作稽核，與 Node 相同。
func (s *Service) sync(r *http.Request, id auth.Identity) (*httpapi.Response, error) {
	body := jsin.Read(r.Body, maxBody)
	hosts := defaultHosts
	if host := jsin.Trim(jsin.String(body["host"])); host != "" {
		hosts = []string{host}
	}
	dryRun := jsin.Truthy(body["dryRun"])
	found, err := s.queryAny(r.Context(), hosts)
	if err != nil {
		return nil, httpapi.Reject(http.StatusBadGateway, err.Error())
	}
	offset := found.OffsetMS
	if dryRun {
		if offset, err = s.Offset(r.Context()); err != nil {
			return nil, err
		}
	} else if err = s.setOffset(r.Context(), offset, id.OwnerID); errors.Is(err, errTooFar) {
		return nil, httpapi.Reject(http.StatusBadGateway, err.Error())
	} else if err != nil {
		return nil, err
	}
	// Snapshot 的 offsetMs 蓋過這次量到的值，試算時顯示的是目前生效的偏移，與 Node 相同。
	return httpapi.JSON(http.StatusOK, struct {
		Success          bool   `json:"success"`
		DryRun           bool   `json:"dryRun"`
		Host             string `json:"host"`
		ResolvedIP       string `json:"resolvedIp"`
		NTPTime          int64  `json:"ntpTime"`
		NTPTimeISO       string `json:"ntpTimeIso"`
		RoundTripDelayMS int64  `json:"roundTripDelayMs"`
		Stratum          int    `json:"stratum"`
		Snapshot         `json:",inline"`
	}{true, dryRun, found.Host, found.ResolvedIP, found.NTPTime, found.NTPTimeISO, found.RoundTripDelayMS, found.Stratum, s.snapshot(offset)})
}

var dateText = regexp.MustCompile(`^(\d{4})(?:-(\d{2})(?:-(\d{2}))?)?(?:[Tt ](\d{2}):(\d{2})(?::(\d{2})(?:\.(\d+))?)?([Zz]|[+-]\d{2}:?\d{2})?)?$`)

// parseDate 對應 new Date(字串).getTime()，local 是伺服器的時區。
//
// 只接受 ISO 8601 的寫法。日期超過當月天數時順延到下個月，與 V8 相同。
// Node 另外會猜測 "Apr 29 2026"、"2026/12/23" 這類寫法，這裡當成格式錯誤。
func parseDate(text string, local *time.Location) (int64, bool) {
	m := dateText.FindStringSubmatch(text)
	if m == nil {
		return 0, false
	}
	part := func(i, missing int) int {
		if m[i] == "" {
			return missing
		}
		n, _ := strconv.Atoi(m[i])
		return n
	}
	month, day, hour, minute, second := part(2, 1), part(3, 1), part(4, 0), part(5, 0), part(6, 0)
	ms, _ := strconv.Atoi((m[7] + "000")[:3])
	if month < 1 || month > 12 || day < 1 || day > 31 || minute > 59 || second > 59 || hour > 24 || (hour == 24 && minute+second+ms > 0) {
		return 0, false
	}
	zone := local
	switch offset := strings.ReplaceAll(m[8], ":", ""); {
	case m[4] == "" || strings.EqualFold(offset, "Z"): // 只有日期時一律是 UTC
		zone = time.UTC
	case offset != "":
		hours, _ := strconv.Atoi(offset[1:3])
		minutes, _ := strconv.Atoi(offset[3:])
		if hours > 23 || minutes > 59 {
			return 0, false
		}
		seconds := (hours*60 + minutes) * 60
		if offset[0] == '-' {
			seconds = -seconds
		}
		zone = time.FixedZone("", seconds)
	}
	return time.Date(part(1, 0), time.Month(month), day, hour, minute, second, ms*1e6, zone).UnixMilli(), true
}
