package config

import "testing"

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
