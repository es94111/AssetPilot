package push

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/auth"
	"github.com/es94111/AssetPilot/server/internal/httpapi"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 手機跟著登入走。登出、換人登入、復原帳號之後，原本的人不會再送到那支手機。
func TestPhoneFollowsLogin(t *testing.T) {
	db := testdb.New(t)
	for _, u := range []string{"u1", "u2"} {
		testdb.User(t, db, u)
	}
	s, g := phoneService(t, db, phoneEnv())
	first := signIn(t, db, "u1", "a")
	enroll(t, s, first, android, fid1)
	enroll(t, s, first, android, fid1) // 每次打開 App 都會登記
	old := testdb.One[string](t, db, "SELECT id FROM push_devices")

	enroll(t, s, signIn(t, db, "u2", "b"), android, fid1) // 同一支手機換人
	if got := enrolled(t, db); got != "u2:b:android:"+fid1 {
		t.Fatalf("登記的是 %s", got)
	}
	if testdb.One[string](t, db, "SELECT id FROM push_devices") == old {
		t.Error("換人後識別碼沒有換，送出中的結果會記到新的人身上")
	}
	if out := send(t, s, "u1", dividendEvent("d")); out.status != statusNoSubscription || len(g.take()) != 0 {
		t.Errorf("換人後仍送給原本的人：%+v", out)
	}
	if n := recorded(t, db, dividendEvent("d")); n != 0 {
		t.Errorf("沒有裝置時不該留下紀錄：%d", n)
	}

	// 權杖更新後只留新的。
	second := signIn(t, db, "u2", "b")
	enroll(t, s, second, android, fid2)
	if got := enrolled(t, db); got != "u2:b:android:"+fid2 {
		t.Errorf("更新後是 %s", got)
	}
	// 遠端登出，不用等 App 回報。
	testdb.Exec(t, db, "UPDATE login_sessions SET revoked_at = 5 WHERE id = 'b'")
	if out := send(t, s, "u2", dividendEvent("d")); out.status != statusNoSubscription {
		t.Errorf("登出後的結果 %+v", out)
	}
	if err := s.register(t.Context(), second, android, fid2); err == nil {
		t.Error("登出後還能登記")
	}
	// 登入過期不算登出，太久沒打開 App 才停。掃描時清掉用不到的。
	enroll(t, s, signIn(t, db, "u2", "c"), ios, iphone)
	testdb.Exec(t, db, "UPDATE login_sessions SET expires_at = 5, last_seen_at = 5 WHERE id = 'c'")
	if out := send(t, s, "u2", dividendEvent("e")); out.delivered != 1 {
		t.Errorf("登入過期後的結果 %+v", out)
	}
	if _, err := s.RunAll(t.Context()); err != nil || enrolled(t, db) != "u2:c:ios:"+iphone[:27] {
		t.Errorf("清理後是 %s（%v）", enrolled(t, db), err)
	}
	testdb.Exec(t, db, "UPDATE push_devices SET updated_at = $1", s.staleBefore()-1)
	if out := send(t, s, "u2", dividendEvent("f")); out.status != statusNoSubscription {
		t.Errorf("太久沒打開的結果 %+v", out)
	}
	if _, err := s.RunAll(t.Context()); err != nil || enrolled(t, db) != "" {
		t.Errorf("清理後是 %s（%v）", enrolled(t, db), err)
	}
}

