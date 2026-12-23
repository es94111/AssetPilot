package main

import (
	"slices"
	"strings"
	"time"
)

// phase 是備份的一個階段：arrive 讓備份停在這裡，resume 放行。
type phase struct {
	name   string
	arrive func(*station) (resume func())
}

var phases = []phase{
	{"匯出資料庫", func(st *station) func() {
		unlock := st.lockTable()
		st.requestBackup()
		st.reach("pg_dump")
		return unlock
	}},
	{"上傳", func(st *station) func() {
		st.s3.hold("PUT", "/data/")
		st.requestBackup()
		st.l.eventually(time.Minute, "開始上傳", func() bool { return st.s3.waiting() > 0 })
		return st.s3.release
	}},
	{"讀回核對", func(st *station) func() {
		st.s3.hold("GET", "/data/")
		st.requestBackup()
		st.reach(" restore ")
		st.l.eventually(time.Minute, "開始讀回", func() bool { return st.s3.waiting() > 0 })
		return st.s3.release
	}},
}

// reach 等某個程序出現。
func (st *station) reach(command string) {
	st.l.eventually(time.Minute, "執行到 "+command, func() bool { return strings.Contains(st.processes(), command) })
}

// checkInterrupt 在一個階段分別用 docker stop 和 docker kill 中斷，重新啟動後要自己接續完成。
func checkInterrupt(p phase) func(*lab) {
	return func(l *lab) {
		st := l.startStation(postgres17)
		st.backup()
		want := 1
		for _, how := range []string{"stop", "kill"} {
			resume := p.arrive(st)
			id := st.backupStatus().LastRun.ID
			detail := ""
			if how == "stop" {
				took, code := st.stop()
				l.check(took < 30*time.Second && code == "0", "%s時停止花了 %s，結束代碼 %s", p.name, took, code)
				l.check(st.leftovers() == "", "%s時停止後，殘留的暫存檔：%s", p.name, st.leftovers())
				detail = took.Round(100 * time.Millisecond).String() + " 內停止並清掉暫存檔，"
			} else {
				st.kill()
			}
			resume()
			locks := st.s3.locks()
			st.start()
			st.waitReady(time.Minute)
			if how == "kill" && len(locks) > 0 {
				st.expireLocks(id)
				detail = "留下的鎖過期後清掉，"
			}
			r := st.finished(id, l.lockLimit())
			l.check(r.Status == "success", "%s時 docker %s，重新啟動後的結果是 %+v", p.name, how, r)
			st.settled()
			want++
			st.s3.checkRepository(want)
			l.check(len(st.s3.locks()) == 0, "備份庫還有沒放開的鎖：%v", st.s3.locks())
			l.check(st.leftovers() == "", "%s時 docker %s，完成後殘留的暫存檔：%s", p.name, how, st.leftovers())
			l.say("%s時 docker %s：%s重新啟動後接續同一次備份並完成，共 %d 份快照", p.name, how, detail, want)
		}
	}
}

// lockLimit 是等中斷的備份完成的時間。加上 -wait-locks 時不介入，讓程式自己等到鎖過期。
func (l *lab) lockLimit() time.Duration {
	if l.waitLocks {
		return 45 * time.Minute
	}
	return 3 * time.Minute
}

func (s *s3) locks() []string { return strings.Fields(s.restic("list", "locks", "--no-lock")) }

// expireLocks 處理被強制結束的 restic 留下的鎖。程式會等 35 分鐘，超過 30 分鐘沒更新的鎖才用 restic unlock 清掉。
// 測試不等那麼久：確認正在等待之後，用同一台主機的名稱執行 unlock，持有鎖的程序已經不在，會立刻視為過期。
func (st *station) expireLocks(id string) {
	if st.l.waitLocks {
		return
	}
	waiting := false
	st.l.eventually(time.Minute, "等待舊的鎖或完成備份", func() bool {
		if s := st.backupStatus(); s.LastRun.ID == id && s.LastRun.Status == "success" {
			return true // 剩下的步驟不需要獨占備份庫
		}
		waiting = strings.Contains(st.processes(), "--retry-lock 35m -o s3.bucket-lookup=path -o s3.connections=2 tag") ||
			strings.Contains(st.processes(), "--retry-lock 35m -o s3.bucket-lookup=path -o s3.connections=2 forget")
		return waiting
	})
	if waiting {
		host := st.inspect("{{.Config.Hostname}}")
		st.l.docker(append(st.s3.resticArgs("--hostname", host), "unlock")...)
	}
}

// checkFaults 檢查各種失敗：畫面上的原因要正確，原本的快照要還在。
func checkFaults(l *lab) {
	st := l.startStation(postgres17)
	first := st.backup()
	kept := func(name string, want int) {
		list := st.s3.checkRepository(want)
		l.check(slices.ContainsFunc(list, func(s snapshot) bool { return s.ID == first.SnapshotID }), "%s之後，原本的快照不見了", name)
	}

	st.s3.hold("PUT", "/data/")
	id := st.requestBackup()
	l.eventually(time.Minute, "開始上傳", func() bool { return st.s3.waiting() > 0 })
	st.db.stop()
	st.db.start()
	st.db.wait()
	st.s3.release()
	r := st.finished(id, 3*time.Minute)
	l.check(r.Status == "success", "備份中重新啟動資料庫後的結果是 %+v", r)
	st.settled()
	kept("重新啟動資料庫", 2)
	l.say("備份中重新啟動資料庫：停下目前的上傳，重新連線後接續同一次備份並完成，原本的快照還在")

	st.db.query("assetpilot", "CREATE ROLE maintenance LOGIN SUPERUSER PASSWORD 'maintenance'")
	for _, c := range []struct {
		name string
		args []string
		want string
	}{
		{"暫存磁碟只有 64 KB", []string{"--tmpfs", "/tmp:size=64k,mode=1777"}, "database_export_failed"},
		{"備份庫密語錯誤", []string{"--env", "ASSETPILOT_RESTIC_PASSWORD=wrong-passphrase"}, "repository_credentials_invalid"},
		{"儲存桶不存在", []string{"--env", "ASSETPILOT_RESTIC_BUCKET=missing-bucket"}, "repository_not_initialized"},
		{"維護連線的帳號被停用", []string{"--env", "DIRECT_URL=postgresql://maintenance:maintenance@postgres:5432/assetpilot"}, "database_connection_failed"},
	} {
		mounts := st.mounts
		if c.args[0] == "--tmpfs" {
			mounts = mounts[:4]
		}
		st.remove()
		cookie := st.cookie
		st.app = l.startApp("app", l.image, st.db, slices.Concat(mounts, st.s3.environment(), c.args)...)
		st.cookie = cookie
		st.waitReady(time.Minute)
		if c.want == "database_connection_failed" { // 啟動時也要用到這條連線，所以等啟動後才停用
			st.db.query("assetpilot", "ALTER ROLE maintenance NOLOGIN")
		}
		r := st.finished(st.requestBackup(), 3*time.Minute)
		l.check(r.Status == "failed" && r.ErrorCode == c.want, "%s的結果是 %+v，應為 %s", c.name, r, c.want)
		st.settled()
		success := st.backupStatus().LastSuccess
		l.check(success != nil && success.Status == "success", "%s之後，畫面上看不到上一次成功的備份", c.name)
		kept(c.name, 2)
		l.say("%s：畫面的原因是 %s，原本的快照還在", c.name, r.ErrorCode)
	}
}

