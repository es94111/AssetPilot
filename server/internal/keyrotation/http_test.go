package keyrotation_test

import (
	"strings"
	"testing"

	"github.com/es94111/AssetPilot/server/internal/keyrotation"
	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testapi"
	"github.com/es94111/AssetPilot/server/internal/testapp"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

const path = "/api/admin/keyring-rotation"

func site(t *testing.T, env map[string]string) (*testapp.App, *store.Store) {
	t.Helper()
	s := testdb.New(t)
	testapp.User(t, s, "admin", "super")
	testapp.User(t, s, "reader", "readonly")
	testapp.User(t, s, "u1", "")
	return testapp.New(t, s, testapp.Options{Env: env}), s
}

func ring() map[string]string {
	return map[string]string{
		"KEYRING_ENABLE": "true", "KEYRING_ROOT_KEK": "MDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWY=", "API_TOKEN_ENCRYPTION_KEY": strings.Repeat("ab", 32),
	}
}

type schedule struct {
	Purpose string `json:"purpose"`
	Enabled any    `json:"enabled"`
	Days    any    `json:"intervalDays"`
}

type settings struct {
	Count     any        `json:"expectedInstanceCount"`
	Confirmed any        `json:"backupConfirmed"`
	Schedules []schedule `json:"schedules"`
}

func all(enabled any) []schedule {
	return []schedule{{"jwt", enabled, 90}, {"api-token", false, 365}, {"photo", false, 30}}
}

func TestAdminOnly(t *testing.T) {
	a, _ := site(t, nil)
	for _, method := range []string{"GET", "PUT", "POST"} {
		if w := a.Do("", method, path, nil); w.Code != 401 {
			t.Errorf("%s 沒有登入得到 %d", method, w.Code)
		}
		if w := a.Do("u1", method, path, nil); w.Code != 403 {
			t.Errorf("%s 一般使用者得到 %d", method, w.Code)
		}
	}
	if w := a.Do("reader", "GET", path, nil); w.Code != 200 {
		t.Errorf("唯讀管理員可以看，得到 %d", w.Code)
	}
	if w := a.Do("reader", "POST", path, map[string]string{"purpose": "jwt", "action": "pause"}); w.Code != 403 {
		t.Errorf("唯讀管理員不能改，得到 %d", w.Code)
	}
}

func TestSettingsValidation(t *testing.T) {
	a, s := site(t, nil)
	const count = `{"error":"Expected instance count must be between 1 and 100","code":"INVALID_INSTANCE_COUNT"}`
	const whole = `{"error":"Invalid automatic rotation settings","code":"INVALID_ROTATION_SETTINGS"}`
	const one = `{"error":"Invalid automatic rotation schedule","code":"INVALID_ROTATION_SETTINGS"}`
	for name, c := range map[string]struct {
		body   any
		status int
		want   string
	}{
		"不是 JSON":   {[]byte("{"), 400, `{"error":"無效的 JSON 請求"}`},
		"沒有內容":      {[]byte{}, 400, `{"error":"無效的 JSON 請求"}`},
		"null":      {[]byte("null"), 400, `{"error":"無效的金鑰輪換設定"}`},
		"數字":        {[]byte("5"), 400, `{"error":"無效的金鑰輪換設定"}`},
		"陣列":        {[]byte("[]"), 400, count},
		"數量是文字":     {settings{"2", true, all(false)}, 400, count},
		"數量太多":      {settings{101, true, all(false)}, 400, count},
		"確認不是布林":    {settings{1, 1, all(false)}, 400, whole},
		"少一種用途":     {settings{1, false, all(false)[:2]}, 400, whole},
		"重複的用途":     {settings{1, false, []schedule{{"jwt", false, 90}, {"jwt", false, 90}, {"photo", false, 90}}}, 400, one},
		"開關不是布林":    {settings{1, false, all("yes")}, 400, one},
		"天數有小數":     {settings{1, false, []schedule{{"jwt", false, 1.5}, {"api-token", false, 90}, {"photo", false, 90}}}, 400, one},
		"金鑰環沒有啟用":   {settings{1, true, all(true)}, 409, `{"error":"Keyring must be enabled before automatic rotation","code":"KEYRING_DISABLED"}`},
		"其中一個是null": {[]byte(`{"expectedInstanceCount":1,"backupConfirmed":true,"schedules":[null,1,"x"]}`), 400, one},
	} {
		t.Run(name, func(t *testing.T) { a.Want("admin", "PUT", path, c.body, c.status, c.want) })
	}
	if n := testdb.One[int](t, s, "SELECT count(*) FROM data_operation_audit_log WHERE action LIKE 'admin.keyring%'"); n != 0 {
		t.Errorf("失敗的修改留下 %d 筆稽核", n)
	}
}

type status struct {
	Schedules []struct {
		Purpose   string `json:"purpose"`
		Enabled   bool   `json:"enabled"`
		Paused    bool   `json:"paused"`
		NextRunAt int64  `json:"nextRunAt"`
		ErrorCode string `json:"lastErrorCode"`
		UpdatedBy string `json:"updatedBy"`
	} `json:"schedules"`
	Confirmed   int64  `json:"backupConfirmedAt"`
	ConfirmedBy string `json:"backupConfirmedBy"`
}

type saved struct {
	Success bool   `json:"success"`
	Status  status `json:"status"`
}

func TestEnableAndPause(t *testing.T) {
	a, s := site(t, ring())
	a.Want("admin", "PUT", path, settings{1, false, all(true)}, 409,
		`{"error":"Confirm that database backups are configured and tested before enabling scheduled rotation","code":"BACKUP_NOT_CONFIRMED"}`)
	now, day := testapp.Now.UnixMilli(), int64(86_400_000)
	out := testapi.Read[saved](t, a.Do("admin", "PUT", path, settings{2, true, all(true)}), 200)
	jwt := out.Status.Schedules[1]
	if !out.Success || jwt.Purpose != "jwt" || !jwt.Enabled || jwt.NextRunAt != now+90*day || jwt.UpdatedBy != "admin" || out.Status.Confirmed != now || out.Status.ConfirmedBy != "admin" {
		t.Fatalf("得到 %+v", out)
	}
	// 照片金鑰沒有設定，不能開啟，而且整份設定都不變。
	a.Want("admin", "PUT", path, settings{7, false, []schedule{{"jwt", false, 90}, {"api-token", false, 90}, {"photo", true, 30}}}, 409,
		`{"error":"No active photo key is available","code":"ACTIVE_KEY_MISSING"}`)
	if n := testdb.One[int](t, s, "SELECT expected_instance_count FROM keyring_rotation_settings"); n != 2 {
		t.Errorf("失敗的修改改到了設定：%d", n)
	}
	// 只改其他設定時，已經排定的時間不變。之前確認過備份就不必再確認。
	testdb.Exec(t, s, "UPDATE keyring_rotation_schedules SET next_run_at = 5 WHERE purpose = 'jwt'")
	out = testapi.Read[saved](t, a.Do("admin", "PUT", path, settings{3, false, all(true)}), 200)
	if out.Status.Schedules[1].NextRunAt != 5 || out.Status.ConfirmedBy != "admin" {
		t.Errorf("得到 %+v", out)
	}

	const invalid = `{"error":"無效的用途或操作"}`
	for _, body := range []any{[]byte("null"), []byte("[]"), map[string]any{"purpose": "einvoice", "action": "pause"}, map[string]any{"purpose": "jwt", "action": "stop"}, map[string]any{"purpose": "jwt"}} {
		a.Want("admin", "POST", path, body, 400, invalid)
	}
	out = testapi.Read[saved](t, a.Do("admin", "POST", path, map[string]string{"purpose": "jwt", "action": "pause"}), 200)
	if row := out.Status.Schedules[1]; !row.Paused || row.ErrorCode != "ADMIN_PAUSED" {
		t.Errorf("得到 %+v", row)
	}
	// 和 Node 相同，["pause"] 通過檢查後當成繼續。
	out = testapi.Read[saved](t, a.Do("admin", "POST", path, map[string]any{"purpose": "jwt", "action": []string{"pause"}}), 200)
	if row := out.Status.Schedules[1]; row.Paused || row.ErrorCode != "" {
		t.Errorf("得到 %+v", row)
	}
	const want = `admin.keyring_rotation.settings_update {"changed_fields":"expectedInstanceCount,backupConfirmation,scheduleSettings"}
admin.keyring_rotation.settings_update {"changed_fields":"expectedInstanceCount,backupConfirmation,scheduleSettings"}
admin.keyring_rotation.pause {"purpose":"jwt","changed_fields":"paused"}
admin.keyring_rotation.resume {"purpose":"jwt","changed_fields":"resumed"}`
	rows, err := s.Pool.Query(t.Context(), "SELECT action || ' ' || metadata FROM data_operation_audit_log WHERE action LIKE 'admin.keyring%' AND role = 'super_admin' ORDER BY ctid")
	if err != nil {
		t.Fatal(err)
	}
	var lines []string
	for rows.Next() {
		var line string
		if err := rows.Scan(&line); err != nil {
			t.Fatal(err)
		}
		lines = append(lines, line)
	}
	if got := strings.Join(lines, "\n"); got != want || rows.Err() != nil {
		t.Errorf("稽核\n%s\n應為\n%s", got, want)
	}
}

// 對應 Node 的「JWT rotation accepts active, previous, and legacy tokens」：輪替後不會有人被登出。
func TestLoginsSurviveRotation(t *testing.T) {
	a, s := site(t, ring())
	before := a.Token("admin")
	r := keyrotation.From(a.Deps)
	for range 2 {
		id, err := r.Prepare(t.Context(), "jwt")
		if err != nil {
			t.Fatal(err)
		}
		if err := r.Activate(t.Context(), id, true); err != nil {
			t.Fatal(err)
		}
		if p, err := r.Run(t.Context(), id, nil, nil); err != nil || p.Status != "completed" {
			t.Fatalf("得到 %+v %v", p, err)
		}
		if w := a.Do("admin", "GET", path, nil); w.Code != 200 {
			t.Fatalf("輪替前的登入失效：%d %s", w.Code, w.Body)
		}
	}
	if fresh := a.Token("u1"); strings.Split(fresh, ".")[0] == strings.Split(before, ".")[0] {
		t.Error("新的登入應該使用新金鑰")
	}
	if w := a.Do("u1", "GET", "/api/accounts", nil); w.Code != 200 {
		t.Errorf("新的登入得到 %d", w.Code)
	}
	testdb.Exec(t, s, "UPDATE keyring_keys SET status = 'retired' WHERE purpose = 'jwt' AND status = 'previous'")
	if w := a.Do("admin", "GET", path, nil); w.Code != 401 {
		t.Errorf("退役的金鑰不能再用，得到 %d", w.Code)
	}
}
