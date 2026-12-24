package auth

import (
	"regexp"

	"github.com/es94111/AssetPilot/server/internal/jsin"
)

const unknownDevice = "未知裝置"

type devicePattern struct {
	pattern *regexp.Regexp
	name    string
}

func device(pattern, name string) devicePattern {
	return devicePattern{regexp.MustCompile("(?i)" + pattern), name}
}

var (
	appDevice = regexp.MustCompile(`(?i)AssetPilotDeviceId/([a-zA-Z0-9_-]{6,64})`)
	appUA     = regexp.MustCompile(`(?i)AssetPilot`)
	dartUA    = regexp.MustCompile(`(?i)^Dart/|\(dart:io\)`)

	appPlatforms = []devicePattern{
		device(`Android`, "AssetPilot App（Android）"),
		device(`iOS|iPhone|iPad`, "AssetPilot App（iOS）"),
	}
	systems = []devicePattern{
		device(`iPhone`, "iPhone"), device(`iPad`, "iPad"), device(`Android`, "Android"),
		device(`Windows NT`, "Windows"), device(`Mac OS X|Macintosh`, "macOS"),
		device(`CrOS`, "ChromeOS"), device(`Linux`, "Linux"),
	}
	// 順序重要：Edge 和 Chrome 的內容也含有其他瀏覽器的名稱。
	browsers = []devicePattern{
		device(`Edg(e|A|iOS)?/`, "Edge"), device(`OPR/|Opera`, "Opera"),
		device(`SamsungBrowser`, "Samsung Internet"), device(`Firefox/`, "Firefox"),
		device(`Chrome/`, "Chrome"), device(`Safari/.*Version/|Version/.*Safari/`, "Safari"),
	}
)

func firstMatch(ua string, list []devicePattern) string {
	for _, d := range list {
		if d.pattern.MatchString(ua) {
			return d.name
		}
	}
	return ""
}

// DescribeDevice 對應 describeDevice，把 User-Agent 轉成「Windows · Chrome」這類名稱。
func DescribeDevice(userAgent string) string {
	ua := jsin.Trim(userAgent)
	label := ""
	if m := appDevice.FindStringSubmatch(ua); m != nil {
		label = " · ID " + m[1][:min(len(m[1]), 8)]
	}
	if appUA.MatchString(ua) {
		if name := firstMatch(ua, appPlatforms); name != "" {
			return name + label
		}
		return "AssetPilot App" + label
	}
	if dartUA.MatchString(ua) {
		return "AssetPilot App" + label
	}
	system, browser := firstMatch(ua, systems), firstMatch(ua, browsers)
	switch {
	case system != "" && browser != "":
		return system + " · " + browser
	case system+browser != "":
		return system + browser
	}
	return unknownDevice
}
