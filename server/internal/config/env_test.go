package config

import (
	"path/filepath"
	"slices"
	"testing"
)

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
