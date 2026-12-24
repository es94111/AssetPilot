package config

import (
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

// 請求由一邊處理、工作卻交給另一邊時，固定收支與報表會悄悄停擺，所以啟動時要說出來。
func TestUnattended(t *testing.T) {
	for _, c := range []struct{ routes, jobs, want string }{
		{"", "", ""}, {"all", strings.Join(Jobs(), ","), ""}, {"accounts, login", "recurring", ""},
		{"all", "", "recurring,stock-recurring,stock-price,webhook,audit-prune,reports"},
		{" all ,x", "recurring,webhook,push", "stock-recurring,stock-price,audit-prune,reports"},
		{" ", "recurring,restic", "recurring"},
	} {
		if got := strings.Join(Unattended(FromMap(map[string]string{"GO_ROUTES": c.routes, "ASSETPILOT_GO_JOBS": c.jobs})), ","); got != c.want {
			t.Errorf("%+v 得到 %q", c, got)
		}
	}
}

func TestEnv(t *testing.T) {
	t.Setenv("ASSETPILOT_ENV_TEST", "os")
	if got := FromOS().Get("ASSETPILOT_ENV_TEST"); got != "os" {
		t.Fatalf("FromOS = %q", got)
	}
	e := FromMap(map[string]string{"EMPTY": ""})
	if _, ok := e.Lookup("EMPTY"); !ok {
		t.Error("有設定但為空字串，應視為已設定")
	}
	if _, ok := e.Lookup("ASSETPILOT_ENV_TEST"); ok {
		t.Error("FromMap 不應讀到執行環境的變數")
	}
	for value, want := range map[string]bool{"": true, "production": true, "development": false, "test": false} {
		if got := FromMap(map[string]string{"NODE_ENV": value}).Production(); got != want {
			t.Errorf("NODE_ENV=%q 得到 %v", value, got)
		}
	}
	if (Env{}).Get("ANY") != "" {
		t.Error("零值應視為沒有任何變數")
	}
}

// With 指定的值最優先，也不影響原本的 Env。
func TestEnvWith(t *testing.T) {
	env := fromFile(FromMap(map[string]string{"A": "1", "B": "1"}), filepath.Join(t.TempDir(), ".env"), "A=2\n")
	over := env.With(map[string]string{"A": "3"}).With(map[string]string{"C": "4"})
	if over.Get("A") != "3" || over.Get("B") != "1" || over.Get("C") != "4" || env.Get("A") != "1" || env.Get("C") != "" {
		t.Errorf("得到 %q %q %q，原本是 %q %q", over.Get("A"), over.Get("B"), over.Get("C"), env.Get("A"), env.Get("C"))
	}
}

// 備份要保存全部的設定，環境變數和 ENV_PATH 檔案的名稱都要列出來。
func TestEnvNames(t *testing.T) {
	t.Setenv("ASSETPILOT_TEST_NAME", "")
	if !slices.Contains(FromOS().Names(), "ASSETPILOT_TEST_NAME") {
		t.Error("少了環境變數")
	}
	path := filepath.Join(t.TempDir(), ".env")
	env := fromFile(FromMap(map[string]string{"B": "1", "A": "2"}), path, "A=3\nC=4\n")
	if got := env.Names(); !slices.Equal(got, []string{"A", "B", "C"}) {
		t.Errorf("得到 %v", got)
	}
}
