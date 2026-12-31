package usersettings

import (
	"fmt"
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const startPath = "/api/user/settings/start"

func TestSaveStart(t *testing.T) {
	t.Parallel()
	s, a := homeAPI(t)
	want := func(body, putAway string) {
		t.Helper()
		a.Want("u", "PUT", startPath, body, 200, `{"putAway":[`+putAway+`]}`)
	}
	want(`{"name":"list","putAway":true}`, `"list"`) // 還沒有設定列的人會新增一列
	want(`{"name":"back:personal:2026-08-20","putAway":true}`, `"list","back:personal:2026-08-20"`)
	want(`{"name":"list","putAway":true}`, `"back:personal:2026-08-20","list"`) // 再收一次不會變成兩個
	want(`{"name":"list","putAway":false}`, `"back:personal:2026-08-20"`)
	want(`{"name":"list","putAway":false}`, `"back:personal:2026-08-20"`)
	want(`{"name":"balance","putAway":true}`, `"back:personal:2026-08-20","balance"`) // 清單裡的一件事
	want(`{"name":"balance","putAway":false}`, `"back:personal:2026-08-20"`)
	for _, body := range []string{``, `{}`, `[]`, `{"putAway":true}`, `{"name":"start","putAway":true}`, `{"name":"list ","putAway":true}`, `{"name":"back:a\nb:2026-08-20","putAway":true}`, `{"name":"back:` + strings.Repeat("a", 101) + `:2026-08-20","putAway":true}`, `{"name":["list"],"putAway":true}`} {
		a.Want("u", "PUT", startPath, body, 400, `{"error":"ValidationError","field":"name","message":"沒有這一張引導卡"}`)
	}
	a.Want("u", "PUT", startPath, `{"name":"list","putAway":1}`, 400, `{"error":"ValidationError","field":"putAway","message":"putAway 要是 true 或 false"}`)
	a.Want("", "PUT", startPath, `{"name":"list","putAway":true}`, 401, `{"error":"未登入"}`)

	// 首頁的版面和引導卡互不覆蓋。
	const home = `{"order":["goals","recent","spending","netWorth","upcoming","heatmap","invest"],"hidden":["recent"]}`
	a.Want("u", "PUT", homePath, home, 200, home)
	want(`{"name":"list","putAway":true}`, `"back:personal:2026-08-20","list"`)
	if got := layoutText(t, s); got != `{"home":`+home+`,"start":{"putAway":["back:personal:2026-08-20","list"]}}` {
		t.Errorf("存成 %s", got)
	}
	// 只留最近的 50 張。
	for i := range maxPutAway {
		if w := a.Do("u", "PUT", startPath, fmt.Sprintf(`{"name":"back:L%d:2026-08-20","putAway":true}`, i)); w.Code != 200 {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
	}
	if got := PutAway(layoutText(t, s)); len(got) != maxPutAway || got[0] != "back:L0:2026-08-20" {
		t.Errorf("留下 %d 張，最早的是 %s", len(got), got[0])
	}
}

// 存的內容可能是舊的、被改過或壞掉的。
func TestPutAway(t *testing.T) {
	for layout, want := range map[string]string{
		``: "", `x`: "", `[]`: "", `{"start":1}`: "", `{"start":{"putAway":"list"}}`: "", `{"start":{"putAway":["list",1,"list","back:L:2026-08-20"]}}`: "list back:L:2026-08-20",
	} {
		if got := strings.Join(PutAway(layout), " "); got != want {
			t.Errorf("%s 得到 %q，應為 %q", layout, got, want)
		}
	}
}

// 同時收起好幾張，一張都不能少。
func TestSaveStartTogether(t *testing.T) {
	t.Parallel()
	s, a := homeAPI(t)
	testdb.Together(8, func(i int) {
		if w := a.Do("u", "PUT", startPath, fmt.Sprintf(`{"name":"back:L%d:2026-08-20","putAway":true}`, i)); w.Code != 200 {
			t.Errorf("%d %s", w.Code, w.Body)
		}
	})
	if got := PutAway(layoutText(t, s)); len(got) != 8 {
		t.Errorf("只留下 %v", got)
	}
}
