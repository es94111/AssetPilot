package adminsystem_test

import (
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const clock = "/api/admin/server-time"

// 固定時鐘是 2026-12-23T04:26:40Z，也就是 start。
func TestServerTime(t *testing.T) {
	s := open(t, testdb.New(t), nil)
	const zero = `"realNow":1798000000000,"realNowIso":"2026-12-23T04:26:40.000Z","effectiveNow":1798000000000,"effectiveNowIso":"2026-12-23T04:26:40.000Z","offsetMs":0`
	const half = `"realNow":1798000000000,"realNowIso":"2026-12-23T04:26:40.000Z","effectiveNow":1798000000500,"effectiveNowIso":"2026-12-23T04:26:40.500Z","offsetMs":500`
	s.want("root", "GET", clock, "", 200, `{`+zero+`,"timezone":"Asia/Taipei","timezoneOffsetMinutes":-480,"uptimeSeconds":0}`)
	for _, c := range []struct{ body, reply, setting string }{
		{`{"mode":" offset ","offsetMs":"500.9"}`, half, "mode=offset; offsetMs=500"},
		{`{"mode":"reset"}`, zero, "mode=reset; offsetMs=0"},
		{`{"mode":"target","targetMs":1798000000500.5}`, half, "mode=target; offsetMs=500.5"},
		{`{"mode":"target","targetIso":"2026-12-23T12:26:40.500+08:00"}`, half, "mode=target; offsetMs=500"},
		{`{"mode":"target","targetIso":"2026-12-23T12:26:40.500"}`, half, "mode=target; offsetMs=500"}, // 沒有時區時用伺服器時區
	} {
		s.want("root", "PUT", clock, c.body, 200, `{"success":true,`+c.reply+`}`)
		if got, want := s.audits(), `root admin.server_time.update {"setting":"`+c.setting+`"}`; got != want {
			t.Errorf("%s 的稽核是 %s，應為 %s", c.body, got, want)
		}
	}
	for body, message := range map[string]string{
		``: "mode 必須為 reset / offset / target 其中之一", `{"mode":"x"}`: "mode 必須為 reset / offset / target 其中之一",
		`{"mode":"offset"}`: "offsetMs 必須為數字（毫秒）", `{"mode":"offset","offsetMs":"abc"}`: "offsetMs 必須為數字（毫秒）",
		`{"mode":"target"}`: "目標時間格式錯誤", `{"mode":"target","targetIso":"昨天"}`: "目標時間格式錯誤", `{"mode":"target","targetMs":"x","targetIso":"2026-12-23"}`: "目標時間格式錯誤",
		`{"mode":"offset","offsetMs":315360000001}`: "偏移量超過 ±10 年上限", `{"mode":"offset","offsetMs":-1e300}`: "偏移量超過 ±10 年上限",
	} {
		s.want("root", "PUT", clock, body, 400, fail(message))
	}
	if w := s.do("root", "PUT", clock, `{"mode":"offset","offsetMs":-315360000000}`); w.Code != 200 {
		t.Errorf("剛好 10 年應接受：%d %s", w.Code, w.Body)
	}
	if got := testdb.One[string](t, s.db, "SELECT server_time_offset || ' ' || updated_at || ' ' || updated_by FROM system_settings"); got != "-315360000000 1798000000000 root" {
		t.Errorf("資料庫是 %s", got)
	}
	// 登入期限等其他功能不受偏移影響，工作階段仍然有效。
	if w := s.do("root", "GET", clock, ""); w.Code != 200 || !strings.Contains(w.Body.String(), `"offsetMs":-315360000000`) {
		t.Errorf("%d %s", w.Code, w.Body)
	}
}

// 私有位址在連線之前就擋下，不會真的送出封包。
func TestSyncRejectsPrivateHosts(t *testing.T) {
	s := open(t, testdb.New(t), nil)
	for host, reason := range map[string]string{
		"127.0.0.1": "NTP host 不可指向私有或保留 IPv4", "::1": "NTP host 僅支援 IPv4 或 FQDN", "db.internal": "NTP host 格式錯誤",
	} {
		s.want("root", "POST", clock+"/ntp-sync", `{"host":" `+host+` "}`, 502, fail("所有 NTP 伺服器查詢失敗："+host+": "+reason))
	}
}