func TestDeviceEndpoints(t *testing.T) {
	db := testdb.New(t)
	for _, u := range []string{"u1", "u2"} {
		testdb.User(t, db, u)
	}
	s, g := phoneService(t, db, phoneEnv())
	do := func(s *Service, user, method, path, body string) *httptest.ResponseRecorder {
		rt, h := httpapi.NewRouter("push", http.NotFoundHandler()), handlers{s.d, s}
		for pattern, handler := range map[string]func(*http.Request, auth.Identity) (*httpapi.Response, error){
			"GET /api/push/device": h.device, "PUT /api/push/device": h.registerDevice, "DELETE /api/push/device": h.removeDevice, "POST /api/push/device/test": h.testDevice,
		} {
			rt.API("push", pattern, s.d.Access.User(handler))
		}
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		r.Header.Set("Cookie", "authToken="+user)
		w := httptest.NewRecorder()
		rt.ServeHTTP(w, r)
		return w
	}
	want := func(w *httptest.ResponseRecorder, status int, body string) {
		t.Helper()
		if got := strings.TrimSpace(w.Body.String()); w.Code != status || got != body {
			t.Errorf("得到 %d %s\n應為 %d %s", w.Code, got, status, body)
		}
	}
	const settings = `{"android":true,"ios":true,"firebase":{"projectId":"asset-test","appId":"` + appID + `","apiKey":"` + apiKey + `","senderId":"1234567890"},"registered":%t}`
	const path, body = "/api/push/device", `{"platform":"android","token":"` + fid1 + `"}`
	w := do(s, "u1", "GET", path, "")
	want(w, 200, fmt.Sprintf(settings, false))
	if w.Header().Get("Cache-Control") != "no-store" {
		t.Error("回應可能被快取")
	}
	want(do(s, "u1", "POST", path+"/test", ""), 409, `{"error":"這支手機還沒有打開通知","code":"NoSubscription"}`)
	for _, bad := range []string{
		``, `{}`, `{"platform":"windows","token":"` + fid1 + `"}`, `{"platform":"android","token":"short"}`, `{"platform":"android","token":["a"]}`,
		`{"platform":"android","token":"` + strings.Repeat("a", 513) + `"}`, `{"platform":"ios","token":"` + iphone + `/../x"}`, `{"platform":"ios","token":"` + fid1 + `"}`,
	} {
		if w := do(s, "u1", "PUT", path, bad); w.Code != 400 {
			t.Errorf("%.60s 得到 %d %s", bad, w.Code, w.Body)
		}
	}
	want(do(s, "u1", "PUT", path, body), 200, `{"ok":true}`)
	want(do(s, "u1", "GET", path, ""), 200, fmt.Sprintf(settings, true))
	want(do(s, "u2", "GET", path, ""), 200, fmt.Sprintf(settings, false)) // 別人看不到
	want(do(s, "u1", "POST", path+"/test", ""), 200, `{"ok":true}`)
	if calls := g.take(); len(calls) != 1 || !strings.Contains(calls[0].body, `"target":"notifications"`) {
		t.Errorf("測試通知送出 %v", calls)
	}
	g.reply(403, `{"error":{"status":"PERMISSION_DENIED"}}`)
	want(do(s, "u1", "POST", path+"/test", ""), 502, `{"error":"手機推播的設定有問題：FCM PERMISSION_DENIED","code":"PushFailed"}`)
	want(do(s, "u2", "DELETE", path, ""), 200, `{"ok":true,"removed":0}`)
	want(do(s, "u1", "DELETE", path, ""), 200, `{"ok":true,"removed":1}`)
	want(do(s, "u1", "PUT", path, `{"platform":"ios","token":"`+strings.ToUpper(iphone)+`"}`), 200, `{"ok":true}`)
	if got := testdb.One[string](t, db, "SELECT token FROM push_devices"); got != iphone {
		t.Errorf("存成 %s", got)
	}

	plain, _ := phoneService(t, db, nil)
	want(do(plain, "u2", "GET", path, ""), 200, `{"android":false,"ios":false,"firebase":null,"registered":false}`)
	want(do(plain, "u2", "PUT", path, body), 409, `{"error":"這個網站沒有開放手機通知","code":"PushUnavailable"}`)
}

// 很多人同時用同一個權杖登記，最後只能有一個人擁有。一個人最多留二十支。
func TestRegisterTogether(t *testing.T) {
	db := testdb.NewSize(t, testdb.Workers)
	s, _ := phoneService(t, db, phoneEnv())
	people := make([]auth.Identity, testdb.Workers)
	for i := range people {
		user := fmt.Sprint("p", i)
		testdb.User(t, db, user)
		people[i] = signIn(t, db, user, "session-"+user)
	}
	errs := make([]error, testdb.Workers)
	testdb.Together(testdb.Workers, func(i int) { errs[i] = s.register(t.Context(), people[i], android, fid1) })
	for _, err := range errs {
		if err != nil {
			t.Error(err)
		}
	}
	if n := testdb.One[int](t, db, "SELECT count(*) FROM push_devices"); n != 1 {
		t.Errorf("有 %d 個人擁有同一支手機", n)
	}
	testdb.User(t, db, "many")
	for i := range maxDevices + 3 {
		enroll(t, s, signIn(t, db, "many", fmt.Sprint("m", i)), android, fmt.Sprintf("installation-%02d", i))
	}
	if n := testdb.One[int](t, db, "SELECT count(*) FROM push_devices WHERE user_id = 'many'"); n != maxDevices {
		t.Errorf("留下 %d 支", n)
	}
}

