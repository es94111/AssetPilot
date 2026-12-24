package backup

import (
	"testing"
	"time"

	"github.com/es94111/AssetPilot/server/internal/store"
	"github.com/es94111/AssetPilot/server/internal/testdb"
)

// 部署者設定 idle_session_timeout（PostgreSQL 14 起）時，Restic 備份用來持有鎖的連線在上傳期間是閒置的，
// 不能被資料庫中斷，否則每一輪都從頭再來，管理員也看不出原因。pin 只在交易裡固定設定，管不到這條連線。
func TestMaintenanceConnIgnoresIdleTimeout(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	setDatabase(t, db, "DATABASE "+databaseName(db), [2]string{"idle_session_timeout", "300ms"})
	conn, err := newResticSite(t, db, nil).s.maintenanceConn(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = conn.Close(t.Context()) }()
	time.Sleep(time.Second)
	if err := conn.Ping(t.Context()); err != nil {
		t.Errorf("閒置一秒之後連線已經中斷：%v", err)
	}
}

// pinned 以外、會改變輸出或讓還原失敗的設定。每一項都要能匯出相同的內容，也能還原。
func TestMoreSettings(t *testing.T) {
	t.Parallel()
	db := testdb.New(t)
	everyType(t, db)
	want := exported(t, newService(t, db, nil))
	plain, who := testdb.NewSize(t, 1), "DATABASE "+databaseName(db)
	for _, setting := range [][2]string{
		{"transform_null_equals", "on"}, {"default_transaction_read_only", "on"},
		{"lc_time", "en_US.utf8"}, {"timezone_abbreviations", "Australia"}, {"backslash_quote", "off"}, {"default_toast_compression", "pglz"},
		{"idle_session_timeout", "5s"}, {"client_min_messages", "debug5"}, {"check_function_bodies", "off"}, {"exit_on_error", "on"},
	} {
		setDatabase(t, plain, who, setting)
		db.Pool.Reset()
		if got := exported(t, newService(t, db, nil)); got != want {
			t.Errorf("%s = %s 改變了匯出的內容", setting[0], setting[1])
		}
		if setting[0] != "default_transaction_read_only" {
			fresh, err := store.OpenTimeout(t.Context(), databaseURL(db), 4, time.Minute)
			if err != nil {
				t.Fatal(err)
			}
			if err := newService(t, fresh, nil).RestoreSQL(t.Context(), SQLText(want), RestoreOptions{}); err != nil {
				t.Errorf("%s = %s 時不能還原：%v", setting[0], setting[1], err)
			}
			fresh.Pool.Close()
		}
		testdb.Exec(t, plain, "ALTER "+who+" RESET ALL")
	}
	db.Pool.Reset()
	if got := exported(t, newService(t, db, nil)); got != want {
		t.Error("還原之後再匯出的內容不同")
	}
}
