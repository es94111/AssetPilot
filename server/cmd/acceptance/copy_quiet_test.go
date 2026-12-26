package main

import (
	"log/slog"
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/config"
	"github.com/es94111/AssetPilot/server/internal/core"
	"github.com/es94111/AssetPilot/server/internal/push"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 關掉自動工作之後，啟動時的推播掃描不能再改變手機的登記，否則會被當成資料自己改變。
func TestQuietPhonesStayUnchanged(t *testing.T) {
	db := testdb.New(t)
	testdb.User(t, db, "u1")
	testdb.Exec(t, db, "INSERT INTO login_sessions (id, user_id, token_hash, device_name, ip_address, login_at) VALUES ('s', 'u1', '', '', '', 1)")
	testdb.Exec(t, db, "INSERT INTO push_devices (id, user_id, session_id, platform, token, created_at, updated_at) VALUES ('d', 'u1', 's', 'android', 'synthetic', $1, $1)", time.Now().UnixMilli())
	for _, q := range quiet {
		testdb.Exec(t, db, q.sql())
	}
	count := func() int { return testdb.One[int](t, db, "SELECT count(*) FROM push_devices") }
	before := count()
	service := push.New(&core.Deps{
		Env: config.FromMap(map[string]string{"ASSETPILOT_GO_JOBS": config.JobPush}), Store: db, Log: slog.New(slog.DiscardHandler), Now: time.Now,
	})
	if _, err := service.RunAll(t.Context()); err != nil {
		t.Fatal(err)
	}
	if after := count(); after != before {
		t.Errorf("掃描前有 %d 支手機，掃描後 %d 支", before, after)
	}
}