// 資料表沒有外部鍵。刪除帳號時同時登記，不能留下還會通知的手機；真的留下的也要清掉。
func TestRegisterWhileAccountIsDeleted(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s, g := phoneService(t, db, phoneEnv())
	id := signIn(t, db, "u1", "a")
	tx, err := db.Pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(context.WithoutCancel(t.Context())) }()
	for _, sql := range []string{ // 和 userdata.DeleteUser 的順序相同
		"SELECT 1 FROM users WHERE id = 'u1' FOR UPDATE", "DELETE FROM push_devices WHERE user_id = 'u1'",
		"DELETE FROM login_sessions WHERE user_id = 'u1'", "DELETE FROM users WHERE id = 'u1'",
	} {
		if _, err := tx.Exec(t.Context(), sql); err != nil {
			t.Fatal(err)
		}
	}
	done := make(chan error, 1)
	go func() { done <- s.register(t.Context(), id, android, fid1) }()
	for testdb.One[int](t, db, "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'") == 0 {
		time.Sleep(10 * time.Millisecond)
	}
	if err := tx.Commit(t.Context()); err != nil {
		t.Fatal(err)
	}
	if err := <-done; err == nil || enrolled(t, db) != "" {
		t.Errorf("帳號刪除後登記的結果 %v，留下 %s", err, enrolled(t, db))
	}

	// 退回 v8.1 期間刪除的帳號會留下手機。
	testdb.Exec(t, db, "INSERT INTO push_devices (id, user_id, session_id, platform, token, created_at, updated_at) VALUES ('d', 'u1', 'a', 'android', $1, $2, $2)", fid1, noon.UnixMilli())
	if devices, err := s.devicesOf(t.Context(), "u1"); err != nil || len(devices) != 0 || len(g.take()) != 0 {
		t.Errorf("還會通知 %v（%v）", devices, err)
	}
	if _, err := s.RunAll(t.Context()); err != nil || enrolled(t, db) != "" {
		t.Errorf("清理後留下 %s（%v）", enrolled(t, db), err)
	}
}

// 停用手機推播，也沒有瀏覽器推播可用時，留下的識別碼仍要刪除。
func TestOldPhonesAreRemovedWithoutChannels(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s, _ := phoneService(t, db, phoneEnv())
	enroll(t, s, signIn(t, db, "u1", "a"), android, fid1)
	testdb.Exec(t, db, "UPDATE login_sessions SET revoked_at = 5")
	testdb.Exec(t, db, "INSERT INTO web_push_vapid_config (id, public_key, created_at) VALUES (1, 'another-key', 1)")
	closed, _ := phoneService(t, db, nil)
	if n, err := closed.RunAll(t.Context()); err != nil || n != 0 || enrolled(t, db) != "" {
		t.Errorf("掃描 %d 人（%v），留下 %s", n, err, enrolled(t, db))
	}
}

// 測試通知送到一半離開頁面，裝置失效的結果仍要存下來。
func TestLeavingDuringTestKeepsResult(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	s, g := phoneService(t, db, phoneEnv())
	id := signIn(t, db, "u1", "a")
	enroll(t, s, id, android, fid1)
	ctx, leave := context.WithCancel(t.Context())
	g.answer = func(call) (int, string) {
		leave()
		return 404, `{"error":{"status":"NOT_FOUND","details":[{"errorCode":"UNREGISTERED"}]}}`
	}
	_, _ = handlers{d: s.d, s: s}.testDevice(httptest.NewRequestWithContext(ctx, "POST", "/", nil), id)
	if got := enrolled(t, db); got != "" {
		t.Errorf("留下失效的手機 %s", got)
	}
}
